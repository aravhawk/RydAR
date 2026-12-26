import CryptoKit
import DeviceCheck
import Foundation
import Security

/// The body in Contracts/pass.json. Timing memory, traces, and frames stay off this payload.
struct AnonymousPassBody: Equatable, Codable {
    var curve_id: String
    var direction: String
    /// The approach speed in mph, as recorded. Not rounded to a band.
    var speed_band_mph: Double
    var hour_bucket: Int
    var app_version: String
}

enum AnonymousPass {
    /// Keeps the recorded speed. Only a non-number or a reading outside 0–150 mph is brought into range.
    static func uploadSpeed(_ mph: Double) -> Double {
        guard mph.isFinite else { return 0 }
        return min(150, max(0, mph))
    }

    static func body(from pass: CompletedPass, appVersion: String) -> AnonymousPassBody? {
        guard isCurveID(pass.curveID) else { return nil }
        guard (1...8).contains(pass.direction.count) else { return nil }
        guard (0...23).contains(pass.hourBucket) else { return nil }
        let version = String(appVersion.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        guard !version.isEmpty else { return nil }
        return AnonymousPassBody(
            curve_id: pass.curveID,
            direction: pass.direction,
            speed_band_mph: uploadSpeed(pass.effectiveSpeedMPH),
            hour_bucket: pass.hourBucket,
            app_version: version
        )
    }

    /// Two forms, matching the server (web/curveindex.ts): an Arkansas GIS id "007-2-3" (county code an
    /// odd Arkansas FIPS from 001 through 149), or a state-pack id "AL-16-1204-3" (state code, UTM zone
    /// 1 through 60, chain, index). Digits are ASCII only.
    static func isCurveID(_ id: String) -> Bool {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        if parts.count == 4 {
            guard parts[0].count == 2, parts[0].allSatisfy({ $0.isASCII && $0.isUppercase && $0.isLetter }),
                  parts[1].count <= 2, parts[1].allSatisfy(isDigit), let zone = Int(parts[1]), (1...60).contains(zone),
                  (1...9).contains(parts[2].count), parts[2].allSatisfy(isDigit),
                  (1...6).contains(parts[3].count), parts[3].allSatisfy(isDigit) else { return false }
            return parts[1].first != "0"
        }
        guard parts.count == 3, parts[0].count == 3, parts[0].allSatisfy(isDigit),
              let county = Int(parts[0]), county >= 1, county <= 149, county % 2 == 1 else { return false }
        return parts[1].count >= 1 && parts[1].count <= 7 && parts[1].allSatisfy(isDigit)
            && parts[2].count >= 1 && parts[2].count <= 7 && parts[2].allSatisfy(isDigit)
    }

    /// 0–9 only. `Character.isNumber` would also accept digits from other scripts, which the server rejects.
    private static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }

    /// The server's cap. A longer trip goes up as several batches, each signed by its own key.
    static let maxPassesPerBatch = 2_000
}

protocol PassSending: AnyObject {
    /// One finished trip's passes, already in random order.
    func submit(_ batch: [AnonymousPassBody])
    /// Sends batches still waiting from earlier trips.
    func retryPending()
    /// Deletes every batch still waiting on this iPhone and the signing key, so later trips
    /// cannot be linked to earlier ones.
    /// Invalidate sharing before a multi-step reset starts; do not erase the files yet.
    @discardableResult func prepareForDiscard() -> Bool
    @discardableResult func discardPending(durable: Bool) -> Bool
}

extension PassSending {
    func retryPending() {}
    @discardableResult func prepareForDiscard() -> Bool { true }
    @discardableResult func discardPending(durable: Bool) -> Bool { true }
    @discardableResult func discardPending() -> Bool { discardPending(durable: true) }
}

enum PassDiscardError: LocalizedError {
    case cleanupFailed
    var errorDescription: String? {
        String(localized: "Sharing is paused. RydAR could not remove earlier waiting passes or their signing key. Use Reset all data to retry.")
    }
}

// MARK: - Waiting batches

/// One trip's passes that have not reached the server yet.
struct PendingBatch: Codable, Equatable {
    var id: String
    var createdAt: Date
    var attempts: Int
    var passes: [AnonymousPassBody]
    // Older files decode with nil; after revocation, that epoch is never accepted again.
    var consentEpoch: String? = nil
}

/// Batches wait here, on this iPhone only, until they are delivered, refused, too old, or tried too often.
/// The file is excluded from backups and is deleted with Reset all data or when sharing is turned off.
final class PendingPassStore {
    static let maxBatches = 20
    static let maxAttempts = 5
    static let maxAge: TimeInterval = 14 * 24 * 60 * 60

    static let consentEpochKey = "rydar.passConsentEpoch"
    static let cleanupFailureKey = "rydar.passCleanupFailed"
    private let url: URL?
    private let lock = NSLock()
    private let defaults: UserDefaults?
    private let removeFile: (URL) throws -> Void
    private var consentEpoch: String?
    private var cleanupBlocked: Bool
    private var revocationPersisted: Bool

    init(url: URL?, defaults: UserDefaults? = nil,
         removeFile: @escaping (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }) {
        self.url = url
        self.defaults = defaults
        self.removeFile = removeFile
        self.consentEpoch = defaults?.string(forKey: Self.consentEpochKey)
        let blocked = defaults?.bool(forKey: Self.cleanupFailureKey) ?? false
        self.cleanupBlocked = blocked
        self.revocationPersisted = blocked
    }

    static func bundled() -> PendingPassStore {
        PendingPassStore(url: try? BundledCurves.pendingUploadsURL(), defaults: .standard)
    }

    var epoch: String? {
        lock.lock()
        defer { lock.unlock() }
        return consentEpoch
    }

    var isCleanupBlocked: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cleanupBlocked
    }

    /// Explicit revocation persists the block before any file or key deletion. The startup
    /// cleanup for an already-off preference need not synchronously flush defaults on every launch.
    @discardableResult func prepareRevocation(durable: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if !cleanupBlocked {
            consentEpoch = UUID().uuidString
            cleanupBlocked = true
            revocationPersisted = false
            defaults?.set(consentEpoch, forKey: Self.consentEpochKey)
            defaults?.set(true, forKey: Self.cleanupFailureKey)
        }
        if durable && !revocationPersisted {
            revocationPersisted = defaults?.synchronize() ?? true
        }
        return !durable || revocationPersisted
    }

    func noteCleanup(succeeded: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if succeeded {
            cleanupBlocked = false
            revocationPersisted = false
            defaults?.set(false, forKey: Self.cleanupFailureKey)
        } else if !revocationPersisted {
            // If startup cleanup or an explicit persistence attempt failed, keep the
            // in-process block and make another best-effort persistence attempt.
            revocationPersisted = defaults?.synchronize() ?? true
            if !revocationPersisted {
                debugLog("Saving the pass cleanup block failed; sharing remains blocked in this process")
            }
        }
    }

    /// Oldest first, with anything expired or over its attempts already dropped.
    func batches(now: Date = Date()) -> [PendingBatch] {
        lock.lock()
        defer { lock.unlock() }
        let all = readLocked()
        let kept = Self.pruned(all, now: now)
        if kept != all { writeLocked(kept) }
        return kept
    }

    func append(_ passes: [AnonymousPassBody], now: Date = Date()) {
        guard !passes.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        var all = Self.pruned(readLocked(), now: now)
        all.append(PendingBatch(id: UUID().uuidString, createdAt: now, attempts: 0, passes: passes, consentEpoch: consentEpoch))
        if all.count > Self.maxBatches { all.removeFirst(all.count - Self.maxBatches) }
        writeLocked(all)
    }

    func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        writeLocked(readLocked().filter { $0.id != id })
    }

    func recordFailure(id: String) {
        lock.lock()
        defer { lock.unlock() }
        var all = readLocked()
        if let index = all.firstIndex(where: { $0.id == id }) { all[index].attempts += 1 }
        writeLocked(all.filter { $0.attempts < Self.maxAttempts })
    }

    @discardableResult func removeAll() -> Bool {
        prepareRevocation(durable: true)
        let removed = eraseWaitingFile()
        noteCleanup(succeeded: removed)
        return removed
    }

    // The uploader keeps the block until both this deletion and signing-key deletion finish.
    fileprivate func eraseWaitingFile() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let url else { return defaults == nil }
        do {
            try removeFile(url)
            return true
        } catch let error as NSError where error.domain == NSCocoaErrorDomain
                && error.code == NSFileNoSuchFileError {
            return true
        } catch {
            debugLog("Removing waiting passes failed: \(error)")
            return false
        }
    }

    static func pruned(_ batches: [PendingBatch], now: Date) -> [PendingBatch] {
        batches.filter { batch in
            batch.attempts < maxAttempts
                && now.timeIntervalSince(batch.createdAt) <= maxAge
                && !batch.passes.isEmpty
        }
    }

    private func readLocked() -> [PendingBatch] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // An unreadable file is dropped rather than retried forever.
        return ((try? decoder.decode([PendingBatch].self, from: data)) ?? [])
            .filter { $0.consentEpoch == consentEpoch }
    }

    private func writeLocked(_ batches: [PendingBatch]) {
        guard var url else { return }
        if batches.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(batches) else { return }
        do {
            // Readable while the phone is locked after first unlock, so a trip that ends on the
            // Lock Screen can still queue its batch.
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            debugLog("Saving waiting passes failed: \(error)")
        }
    }
}

// MARK: - App Attest

/// Proves a batch comes from the genuine RydAR app on a real iPhone.
/// One Secure Enclave key per install is attested by Apple once; each trip is then signed on the
/// phone with an assertion, which needs no call to Apple. A new key is made only after Reset all
/// data, after sharing is turned off, or when iOS invalidates the key.
protocol PassSigning {
    var isSupported: Bool { get }
    func generateKey() async throws -> String
    /// Calls Apple's attestation service. Rare: once per key.
    func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data
    /// Signed on the phone. No network.
    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data
}

struct AppAttestSigner: PassSigning {
    var isSupported: Bool { DCAppAttestService.shared.isSupported }

    func generateKey() async throws -> String {
        try await DCAppAttestService.shared.generateKey()
    }

    func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.attestKey(keyID, clientDataHash: clientDataHash)
    }

    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.generateAssertion(keyID, clientDataHash: clientDataHash)
    }

    /// The key is gone or unusable (a restore to another phone, a reinstall). Make a new one.
    static func isInvalidKey(_ error: Error) -> Bool {
        (error as? DCError)?.code == .invalidKey || (error as? DCError)?.code == .invalidInput
    }
}

/// This install's signing key id, and whether the server has accepted its attestation.
struct SigningKey: Codable, Equatable {
    var keyID: String
    var registered: Bool
    var consentEpoch: String? = nil
}

protocol SigningKeyStoring: AnyObject {
    func load() -> SigningKey?
    func save(_ key: SigningKey)
    @discardableResult func clear() -> Bool
}

/// Keychain, this device only: never in a backup, never moved to another phone.
final class KeychainSigningKeyStore: SigningKeyStoring {
    private let service = "org.rydar.app.appattest"
    private let account = "signing-key"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func load() -> SigningKey? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(SigningKey.self, from: data)
    }

    func save(_ key: SigningKey) {
        guard let data = try? JSONEncoder().encode(key) else { return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess { debugLog("Saving the signing key failed: \(status)") }
    }

    @discardableResult func clear() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound { return true }
        debugLog("Removing the signing key failed: \(status)")
        return false
    }
}

/// The signed requests. Server and app must agree on these bytes exactly; see Contracts/pass.json.
enum PassWire {
    static let passPrefix = "rydar-pass-v1\n"
    static let attestPrefix = "rydar-attest-v1\n"

    struct Payload: Codable, Equatable {
        var passes: [AnonymousPassBody]
    }

    struct Registration: Encodable {
        var key_id: String
        var attestation: String
        var challenge: String
    }

    struct SignedBatch: Encodable {
        var key_id: String
        var assertion: String
        var challenge: String
        var payload: String
    }

    static func payload(_ passes: [AnonymousPassBody]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Payload(passes: passes))
    }

    /// The prefix, the server's challenge, a newline, then the exact payload bytes.
    /// The assertion covers its hash, so neither the challenge nor a single pass can be changed.
    static func clientData(challenge: String, payload: Data) -> Data {
        var data = Data((passPrefix + challenge + "\n").utf8)
        data.append(payload)
        return data
    }

    static func clientDataHash(challenge: String, payload: Data) -> Data {
        Data(SHA256.hash(data: clientData(challenge: challenge, payload: payload)))
    }

    /// What a key's one-time attestation covers.
    static func registrationHash(challenge: String) -> Data {
        Data(SHA256.hash(data: Data((attestPrefix + challenge).utf8)))
    }

    /// A challenge is short, printable ASCII. Anything else from the network is ignored.
    static func isPlausibleChallenge(_ value: String) -> Bool {
        (16...256).contains(value.utf8.count)
            && value.utf8.allSatisfy { $0 > 0x20 && $0 < 0x7F }
    }
}

// MARK: - Upload

/// Queues each finished trip on this iPhone, then sends it signed with App Attest.
/// Nothing unsigned is ever sent. A missing address or an unsupported device sends nothing.
/// The drive never waits on the network.
final class PassUpload: PassSending {
    enum Outcome: Equatable {
        /// Stored by the server. Remove it here.
        case delivered
        /// The server will never accept it. Remove it here.
        case refused
        /// Network, Apple, or server trouble. Keep it for the next try.
        case retryLater
        /// The server does not know this key. Register a new one, then try again.
        case unknownKey
    }

    var endpoint: URL?
    var challengeEndpoint: URL?
    var attestEndpoint: URL?
    var session: URLSession
    let store: PendingPassStore
    let signer: PassSigning
    let keys: SigningKeyStoring

    private let stateLock = NSLock()
    private let isConsented: () -> Bool
    private var flushingGeneration: Int?
    private var submittedDuringFlush = false
    /// Revocation invalidates pending work. A request already transmitted cannot be retracted.
    private var generation = 0
    private var activeRequests: [UUID: URLSessionDataTask] = [:]

    init(
        endpoint: URL? = PassUpload.bundledEndpoint,
        challengeEndpoint: URL? = PassUpload.bundledChallengeEndpoint,
        attestEndpoint: URL? = PassUpload.bundledAttestEndpoint,
        session: URLSession = PassUpload.privateSession,
        store: PendingPassStore = .bundled(),
        signer: PassSigning = AppAttestSigner(),
        keys: SigningKeyStoring = KeychainSigningKeyStore(),
        isConsented: @escaping () -> Bool = { UserDefaults.standard.bool(forKey: UploadConsent.optInKey) }
    ) {
        self.endpoint = endpoint
        self.challengeEndpoint = challengeEndpoint
        self.attestEndpoint = attestEndpoint
        self.session = session
        self.store = store
        self.signer = signer
        self.keys = keys
        self.isConsented = isConsented
    }

    /// No cookies, no cache, no credentials, nothing written to disk. Redirects are refused,
    /// so a pass only ever reaches the bundled host.
    static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    static var bundledEndpoint: URL? { configured("RydARPassEndpoint") }
    static var bundledChallengeEndpoint: URL? { configured("RydARChallengeEndpoint") }
    static var bundledAttestEndpoint: URL? { configured("RydARAttestEndpoint") }

    private static func configured(_ key: String) -> URL? {
        #if targetEnvironment(simulator)
        // Simulator replays and test runs must never post synthetic passes to the live site.
        return nil
        #else
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return secureEndpoint(trimmed)
        #endif
    }

    /// Only an https address with a host. Anything else turns uploads off rather than sending in the clear.
    static func secureEndpoint(_ raw: String) -> URL? {
        guard let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    /// Empty when the bundle has no version. `AnonymousPass.body` then returns nil and nothing is sent.
    static var appVersion: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var isConfigured: Bool {
        endpoint != nil && challengeEndpoint != nil && attestEndpoint != nil && signer.isSupported
    }

    func submit(_ batch: [AnonymousPassBody]) {
        guard isConfigured, !batch.isEmpty else { return }
        stateLock.lock()
        guard isConsented(), !store.isCleanupBlocked else {
            stateLock.unlock()
            return
        }
        var start = 0
        while start < batch.count {
            let end = min(batch.count, start + AnonymousPass.maxPassesPerBatch)
            store.append(Array(batch[start..<end]))
            start = end
        }
        if flushingGeneration != nil {
            submittedDuringFlush = true
            stateLock.unlock()
            return
        }
        stateLock.unlock()
        retryPending()
    }

    func retryPending() {
        guard isConfigured else { return }
        stateLock.lock()
        guard isConsented(), !store.isCleanupBlocked, flushingGeneration == nil else {
            stateLock.unlock()
            return
        }
        let started = generation
        flushingGeneration = started
        stateLock.unlock()
        Task.detached(priority: .utility) { [self] in
            await self.flush(generation: started)
        }
    }

    /// Decide under the same lock as submit so a new trip either wakes this worker or starts its own.
    private func shouldFlushAgain(generation started: Int, drained: Bool) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard flushingGeneration == started else { return false }
        if drained && submittedDuringFlush { return true }
        flushingGeneration = nil
        return false
    }

    @discardableResult func prepareForDiscard() -> Bool {
        stateLock.lock()
        let requests = invalidateLocked()
        let persisted = store.prepareRevocation(durable: true)
        stateLock.unlock()
        requests.forEach { $0.cancel() }
        return persisted
    }

    @discardableResult func discardPending(durable: Bool = true) -> Bool {
        stateLock.lock()
        let requests = invalidateLocked()
        store.prepareRevocation(durable: durable)
        let removedBatches = store.eraseWaitingFile()
        let removedKey = keys.clear()
        let succeeded = removedBatches && removedKey
        store.noteCleanup(succeeded: succeeded)
        stateLock.unlock()
        // Cancel only requests owned by this uploader; never invalidate the shared session.
        // Bytes already sent before revocation cannot be recalled.
        requests.forEach { $0.cancel() }
        return succeeded
    }

    private func invalidateLocked() -> [URLSessionDataTask] {
        generation += 1
        flushingGeneration = nil
        let requests = Array(activeRequests.values)
        activeRequests.removeAll()
        return requests
    }

    /// Every asynchronous continuation and state mutation shares the same consent boundary.
    private func withCurrent<T>(_ started: Int, _ work: () -> T) -> T? {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard generation == started, isConsented(), !store.isCleanupBlocked else { return nil }
        return work()
    }

    private func stillCurrent(_ started: Int) -> Bool {
        withCurrent(started) { true } ?? false
    }

    private func usableKey(generation started: Int) -> SigningKey? {
        withCurrent(started) { () -> SigningKey? in
            guard let key = keys.load(), key.consentEpoch == store.epoch else { return nil }
            return key
        } ?? nil
    }

    @discardableResult private func saveKey(_ keyID: String, registered: Bool, generation started: Int) -> Bool {
        withCurrent(started) {
            keys.save(SigningKey(keyID: keyID, registered: registered, consentEpoch: store.epoch))
            return true
        } ?? false
    }

    @discardableResult private func clearKey(generation started: Int) -> Bool {
        withCurrent(started) { keys.clear() } ?? false
    }

    /// Oldest first. Stops at the first batch that has to wait, so a dead network does not
    /// use up every batch's attempts at once.
    func flush(generation started: Int) async {
        repeat {
            let drained = await flushSnapshot(generation: started)
            if !shouldFlushAgain(generation: started, drained: drained) { return }
        } while true
    }

    private func flushSnapshot(generation started: Int) async -> Bool {
        guard let batches = withCurrent(started, {
            submittedDuringFlush = false
            return store.batches()
        }) else { return false }
        for batch in batches {
            guard stillCurrent(started) else { return false }
            var outcome = await send(batch, generation: started)
            guard stillCurrent(started) else { return false }
            if outcome == .unknownKey {
                // The server dropped the key (unused for months) or never had it. One new key, one more try.
                guard clearKey(generation: started) else { return false }
                outcome = await send(batch, generation: started)
                if outcome == .unknownKey { outcome = .retryLater }
            }
            guard let shouldContinue = withCurrent(started, {
                switch outcome {
                case .delivered, .refused:
                    store.remove(id: batch.id)
                    return true
                case .retryLater, .unknownKey:
                    store.recordFailure(id: batch.id)
                    return false
                }
            }), shouldContinue else { return false }
        }
        return true
    }

    func send(_ batch: PendingBatch, generation started: Int) async -> Outcome {
        guard let endpoint, let challengeEndpoint,
              withCurrent(started, { batch.consentEpoch == store.epoch }) == true else { return .retryLater }
        guard let keyID = await registeredKey(generation: started), stillCurrent(started) else { return .retryLater }
        guard let challenge = await fetchChallenge(from: challengeEndpoint, generation: started),
              stillCurrent(started) else { return .retryLater }
        guard let payload = try? PassWire.payload(batch.passes), stillCurrent(started) else { return .refused }
        let hash = PassWire.clientDataHash(challenge: challenge, payload: payload)
        let assertion: Data
        do {
            assertion = try await signer.generateAssertion(keyID, clientDataHash: hash)
        } catch {
            debugLog("App Attest assertion failed: \(error)")
            if AppAttestSigner.isInvalidKey(error) { clearKey(generation: started) }
            return .retryLater
        }
        guard stillCurrent(started) else { return .retryLater }
        let body = PassWire.SignedBatch(
            key_id: keyID,
            assertion: assertion.base64EncodedString(),
            challenge: challenge,
            payload: payload.base64EncodedString()
        )
        guard let data = try? JSONEncoder().encode(body) else { return .refused }
        return Self.outcome(status: await post(data, to: endpoint, generation: started))
    }

    /// The key this install signs with, registered with the server. Makes and registers one if
    /// needed: the only time Apple's attestation service is called.
    func registeredKey(generation started: Int) async -> String? {
        guard stillCurrent(started) else { return nil }
        if let key = usableKey(generation: started), key.registered { return key.keyID }
        guard let attestEndpoint, let challengeEndpoint else { return nil }
        let keyID: String
        if let pending = usableKey(generation: started) {
            keyID = pending.keyID
        } else {
            guard stillCurrent(started), let fresh = try? await signer.generateKey(),
                  saveKey(fresh, registered: false, generation: started) else { return nil }
            keyID = fresh
        }
        guard let challenge = await fetchChallenge(from: challengeEndpoint, generation: started),
              stillCurrent(started) else { return nil }
        let attestation: Data
        do {
            attestation = try await signer.attestKey(keyID, clientDataHash: PassWire.registrationHash(challenge: challenge))
        } catch {
            debugLog("App Attest attestation failed: \(error)")
            // Apple busy: keep the key and try later. Anything else: this key is spent, make a new one next time.
            if (error as? DCError)?.code != .serverUnavailable { clearKey(generation: started) }
            return nil
        }
        guard stillCurrent(started) else { return nil }
        let body = PassWire.Registration(
            key_id: keyID,
            attestation: attestation.base64EncodedString(),
            challenge: challenge
        )
        guard let data = try? JSONEncoder().encode(body) else { return nil }
        let status = await post(data, to: attestEndpoint, generation: started)
        guard stillCurrent(started) else { return nil }
        switch status {
        case .some(200..<300):
            return saveKey(keyID, registered: true, generation: started) ? keyID : nil
        case .some(400), .some(401):
            // The server refused this attestation. A key can be attested only once, so start over.
            clearKey(generation: started)
            return nil
        default:
            return nil
        }
    }

    /// 2xx is stored. 400, 413, and 422 mean the batch itself is wrong and will never be accepted.
    /// 403 means the server does not know the key. Everything else is tried again later.
    static func outcome(status: Int?) -> Outcome {
        guard let status else { return .retryLater }
        if (200..<300).contains(status) { return .delivered }
        if status == 400 || status == 413 || status == 422 { return .refused }
        if status == 403 { return .unknownKey }
        return .retryLater
    }

    /// The task is created, retained and resumed inside the revocation lock. Checking only
    /// before an async URLSession call would leave a gap in which a discarded batch could start.
    private func requestData(_ request: URLRequest, generation started: Int) async -> (Data, URLResponse)? {
        await withCheckedContinuation { continuation in
            stateLock.lock()
            guard generation == started, isConsented(), !store.isCleanupBlocked else {
                stateLock.unlock()
                continuation.resume(returning: nil)
                return
            }
            let id = UUID()
            let task = session.dataTask(with: request) { [self] data, response, error in
                stateLock.lock()
                activeRequests.removeValue(forKey: id)
                let current = generation == started && isConsented() && !store.isCleanupBlocked
                stateLock.unlock()
                if current, error == nil, let data, let response {
                    continuation.resume(returning: (data, response))
                } else {
                    continuation.resume(returning: nil)
                }
            }
            activeRequests[id] = task
            task.resume()
            stateLock.unlock()
        }
    }

    private func post(_ body: Data, to url: URL, generation started: Int) async -> Int? {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.httpBody = body
        guard let reply = await requestData(request, generation: started) else { return nil }
        return (reply.1 as? HTTPURLResponse)?.statusCode
    }

    private func fetchChallenge(from url: URL, generation started: Int) async -> String? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        struct Reply: Decodable { var challenge: String }
        guard let reply = await requestData(request, generation: started),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200,
              reply.0.count <= 4_096,
              let decoded = try? JSONDecoder().decode(Reply.self, from: reply.0),
              PassWire.isPlausibleChallenge(decoded.challenge) else { return nil }
        return decoded.challenge
    }
}

/// Refuses every redirect. The pass endpoint answers directly or not at all.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
