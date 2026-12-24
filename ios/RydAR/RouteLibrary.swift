import Foundation

enum RouteLibraryError: LocalizedError, Equatable {
    case storageUnavailable
    case saveFailed
    case importCleanupFailed
    case deleteFailed
    case indexAfterDelete
    case resetFailed

    var errorDescription: String? {
        switch self {
        case .storageUnavailable:
            return String(localized: "Saved routes are unavailable right now. Try again or use Reset all data.")
        case .saveFailed:
            return String(localized: "RydAR could not save the route. Try importing it again.")
        case .importCleanupFailed:
            return String(localized: "RydAR could not save or remove a local route copy. Use Reset all data to try to remove it.")
        case .deleteFailed:
            return String(localized: "RydAR could not remove this saved route. Try again.")
        case .indexAfterDelete:
            return String(localized: "The route file was removed, but the saved routes list could not be updated. Try deleting it again.")
        case .resetFailed:
            return String(localized: "RydAR could not finish removing saved routes. Some files may remain. Try Reset all data again.")
        }
    }
}

/// Routes the driver imported, kept as the original GPX files in Application Support. They never leave
/// the iPhone and are left out of backups. Reset all data in Settings removes them.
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

    /// A narrow local file-system seam for deterministic failure tests. Production writes are atomic and
    /// protected, and no GPX is written until its directory is excluded from backups.
    struct Storage {
        var prepare: (URL) throws -> Void
        var read: (URL) throws -> Data
        var write: (Data, URL) throws -> Void
        var remove: (URL) throws -> Void

        static let live = Storage(
            prepare: { url in
                var directory = url
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
            },
            read: { try Data(contentsOf: $0) },
            write: { try $0.write(to: $1, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) },
            remove: { try FileManager.default.removeItem(at: $0) }
        )
    }

    @Published private(set) var entries: [Entry] = []
    private let directory: URL?
    private let storage: Storage
    // An unreadable index is not an empty library. Never overwrite it with a new list.
    private var indexReadFailed = false

    init(directory: URL? = RouteLibrary.defaultDirectory(), storage: Storage = .live) {
        self.directory = directory
        self.storage = storage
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
        guard !indexReadFailed, let directory, let file = fileURL(entry.id) else {
            throw RouteLibraryError.storageUnavailable
        }
        do {
            try storage.prepare(directory)
            try storage.write(data, file)
        } catch {
            throw RouteLibraryError.saveFailed
        }
        let next = [entry] + entries
        do {
            try saveIndex(next)
        } catch {
            // Keep the old index and in-memory list. A failed import must not quietly leave a new GPX.
            do { try removeIfPresent(file) }
            catch { throw RouteLibraryError.importCleanupFailed }
            throw RouteLibraryError.saveFailed
        }
        entries = next
        return (entry, route)
    }

    func route(_ entry: Entry) -> RouteTrack? {
        guard let file = fileURL(entry.id), let data = try? storage.read(file) else { return nil }
        return try? GPXReader.read(data, fallbackName: entry.name)
    }

    func delete(_ entry: Entry) throws {
        guard !indexReadFailed, let file = fileURL(entry.id) else { throw RouteLibraryError.storageUnavailable }
        // Delete the actual GPX first. A crash between these steps may leave a stale index entry,
        // but cannot hide a surviving GPX by removing its index first.
        do { try removeIfPresent(file) }
        catch { throw RouteLibraryError.deleteFailed }
        let next = entries.filter { $0.id != entry.id }
        do { try saveIndex(next) }
        catch {
            // The old atomic index stays; keep the row visible so a retry can remove its metadata.
            // The error explicitly distinguishes file deletion from the failed index update.
            throw RouteLibraryError.indexAfterDelete
        }
        entries = next
    }

    func deleteAll() throws {
        guard let directory else { throw RouteLibraryError.storageUnavailable }
        do { try removeIfPresent(directory) }
        catch {
            // Recursive removal can be partial. Keep the visible list and report the real failure.
            throw RouteLibraryError.resetFailed
        }
        entries = []
        indexReadFailed = false
    }

    private func removeIfPresent(_ url: URL) throws {
        do { try storage.remove(url) }
        catch {
            if !Self.isMissing(error) { throw error }
        }
    }

    private static func isMissing(_ error: Error) -> Bool {
        let e = error as NSError
        return (e.domain == NSCocoaErrorDomain && (e.code == NSFileNoSuchFileError || e.code == NSFileReadNoSuchFileError))
            || (e.domain == NSPOSIXErrorDomain && e.code == 2)
    }

    private func fileURL(_ id: String) -> URL? {
        guard UUID(uuidString: id) != nil else { return nil }
        return directory?.appendingPathComponent("\(id).gpx")
    }

    private var indexURL: URL? { directory?.appendingPathComponent("routes.json") }

    private func loadIndex() -> [Entry] {
        guard let indexURL else { indexReadFailed = true; return [] }
        do {
            return try JSONDecoder().decode([Entry].self, from: storage.read(indexURL))
        } catch {
            if !Self.isMissing(error) { indexReadFailed = true }
            return []
        }
    }

    private func saveIndex(_ next: [Entry]) throws {
        guard let directory, let indexURL else { throw RouteLibraryError.storageUnavailable }
        let data = try JSONEncoder().encode(next)
        try storage.prepare(directory)
        try storage.write(data, indexURL)
    }
}
