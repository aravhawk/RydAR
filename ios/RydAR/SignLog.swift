import CoreLocation
import Foundation
import SwiftUI

/// Field validation helper (gap G4).
///
/// A volunteer standing at a posted curve advisory sign logs it: where they stand, the way they face
/// (the direction of travel toward the sign), the number on the plaque, and a note. Everything stays on
/// this iPhone in one file. The only way out is the share sheet, which the volunteer starts and which
/// writes the CSV that tools/advisory_validation/validate.py reads. No photo is needed.
struct PostedSignEntry: Codable, Equatable, Identifiable {
    var id: UUID
    var latitude: Double
    var longitude: Double
    /// Degrees clockwise from true north, the direction of travel. Nil when the phone has no heading.
    var headingDegrees: Double?
    var advisoryMPH: Int
    var notes: String
    var loggedAt: Date
}

enum SignLogError: Error, Equatable {
    case locationNotPrecise
    case advisoryOutOfRange
}

enum SignLogCSV {
    /// The columns tools/advisory_validation/validate.py reads. Keep in step with template.csv.
    static let header = "lat,lon,advisory_mph,photo_filename,heading,notes"
    static let advisoryRange = 5...80
    /// A sign fix worse than this is not worth logging. The README asks for a position within about 20 m.
    static let maxAccuracyMeters = 30.0

    /// One validation row. The photo column carries `app-log-NNNN`, an id for the report and not a file.
    static func row(_ entry: PostedSignEntry, number: Int) -> String {
        let heading = entry.headingDegrees.map { String(format: "%.0f", ($0.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)) } ?? ""
        return [
            String(format: "%.6f", entry.latitude),
            String(format: "%.6f", entry.longitude),
            String(entry.advisoryMPH),
            String(format: "app-log-%04d", number),
            heading,
            field(entry.notes),
        ].joined(separator: ",")
    }

    static func csv(_ entries: [PostedSignEntry]) -> String {
        let rows = entries.sorted { $0.loggedAt < $1.loggedAt }.enumerated().map { row($1, number: $0 + 1) }
        return ([header] + rows).joined(separator: "\n") + "\n"
    }

    /// Notes stay on one line, so the reader's line filter cannot split a row, and a quote or a comma cannot move a column.
    static func field(_ text: String) -> String {
        let flat = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
        guard flat.contains(",") || flat.contains("\"") || flat.hasPrefix("#") else { return flat }
        return "\"" + flat.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func entry(
        latitude: Double,
        longitude: Double,
        horizontalAccuracy: Double,
        heading: Double?,
        advisoryMPH: Int,
        notes: String,
        at date: Date = Date(),
        id: UUID = UUID()
    ) -> Result<PostedSignEntry, SignLogError> {
        guard horizontalAccuracy >= 0, horizontalAccuracy <= maxAccuracyMeters,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            return .failure(.locationNotPrecise)
        }
        guard advisoryRange.contains(advisoryMPH) else { return .failure(.advisoryOutOfRange) }
        let usableHeading = heading.flatMap { $0 >= 0 && $0.isFinite ? $0 : nil }
        return .success(PostedSignEntry(
            id: id, latitude: latitude, longitude: longitude, headingDegrees: usableHeading,
            advisoryMPH: advisoryMPH, notes: notes, loggedAt: date
        ))
    }
}

/// The log, one JSON file on this iPhone.
final class SignLogStore {
    static let shared = SignLogStore(url: SignLogStore.defaultURL)
    private let url: URL

    init(url: URL) { self.url = url }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("rydar-sign-log.json")
    }

    func load() throws -> [PostedSignEntry] {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([PostedSignEntry].self, from: data)
    }

    func save(_ entries: [PostedSignEntry]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(entries).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: url)
    }

    /// Writes the CSV the share sheet hands over.
    func exportCSV(_ entries: [PostedSignEntry], to directory: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let file = directory.appendingPathComponent("rydar-signs.csv")
        try SignLogCSV.csv(entries).write(to: file, atomically: true, encoding: .utf8)
        return file
    }
}

/// Position and heading while the log screen is open.
@MainActor
final class SignLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?
    @Published private(set) var heading: Double?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.location = last }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in self.heading = value >= 0 ? value : nil }
    }

    nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }
}

struct SignLogScreen: View {
    @StateObject private var locator = SignLocator()
    @State private var entries: [PostedSignEntry] = []
    @State private var loadFailed = false
    @State private var advisory = 25
    @State private var notes = ""
    @State private var message: String?
    @State private var exportURL: URL?
    private let store = SignLogStore.shared

    static func roundedReading(_ value: Double) -> Int? {
        guard value >= 0 else { return nil }
        return Int(exactly: value.rounded())
    }

    private var accuracyText: String {
        guard let location = locator.location, let meters = Self.roundedReading(location.horizontalAccuracy) else {
            return String(localized: "Finding your location")
        }
        return String(localized: "Location good to \(meters) m")
    }

    var body: some View {
        Form {
            Section {
                Text("Stand on the shoulder or in a pull-off, within about 20 m of the sign, and face the direction the road runs toward the curve. Never stop in a travel lane. Entries stay on this iPhone until you share them.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Posted advisory", selection: $advisory) {
                    ForEach(Array(stride(from: 5, through: 70, by: 5)), id: \.self) { Text(verbatim: "\($0) mph").tag($0) }
                }
                .accessibilityIdentifier("signAdvisory")
                TextField("Notes (optional)", text: $notes, axis: .vertical)
                    .accessibilityIdentifier("signNotes")
                LabeledContent("Location", value: accuracyText)
                LabeledContent("Heading", value: locator.heading.flatMap(Self.roundedReading).map { "\($0)°" } ?? String(localized: "Not available"))
                Button("Log this sign", action: logSign)
                    .disabled(loadFailed)
                    .accessibilityIdentifier("logSign")
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("New sign").textCase(nil)
            }
            Section {
                if loadFailed {
                    Text("Could not read the sign log. Reopen this screen to try again.")
                } else if entries.isEmpty {
                    Text("No signs logged yet.").foregroundStyle(.secondary)
                }
                ForEach(entries.sorted { $0.loggedAt > $1.loggedAt }) { entry in
                    VStack(alignment: .leading) {
                        Text(verbatim: "\(entry.advisoryMPH) mph")
                            .font(.headline)
                        Text(String(format: "%.5f, %.5f", entry.latitude, entry.longitude))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in
                    let sorted = entries.sorted { $0.loggedAt > $1.loggedAt }
                    let gone = Set(offsets.map { sorted[$0].id })
                    persist(entries.filter { !gone.contains($0.id) })
                }
                if let exportURL, !entries.isEmpty {
                    ShareLink(item: exportURL) {
                        Label("Export CSV", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("exportSigns")
                }
            } header: {
                Text("Logged (\(entries.count))").textCase(nil)
            } footer: {
                Text("The CSV has the columns tools/advisory_validation/validate.py reads. Nothing is uploaded by RydAR.")
            }
        }
        .navigationTitle("Log a posted sign")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            do {
                entries = try store.load()
                loadFailed = false
            } catch {
                entries = []
                loadFailed = true
            }
            refreshExport()
            locator.start()
        }
        .onDisappear { locator.stop() }
    }

    private func logSign() {
        guard let location = locator.location else {
            message = String(localized: "Waiting for a location.")
            return
        }
        switch SignLogCSV.entry(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            heading: locator.heading,
            advisoryMPH: advisory,
            notes: notes
        ) {
        case .success(let entry):
            guard persist(entries + [entry]) else { return }
            notes = ""
            message = String(localized: "Logged \(entry.advisoryMPH) mph.")
        case .failure(.locationNotPrecise):
            message = String(localized: "Location is not precise enough yet. Wait a few seconds in the open.")
        case .failure(.advisoryOutOfRange):
            message = String(localized: "Pick the number on the plaque.")
        }
    }

    @discardableResult
    private func persist(_ next: [PostedSignEntry]) -> Bool {
        guard !loadFailed else { return false }
        do {
            try store.save(next)
        } catch {
            message = String(localized: "Could not save this entry.")
            return false
        }
        entries = next
        refreshExport()
        return true
    }

    private func refreshExport() {
        exportURL = entries.isEmpty ? nil : try? store.exportCSV(entries)
    }
}
