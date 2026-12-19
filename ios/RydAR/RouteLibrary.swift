import AVFoundation
import Foundation

/// Routes the driver imported, kept as the original GPX files in Application Support. They never leave
/// the iPhone and are left out of backups. Delete all data in Settings removes them.
@MainActor
final class RouteLibrary: ObservableObject {
    struct Entry: Codable, Identifiable, Equatable {
        var id: String
        var name: String
        var lengthMeters: Double
        var importedAt: Date
    }

    static let shared = RouteLibrary()
    static let bundledDemoName = "shaffer-rd-two-bends"

    @Published private(set) var entries: [Entry] = []
    private let directory: URL?

    init(directory: URL? = RouteLibrary.defaultDirectory()) {
        self.directory = directory
        entries = loadIndex()
    }

    nonisolated static func defaultDirectory() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Routes", isDirectory: true)
    }

    /// The bundled two-bend demo, a simulator route built from the curve file in the app.
    static let demoRoute: RouteTrack? = {
        guard let url = Bundle.main.url(forResource: bundledDemoName, withExtension: "gpx"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? GPXReader.read(data, fallbackName: "Shaffer Rd")
    }()

    /// Reads a file the driver picked in Files. The route is checked before anything is saved.
    func importFile(at url: URL) throws -> (Entry, RouteTrack) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= GPXReader.maximumBytes else { throw RouteImportError.tooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let fallback = url.deletingPathExtension().lastPathComponent
        let route = try GPXReader.read(data, fallbackName: fallback)
        let entry = Entry(id: UUID().uuidString, name: route.name, lengthMeters: route.lengthMeters, importedAt: Date())
        if let file = fileURL(entry.id) {
            try ensureDirectory()
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            entries.insert(entry, at: 0)
            saveIndex()
        }
        return (entry, route)
    }

    func route(_ entry: Entry) -> RouteTrack? {
        guard let file = fileURL(entry.id), let data = try? Data(contentsOf: file) else { return nil }
        return try? GPXReader.read(data, fallbackName: entry.name)
    }

    func delete(_ entry: Entry) {
        if let file = fileURL(entry.id) { try? FileManager.default.removeItem(at: file) }
        entries.removeAll { $0.id == entry.id }
        saveIndex()
    }

    func deleteAll() {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        entries = []
    }

    private func fileURL(_ id: String) -> URL? {
        guard UUID(uuidString: id) != nil else { return nil }
        return directory?.appendingPathComponent("\(id).gpx")
    }

    private var indexURL: URL? { directory?.appendingPathComponent("routes.json") }

    private func ensureDirectory() throws {
        guard var directory else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
    }

    private func loadIndex() -> [Entry] {
        guard let indexURL, let data = try? Data(contentsOf: indexURL) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private func saveIndex() {
        guard let indexURL, let data = try? JSONEncoder().encode(entries) else { return }
        try? ensureDirectory()
        try? data.write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Reads the brief aloud while parked. It uses its own audio session (`usesApplicationAudioSession = false`),
/// so the app session that live warnings configure is never touched, and it is stopped before a trip starts.
@MainActor
final class BriefSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.usesApplicationAudioSession = false
        synthesizer.delegate = self
    }

    func speak(_ text: String) {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        let language = SpokenLanguage.current
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier.replacingOccurrences(of: "_", with: "-"))
            .flatMap { $0.language.hasPrefix(language.rawValue) ? $0 : nil }
            ?? AVSpeechSynthesisVoice(language: language.fallbackVoiceTag)
        synthesizer.speak(utterance)
        speaking = true
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        speaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
}
