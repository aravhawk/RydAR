import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One downloadable state in the manifest. `url` is absolute or relative to the manifest's own URL.
/// `outline` is the state's simplified outline as flat `[lon, lat, ...]` rings, used only to decide
/// whether a fix is covered once the pack is installed.
struct StatePackEntry: Codable, Equatable, Identifiable {
    var code: String
    var name: String
    var curves: Int
    var bytes: Int
    var sha256: String
    var url: String
    var format: String
    var sourceExtractDate: String?
    var outline: [[Double]]?

    var id: String { code }
}

struct StatePackManifest: Codable, Equatable {
    static let supportedVersion = 1

    var version: Int
    var generated: String?
    var packs: [StatePackEntry]

    static func decode(_ data: Data) throws -> StatePackManifest {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let manifest: StatePackManifest
        do { manifest = try decoder.decode(StatePackManifest.self, from: data) } catch {
            throw StatePackError.badManifest
        }
        guard manifest.version == supportedVersion else { throw StatePackError.unsupportedManifestVersion(manifest.version) }
        return manifest
    }
}

enum StatePackError: Error, Equatable {
    case noManifestConfigured
    case insecureURL
    case badManifest
    case unsupportedManifestVersion(Int)
    case unknownState(String)
    case downloadFailed(String)
    case sizeMismatch(expected: Int, actual: Int)
    case checksumMismatch
}

enum PackHash {
    /// Streams the file, so a large pack never sits in memory.
    static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Installed packs, in Application Support. Every pack is checked against the manifest's size and
/// sha256 before it is moved into place, and can be re-checked later with `verify`.
final class StatePackStore {
    /// The app's store. Nil when Application Support is unavailable.
    static let shared: StatePackStore? = {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }
        return StatePackStore(directory: base.appendingPathComponent("RydAR/StatePacks", isDirectory: true))
    }()

    let directory: URL
    private let lock = NSLock()
    private var cachedCoverage: CoverageRegion??
    private var cachedStores: [CompactCurveStore]?

    init(directory: URL) {
        self.directory = directory
    }

    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    private func packURL(_ entry: StatePackEntry) -> URL {
        directory.appendingPathComponent("\(entry.code)-\(entry.sha256.prefix(12)).pack")
    }

    /// Entries whose pack file is still on disk.
    func installed() -> [StatePackEntry] {
        lock.lock()
        defer { lock.unlock() }
        return (try? installedLocked()) ?? []
    }

    private func installedLocked() throws -> [StatePackEntry] {
        try readIndex().filter { FileManager.default.fileExists(atPath: packURL($0).path) }
    }

    func packFile(for code: String) -> URL? {
        installed().first { $0.code == code }.map(packURL)
    }

    /// Verifies `file` against `entry`, then moves it into place. The file is deleted when it fails.
    func install(_ entry: StatePackEntry, from file: URL) throws {
        let manager = FileManager.default
        var moved = false
        defer { if !moved { try? manager.removeItem(at: file) } }
        let actual = (try manager.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? -1
        guard actual == entry.bytes else { throw StatePackError.sizeMismatch(expected: entry.bytes, actual: actual) }
        guard try PackHash.sha256Hex(of: file) == entry.sha256.lowercased() else { throw StatePackError.checksumMismatch }
        lock.lock()
        defer { lock.unlock() }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let index = try readIndex()
        let destination = packURL(entry)
        if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
        try manager.moveItem(at: file, to: destination)
        moved = true
        try update(index, code: entry.code, replacement: entry)
    }

    /// Every installed RYDC pack, opened. A pack that cannot be opened is skipped, never fatal.
    /// Cached until the next install or removal.
    func openStores() -> [CompactCurveStore] {
        lock.lock()
        defer { lock.unlock() }
        if let cachedStores { return cachedStores }
        guard let entries = try? installedLocked() else { return [] }
        let opened = entries.filter { $0.format == "rydc" }.compactMap { entry in
            try? CompactCurveStore(fileURL: packURL(entry))
        }
        cachedStores = opened
        return opened
    }

    /// Re-hashes the installed file. False when it is missing or changed since install.
    func verify(_ code: String) -> Bool {
        guard let entry = installed().first(where: { $0.code == code }),
              let digest = try? PackHash.sha256Hex(of: packURL(entry)) else { return false }
        return digest == entry.sha256.lowercased()
    }

    func remove(_ code: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let index = try readIndex()
        guard index.contains(where: { $0.code == code }) else { return }
        try update(index, code: code, replacement: nil)
    }

    // Caller holds the lock. Keep the previous file until the new index is written.
    private func update(_ index: [StatePackEntry], code: String, replacement: StatePackEntry?) throws {
        let previous = index.first { $0.code == code }.map(packURL)
        let destination = replacement.map(packURL)
        var next = index.filter { $0.code != code }
        if let replacement { next.append(replacement) }

        var committed = false
        defer {
            if !committed, let destination, destination != previous {
                try? FileManager.default.removeItem(at: destination)
            }
        }
        try writeIndex(next)
        committed = true
        cachedCoverage = nil
        cachedStores = nil

        guard let previous, previous != destination else { return }
        do { try FileManager.default.removeItem(at: previous) }
        catch CocoaError.fileNoSuchFile { return }
        catch {
            // Restore the row for retry. If rollback itself fails, keep the newly indexed file.
            try writeIndex(index)
            committed = false
            throw error
        }
    }

    /// The installed states' outlines as one region. Nil when no installed pack carries an outline.
    func coverage() -> CoverageRegion? {
        lock.lock()
        defer { lock.unlock() }
        if let cachedCoverage { return cachedCoverage }
        guard let entries = try? installedLocked() else { return nil }
        let region = CoverageRegion.from(flatRings: entries.flatMap { $0.outline ?? [] })
        cachedCoverage = .some(region)
        return region
    }

    // Only a missing index means an empty store. Never overwrite or cache a failed read.
    private func readIndex() throws -> [StatePackEntry] {
        let data: Data
        do { data = try Data(contentsOf: indexURL) }
        catch CocoaError.fileReadNoSuchFile { return [] }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([StatePackEntry].self, from: data)
    }

    private func writeIndex(_ index: [StatePackEntry]) throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        try encoder.encode(index).write(to: indexURL, options: .atomic)
    }
}

/// Fetches a URL to a temporary file the caller owns. https, or a local file for tests and development.
protocol StatePackTransport {
    func fetch(_ url: URL) async throws -> URL
}

struct DefaultStatePackTransport: StatePackTransport {
    func fetch(_ url: URL) async throws -> URL {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("statepack-\(UUID().uuidString)")
        if url.isFileURL {
            try FileManager.default.copyItem(at: url, to: temporary)
            return temporary
        }
        guard url.scheme == "https" else { throw StatePackError.insecureURL }
        let (downloaded, response) = try await URLSession.shared.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: downloaded)
            throw StatePackError.downloadFailed(url.absoluteString)
        }
        try FileManager.default.moveItem(at: downloaded, to: temporary)
        return temporary
    }
}

/// Downloads packs named by a manifest. There is no default manifest: until one is configured,
/// nothing is fetched. The URL comes from `UserDefaults` so a build or test can point it elsewhere.
struct StatePackManager {
    static let manifestURLKey = "rydar.statePackManifestURL"

    let store: StatePackStore
    var transport: StatePackTransport = DefaultStatePackTransport()
    var manifestURL: URL?

    /// The shipped default. Nil until a pack host exists; set it to the manifest's https URL then
    /// (docs/NATIONWIDE.md). A value stored under `manifestURLKey` overrides it.
    static let defaultManifestURL: String? = nil

    static func configuredManifestURL(_ defaults: UserDefaults = .standard) -> URL? {
        (defaults.string(forKey: manifestURLKey) ?? defaultManifestURL).flatMap { URL(string: $0) }
    }

    func fetchManifest() async throws -> StatePackManifest {
        guard let manifestURL else { throw StatePackError.noManifestConfigured }
        let file = try await transport.fetch(manifestURL)
        defer { try? FileManager.default.removeItem(at: file) }
        return try StatePackManifest.decode(Data(contentsOf: file))
    }

    /// Downloads, verifies, and installs one state. Returns the installed entry.
    @discardableResult
    func install(_ code: String, from manifest: StatePackManifest) async throws -> StatePackEntry {
        guard let manifestURL else { throw StatePackError.noManifestConfigured }
        guard let entry = manifest.packs.first(where: { $0.code == code }) else { throw StatePackError.unknownState(code) }
        guard let url = URL(string: entry.url, relativeTo: manifestURL)?.absoluteURL else { throw StatePackError.badManifest }
        let file = try await transport.fetch(url)
        try store.install(entry, from: file)
        return entry
    }
}
