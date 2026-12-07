import Foundation

/// What the Home prompt and the Settings list show and do: read the manifest, suggest the state the
/// rider is in, install a pack (download, size and sha256 check, move into place), delete one, and
/// report storage. Nothing here runs unless multi-state coverage is on and a manifest URL is configured.
@MainActor
final class StatePackController: ObservableObject {
    @Published private(set) var manifest: StatePackManifest?
    @Published private(set) var installed: [StatePackEntry] = []
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var message: String?

    private let store: StatePackStore?
    private let defaults: UserDefaults
    private let transport: any StatePackTransport

    init(
        store: StatePackStore? = StatePackStore.shared,
        defaults: UserDefaults = .standard,
        transport: any StatePackTransport = DefaultStatePackTransport()
    ) {
        self.store = store
        self.defaults = defaults
        self.transport = transport
        installed = store?.installed() ?? []
    }

    var manifestURL: URL? { StatePackManager.configuredManifestURL(defaults) }
    var isConfigured: Bool { manifestURL != nil }

    var storageBytes: Int { installed.reduce(0) { $0 + $1.bytes } }

    /// Packs in the manifest that are not installed, by name.
    var available: [StatePackEntry] {
        let have = Set(installed.map(\.code))
        return (manifest?.packs ?? []).filter { !have.contains($0.code) }.sorted { $0.name < $1.name }
    }

    static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    /// Fetches the manifest. Without a configured URL, or with the flag off, it does nothing.
    func refresh() async {
        guard MultiStateFlag.isEnabled(defaults), !OfflineUSFlag.isActive(defaults), let store else {
            UITestHook.diagnostic("state pack refresh skipped: multiState \(MultiStateFlag.isEnabled(defaults)), offlineUS \(OfflineUSFlag.isActive(defaults)), store \(self.store != nil)")
            return
        }
        installed = store.installed()
        guard manifestURL != nil else {
            UITestHook.diagnostic("state pack refresh skipped: no manifest URL")
            return
        }
        do {
            manifest = try await manager(store).fetchManifest()
            message = nil
            UITestHook.diagnostic("state pack manifest loaded: \(manifest?.packs.count ?? 0) packs")
        } catch {
            let cause = error as NSError
            UITestHook.diagnostic("state pack manifest fetch failed: \(cause.domain) \(cause.code)")
            message = "Couldn't reach the road data list. Try again when you're online."
        }
    }

    /// The not-yet-installed state whose outline contains this position.
    func suggestion(latitude: Double, longitude: Double) -> StatePackEntry? {
        available.first { entry in
            CoverageRegion.from(flatRings: entry.outline ?? [])?.covers(latitude: latitude, longitude: longitude) ?? false
        }
    }

    func install(_ code: String) async {
        guard let store, let manifest, !busy.contains(code) else { return }
        busy.insert(code)
        defer { busy.remove(code) }
        do {
            try await manager(store).install(code, from: manifest)
            installed = store.installed()
            message = nil
        } catch StatePackError.checksumMismatch, StatePackError.sizeMismatch {
            message = "That download didn't pass its check, so it wasn't installed. Try again."
        } catch {
            message = "Couldn't download that state. Try again when you're online."
        }
    }

    func remove(_ code: String) {
        guard let store else { return }
        do {
            try store.remove(code)
            installed = store.installed()
        } catch {
            message = "Couldn't delete that state's road data."
        }
    }

    private func manager(_ store: StatePackStore) -> StatePackManager {
        StatePackManager(store: store, transport: transport, manifestURL: manifestURL)
    }
}
