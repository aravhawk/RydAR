import Foundation

/// A report the rider writes about a wrong or missing curve. It is kept on this iPhone only. Nothing
/// is sent by the app: the rider chooses to email or share the list from Settings.
enum CurveReportKind: String, Codable, CaseIterable, Identifiable {
    case wrongCurve = "wrong_curve"
    case missingCurve = "missing_curve"
    case speedTooLow = "speed_too_low"
    case speedTooHigh = "speed_too_high"
    case roadChanged = "road_changed"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .wrongCurve: return "Warned for a curve that isn't there"
        case .missingCurve: return "A curve with no warning"
        case .speedTooLow: return "Suggested speed too low"
        case .speedTooHigh: return "Suggested speed too high"
        case .roadChanged: return "Road changed (construction, closed, new road)"
        }
    }
}

struct CurveReport: Codable, Equatable, Identifiable {
    var id: UUID
    var kind: CurveReportKind
    /// The curve the report is about. Nil for a curve RydAR does not have.
    var curveID: String?
    var note: String
    /// The day only, "2026-11-29". No time, no place.
    var createdOn: String
    var appVersion: String
}

enum CurveReportError: Error, Equatable {
    case badCurveID
    case empty
}

/// Reports wait in one JSON file in Application Support, not backed up. Reset all data deletes it.
final class CurveReportStore {
    static let maxReports = 100
    static let maxNoteLength = 280

    static let shared = CurveReportStore(url: defaultURL())

    private let url: URL?
    private let lock = NSLock()

    init(url: URL?) {
        self.url = url
    }

    static func defaultURL() -> URL? {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }
        let directory = base.appendingPathComponent("RydAR", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("road-reports.json")
    }

    func all() throws -> [CurveReport] {
        lock.lock()
        defer { lock.unlock() }
        return try readLocked()
    }

    /// A curve id must be one RydAR could have produced. A report with neither an id nor a note says nothing.
    @discardableResult
    func add(
        kind: CurveReportKind,
        curveID: String?,
        note: String,
        appVersion: String,
        now: Date = Date()
    ) throws -> CurveReport {
        let trimmedID = curveID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = (trimmedID?.isEmpty ?? true) ? nil : trimmedID
        if let id, !AnonymousPass.isCurveID(id) { throw CurveReportError.badCurveID }
        let text = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNoteLength))
        if id == nil && text.isEmpty { throw CurveReportError.empty }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone.current
        day.dateFormat = "yyyy-MM-dd"
        let report = CurveReport(
            id: UUID(), kind: kind, curveID: id, note: text,
            createdOn: day.string(from: now), appVersion: String(appVersion.prefix(32))
        )
        lock.lock()
        defer { lock.unlock() }
        var reports = try readLocked()
        reports.append(report)
        if reports.count > Self.maxReports { reports.removeFirst(reports.count - Self.maxReports) }
        try writeLocked(reports)
        return report
    }

    func remove(id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        var reports = try readLocked()
        guard let index = reports.firstIndex(where: { $0.id == id }) else { return }
        reports.remove(at: index)
        try writeLocked(reports)
    }

    @discardableResult
    func removeAll() -> Result<Void, Error> {
        lock.lock()
        defer { lock.unlock() }
        return Result {
            guard let url else { throw CocoaError(.fileWriteUnknown) }
            do { try FileManager.default.removeItem(at: url) }
            catch CocoaError.fileNoSuchFile { return }
        }
    }

    private func readLocked() throws -> [CurveReport] {
        // Only a missing file means an empty list. A failed read must never authorize a rewrite.
        guard let url else { throw CocoaError(.fileReadUnknown) }
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return [] }
        do { return try JSONDecoder().decode([CurveReport].self, from: data) }
        catch { throw CocoaError(.fileReadCorruptFile) }
    }

    private func writeLocked(_ reports: [CurveReport]) throws {
        guard let url else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONEncoder().encode(reports)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        do {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var target = url
            try target.setResourceValues(values)
        } catch {
            debugLog("Excluding saved road reports from backup failed: \(error)")
        }
    }
}

/// The email the rider can send. The address is one constant. The app never sends anything itself.
enum CurveReportMail {
    static let recipient = "support@rydar.org"
    static let subject = "RydAR road report"
    /// A mailto link stays short enough for Mail by keeping to the newest reports.
    static let maxInEmail = 20

    static func body(_ reports: [CurveReport], appVersion: String) -> String {
        var lines = [
            "RydAR road report",
            "App version: \(appVersion)",
            "",
            "RydAR adds no name, route, or GPS trail to this draft. Curve IDs and notes may reveal locations. If sent by email, the sender address is visible.",
            "",
        ]
        for (index, report) in reports.suffix(maxInEmail).enumerated() {
            lines.append("\(index + 1). \(report.kind.label)")
            lines.append("   Curve ID: \(report.curveID ?? "none")")
            lines.append("   Date: \(report.createdOn)")
            if !report.note.isEmpty { lines.append("   Note: \(report.note)") }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    static func mailtoURL(_ reports: [CurveReport], appVersion: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body(reports, appVersion: appVersion)),
        ]
        return components.url
    }
}
