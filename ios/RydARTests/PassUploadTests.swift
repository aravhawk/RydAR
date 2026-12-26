import CryptoKit
import DeviceCheck
import XCTest
@testable import RydAR

final class PassUploadTests: XCTestCase {
    private var storeURL: URL!

    override func setUp() {
        storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pending-\(UUID().uuidString).json")
        StubProtocol.reset()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: storeURL)
        StubProtocol.reset()
    }

    func testStoreKeepsBatchesUntilRemovedAndDropsOldOrOverTriedOnes() {
        let store = PendingPassStore(url: storeURL)
        let now = Date()
        store.append([pass("007-2-3")], now: now.addingTimeInterval(-15 * 24 * 3600))
        store.append([pass("143-9-1")], now: now)
        let kept = store.batches(now: now)
        XCTAssertEqual(kept.map { $0.passes[0].curve_id }, ["143-9-1"], "a batch older than 14 days is dropped")
        for _ in 0..<PendingPassStore.maxAttempts { store.recordFailure(id: kept[0].id) }
        XCTAssertTrue(store.batches(now: now).isEmpty, "a batch is dropped after its last attempt")
        store.append([pass("119-4-8")], now: now)
        store.removeAll()
        XCTAssertTrue(store.batches(now: now).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.path))
    }

    func testStoreCapsTheNumberOfWaitingBatches() {
        let store = PendingPassStore(url: storeURL)
        for index in 0..<(PendingPassStore.maxBatches + 5) {
            store.append([pass("007-2-\(index + 1)")])
        }
        let kept = store.batches()
        XCTAssertEqual(kept.count, PendingPassStore.maxBatches)
        XCTAssertEqual(kept.first?.passes[0].curve_id, "007-2-6", "the oldest are dropped first")
    }

    func testOnlyAnHTTPSEndpointIsUsed() {
        XCTAssertEqual(PassUpload.secureEndpoint("https://rydar.org/api/pass")?.absoluteString, "https://rydar.org/api/pass")
        XCTAssertNil(PassUpload.secureEndpoint("http://rydar.org/api/pass"))
        XCTAssertNil(PassUpload.secureEndpoint("ftp://rydar.org/api/pass"))
        XCTAssertNil(PassUpload.secureEndpoint("https://user:secret@rydar.org/api/pass"))
        XCTAssertNil(PassUpload.secureEndpoint("rydar.org/api/pass"))
        XCTAssertNil(PassUpload.secureEndpoint(""))
    }

    func testUploadSessionKeepsNothing() {
        let configuration = PassUpload.privateSession.configuration
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCache)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertEqual(configuration.httpCookieAcceptPolicy, .never)
    }

    func testStatusCodesDecideWhetherToRetry() {
        XCTAssertEqual(PassUpload.outcome(status: 200), .delivered)
        XCTAssertEqual(PassUpload.outcome(status: 400), .refused)
        XCTAssertEqual(PassUpload.outcome(status: 413), .refused)
        XCTAssertEqual(PassUpload.outcome(status: 403), .unknownKey)
        XCTAssertEqual(PassUpload.outcome(status: 401), .retryLater)
        XCTAssertEqual(PassUpload.outcome(status: 409), .retryLater)
        XCTAssertEqual(PassUpload.outcome(status: 503), .retryLater)
        XCTAssertEqual(PassUpload.outcome(status: nil), .retryLater)
    }

    func testTheFirstTripRegistersAKeyThenSignsTheExactPayload() async throws {
        let signer = FakeSigner()
        let keys = MemoryKeys()
        let upload = makeUpload(signer: signer, keys: keys)
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3"), pass("143-9-1")])
        await upload.flush(generation: 0)

        XCTAssertTrue(upload.store.batches().isEmpty, "a delivered batch leaves the phone")
        XCTAssertEqual(signer.attested, ["key-1"], "Apple attests the key once")
        XCTAssertEqual(keys.load(), SigningKey(keyID: "key-1", registered: true))
        XCTAssertEqual(StubProtocol.posts.map(\.path), ["/api/attest", "/api/pass"])

        let registration = try json(StubProtocol.posts[0].body)
        XCTAssertEqual(registration["key_id"], "key-1")
        XCTAssertEqual(signer.attestHashes, [Data(SHA256.hash(data: Data("rydar-attest-v1\n\(Self.challenge)".utf8)))])

        let batch = try json(StubProtocol.posts[1].body)
        XCTAssertEqual(batch["key_id"], "key-1")
        XCTAssertEqual(batch["challenge"], Self.challenge)
        XCTAssertEqual(batch["assertion"], Data("assertion-1".utf8).base64EncodedString())
        let payload = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(batch["payload"])))
        let decoded = try JSONDecoder().decode(PassWire.Payload.self, from: payload)
        XCTAssertEqual(decoded.passes.map(\.curve_id), ["007-2-3", "143-9-1"])
        var signed = Data("rydar-pass-v1\n\(Self.challenge)\n".utf8)
        signed.append(payload)
        XCTAssertEqual(signer.assertHashes, [Data(SHA256.hash(data: signed))])
    }

    func testLaterTripsReuseTheKeyWithoutCallingApple() async {
        let signer = FakeSigner()
        let upload = makeUpload(signer: signer, keys: MemoryKeys())
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3")])
        upload.store.append([pass("143-9-1")])
        await upload.flush(generation: 0)
        upload.store.append([pass("119-4-8")])
        await upload.flush(generation: 0)
        XCTAssertEqual(signer.generated, 1)
        XCTAssertEqual(signer.attested.count, 1)
        XCTAssertEqual(signer.assertHashes.count, 3)
        XCTAssertEqual(StubProtocol.posts.map(\.path), ["/api/attest", "/api/pass", "/api/pass", "/api/pass"])
    }

    func testDiscardingForgetsTheKeySoTheNextTripCannotBeLinked() async {
        let signer = FakeSigner()
        let keys = MemoryKeys()
        let upload = makeUpload(signer: signer, keys: keys)
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3")])
        await upload.flush(generation: 0)
        upload.discardPending()
        XCTAssertNil(keys.load())
        upload.store.append([pass("143-9-1")])
        await upload.flush(generation: 1)
        XCTAssertEqual(signer.attested, ["key-1", "key-2"])
    }

    func testAKeyTheServerForgotIsReplacedAndTheBatchStillGoes() async {
        let signer = FakeSigner()
        let keys = MemoryKeys()
        keys.save(SigningKey(keyID: "old-key", registered: true))
        let upload = makeUpload(signer: signer, keys: keys)
        var forgot = true
        StubProtocol.respond = { request in
            if request.url?.path == "/api/pass", forgot {
                forgot = false
                return (403, Data())
            }
            return Self.server()(request)
        }
        upload.store.append([pass("007-2-3")])
        await upload.flush(generation: 0)
        XCTAssertTrue(upload.store.batches().isEmpty)
        XCTAssertEqual(keys.load(), SigningKey(keyID: "key-1", registered: true))
    }

    func testAnInvalidKeyIsDroppedAndTheBatchWaits() async {
        let signer = FakeSigner()
        signer.assertionError = DCError(.invalidKey)
        let keys = MemoryKeys()
        keys.save(SigningKey(keyID: "restored-key", registered: true))
        let upload = makeUpload(signer: signer, keys: keys)
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3")])
        await upload.flush(generation: 0)
        XCTAssertNil(keys.load(), "a key iOS calls invalid is never reused")
        XCTAssertEqual(upload.store.batches().first?.attempts, 1)
    }

    func testABusyAttestationServiceKeepsTheKeyForLater() async {
        let signer = FakeSigner()
        signer.attestError = DCError(.serverUnavailable)
        let keys = MemoryKeys()
        let upload = makeUpload(signer: signer, keys: keys)
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3")])
        await upload.flush(generation: 0)
        XCTAssertEqual(keys.load(), SigningKey(keyID: "key-1", registered: false))
        XCTAssertEqual(upload.store.batches().count, 1)
        signer.attestError = nil
        await upload.flush(generation: 0)
        XCTAssertEqual(signer.generated, 1, "the same key is attested once Apple answers")
        XCTAssertTrue(upload.store.batches().isEmpty)
    }

    func testServerTroubleKeepsTheBatchAndARefusalDropsIt() async {
        let upload = makeUpload(signer: FakeSigner(), keys: MemoryKeys())
        StubProtocol.respond = { request in
            request.url?.path == "/api/pass" ? (503, Data()) : Self.server()(request)
        }
        upload.store.append([pass("007-2-3")])
        await upload.flush(generation: 0)
        XCTAssertEqual(upload.store.batches().first?.attempts, 1)

        StubProtocol.respond = { request in
            request.url?.path == "/api/pass" ? (400, Data()) : Self.server()(request)
        }
        await upload.flush(generation: 0)
        XCTAssertTrue(upload.store.batches().isEmpty)
    }

    func testTripSubmittedDuringUploadIsSentBeforeTheWorkerStops() async {
        let remaining = await submitOverlappingTrips(status: 200)
        XCTAssertEqual(StubProtocol.posts.filter { $0.path == "/api/pass" }.count, 2)
        XCTAssertTrue(remaining.isEmpty)
    }

    func testTripSubmittedDuringUploadDoesNotForceAnImmediateRetryOnServerFailure() async {
        let remaining = await submitOverlappingTrips(status: 503)
        XCTAssertEqual(StubProtocol.posts.filter { $0.path == "/api/pass" }.count, 1)
        XCTAssertEqual(remaining.map(\.attempts), [1, 0])
    }

    private func submitOverlappingTrips(status: Int) async -> [PendingBatch] {
        let gate = SuspensionGate()
        let signer = FakeSigner()
        signer.assertionGate = gate
        let store = PendingPassStore(url: storeURL)
        let finished = expectation(description: "upload worker released its key store")
        StubProtocol.respond = { request in
            request.url?.path == "/api/pass" ? (status, Data()) : Self.server()(request)
        }
        // Leave the worker as the uploader's only owner before resuming the first request.
        do {
            let keys = MemoryKeys()
            keys.onRelease = { finished.fulfill() }
            let upload = makeUpload(signer: signer, keys: keys, store: store)
            upload.submit([pass("007-2-3")])
            await fulfillment(of: [gate.entered], timeout: 5)
            upload.submit([pass("143-9-1")])
            XCTAssertEqual(store.batches().count, 2)
        }
        gate.release()
        await fulfillment(of: [finished], timeout: 5)
        return store.batches()
    }

    func testNoChallengeMeansNothingIsSigned() async {
        let signer = FakeSigner()
        let upload = makeUpload(signer: signer, keys: MemoryKeys())
        StubProtocol.respond = { _ in (503, Data()) }
        upload.store.append([pass("007-2-3")])
        await upload.flush(generation: 0)
        XCTAssertTrue(signer.attested.isEmpty)
        XCTAssertTrue(signer.assertHashes.isEmpty)
        XCTAssertEqual(upload.store.batches().count, 1)
    }

    func testAnUnsupportedDeviceSendsNothing() {
        let signer = FakeSigner()
        signer.supported = false
        let upload = makeUpload(signer: signer, keys: MemoryKeys())
        XCTAssertFalse(upload.isConfigured)
        upload.submit([pass("007-2-3")])
        XCTAssertTrue(upload.store.batches().isEmpty)
    }

    func testDiscardStopsAFlushThatHasNotStarted() async {
        let signer = FakeSigner()
        let upload = makeUpload(signer: signer, keys: MemoryKeys())
        upload.store.append([pass("007-2-3")])
        upload.discardPending()
        await upload.flush(generation: 0)
        XCTAssertTrue(signer.assertHashes.isEmpty)
        XCTAssertTrue(upload.store.batches().isEmpty)
    }

    func testDiscardWhileAssertionIsSuspendedStopsNewPassPost() async {
        let signer = FakeSigner()
        let gate = SuspensionGate()
        signer.assertionGate = gate
        let keys = MemoryKeys()
        keys.save(SigningKey(keyID: "already-registered", registered: true))
        let upload = makeUpload(signer: signer, keys: keys)
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3")])
        let work = Task { await upload.flush(generation: 0) }
        await fulfillment(of: [gate.entered], timeout: 5)
        XCTAssertTrue(upload.discardPending())
        gate.release()
        await work.value
        XCTAssertTrue(StubProtocol.posts.isEmpty)
        XCTAssertEqual(signer.generated, 0)
        XCTAssertNil(keys.load())
        XCTAssertTrue(upload.store.batches().isEmpty)
    }

    func testDiscardWhileAttestationIsSuspendedStopsRegistrationAndPassPost() async {
        let signer = FakeSigner()
        let gate = SuspensionGate()
        signer.attestGate = gate
        let keys = MemoryKeys()
        let upload = makeUpload(signer: signer, keys: keys)
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3")])
        let work = Task { await upload.flush(generation: 0) }
        await fulfillment(of: [gate.entered], timeout: 5)
        XCTAssertTrue(upload.discardPending())
        gate.release()
        await work.value
        XCTAssertTrue(StubProtocol.posts.isEmpty)
        XCTAssertEqual(signer.generated, 1)
        XCTAssertTrue(signer.assertHashes.isEmpty)
        XCTAssertNil(keys.load())
    }

    func testDiscardWhileChallengeIsSuspendedCancelsRequestWithoutSigningOrPosting() async {
        let signer = FakeSigner()
        let keys = MemoryKeys()
        keys.save(SigningKey(keyID: "already-registered", registered: true))
        let upload = makeUpload(signer: signer, keys: keys)
        let gate = SuspensionGate()
        StubProtocol.respond = Self.server()
        StubProtocol.challengeGate = gate
        upload.store.append([pass("007-2-3")])
        let work = Task { await upload.flush(generation: 0) }
        await fulfillment(of: [gate.entered], timeout: 5)
        XCTAssertTrue(upload.discardPending())
        gate.release()
        await work.value
        XCTAssertTrue(StubProtocol.posts.isEmpty)
        XCTAssertTrue(signer.assertHashes.isEmpty)
        XCTAssertEqual(signer.generated, 0)
        XCTAssertNil(keys.load())
    }

    func testDiscardWhileKeyGenerationIsSuspendedDoesNotSaveTheReturnedKey() async {
        let signer = FakeSigner()
        let gate = SuspensionGate()
        signer.generationGate = gate
        let keys = MemoryKeys()
        let upload = makeUpload(signer: signer, keys: keys)
        StubProtocol.respond = Self.server()
        upload.store.append([pass("007-2-3")])
        let work = Task { await upload.flush(generation: 0) }
        await fulfillment(of: [gate.entered], timeout: 5)
        XCTAssertTrue(upload.discardPending())
        gate.release()
        await work.value
        XCTAssertTrue(StubProtocol.posts.isEmpty)
        XCTAssertTrue(signer.attested.isEmpty)
        XCTAssertNil(keys.load())
    }

    func testConsentEpochSurvivesFailedDeletionAndReopenedStore() async throws {
        let suite = "rydar-pass-consent-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PendingPassStore(url: storeURL, defaults: defaults,
                                     removeFile: { _ in throw CocoaError(.fileWriteNoPermission) })
        let keys = MemoryKeys()
        keys.save(SigningKey(keyID: "old-key", registered: true))
        keys.failClear = true
        let upload = makeUpload(signer: FakeSigner(), keys: keys, store: store)
        store.append([pass("007-2-3")])
        XCTAssertFalse(upload.discardPending())
        XCTAssertTrue(defaults.bool(forKey: PendingPassStore.cleanupFailureKey))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.path), "deletion really failed")
        XCTAssertEqual(keys.load()?.keyID, "old-key")
        XCTAssertTrue(store.batches().isEmpty)
        let reopened = PendingPassStore(url: storeURL, defaults: defaults)
        XCTAssertNotNil(reopened.epoch)
        XCTAssertTrue(reopened.batches().isEmpty, "revoked old data must not reappear after restart")
        XCTAssertTrue(reopened.isCleanupBlocked, "sharing remains paused after restart")
        let freshSigner = FakeSigner()
        let next = makeUpload(signer: freshSigner, keys: keys, store: reopened)
        StubProtocol.respond = Self.server()
        next.submit([pass("143-9-1")])
        await next.flush(generation: 0)
        XCTAssertTrue(StubProtocol.posts.isEmpty, "re-opt-in cannot revive old data")
        XCTAssertTrue(reopened.batches().isEmpty, "do not queue new passes while cleanup is blocked")
        XCTAssertEqual(freshSigner.generated, 0)
        keys.failClear = false
        XCTAssertTrue(next.discardPending(), "successful retry releases the cleanup block")
        XCTAssertFalse(defaults.bool(forKey: PendingPassStore.cleanupFailureKey))
        reopened.append([pass("143-9-1")])
        await next.flush(generation: 1)
        XCTAssertEqual(freshSigner.generated, 1)
        XCTAssertEqual(keys.load()?.keyID, "key-1")
        XCTAssertEqual(keys.load()?.consentEpoch, reopened.epoch)
        XCTAssertEqual(StubProtocol.posts.map(\.path), ["/api/attest", "/api/pass"])
        let posted = try json(StubProtocol.posts[1].body)
        let payload = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(posted["payload"])))
        let decoded = try JSONDecoder().decode(PassWire.Payload.self, from: payload)
        XCTAssertEqual(decoded.passes.map(\.curve_id), ["143-9-1"])
    }

    func testPreparedResetBlocksAReopenedStoreBeforeDeletingAnything() async throws {
        let suite = "rydar-pass-reset-preparation-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PendingPassStore(url: storeURL, defaults: defaults)
        let keys = MemoryKeys()
        keys.save(SigningKey(keyID: "old-key", registered: true))
        let upload = makeUpload(signer: FakeSigner(), keys: keys, store: store)
        store.append([pass("007-2-3")])
        XCTAssertTrue(upload.prepareForDiscard())
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.path), "the local erase has not started")
        XCTAssertEqual(keys.load()?.keyID, "old-key")
        let reopenedDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let reopened = PendingPassStore(url: storeURL, defaults: reopenedDefaults)
        XCTAssertTrue(reopened.isCleanupBlocked)
        XCTAssertTrue(reopened.batches().isEmpty)
        let next = makeUpload(signer: FakeSigner(), keys: keys, store: reopened)
        StubProtocol.respond = Self.server()
        await next.flush(generation: 0)
        XCTAssertTrue(StubProtocol.posts.isEmpty)
        XCTAssertTrue(next.discardPending())
        XCTAssertFalse(reopened.isCleanupBlocked)
        XCTAssertNil(keys.load())
    }

    private static let challenge = "v1.1700000000.abcdefghijklmnop.signature"

    private static func server() -> (URLRequest) -> (Int, Data) {
        { request in
            switch request.url?.path {
            case "/api/challenge": return (200, Data(#"{"challenge":"\#(challenge)"}"#.utf8))
            case "/api/attest": return (200, Data(#"{"registered":true}"#.utf8))
            default: return (200, Data(#"{"stored":1}"#.utf8))
            }
        }
    }

    private func json(_ data: Data) throws -> [String: String] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
    }

    private func makeUpload(signer: FakeSigner, keys: MemoryKeys,
                            store: PendingPassStore? = nil) -> PassUpload {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return PassUpload(
            endpoint: URL(string: "https://rydar.test/api/pass"),
            challengeEndpoint: URL(string: "https://rydar.test/api/challenge"),
            attestEndpoint: URL(string: "https://rydar.test/api/attest"),
            session: URLSession(configuration: configuration),
            store: store ?? PendingPassStore(url: storeURL),
            signer: signer,
            keys: keys,
            isConsented: { true }
        )
    }

    private func pass(_ id: String) -> AnonymousPassBody {
        AnonymousPassBody(curve_id: id, direction: "N", speed_band_mph: 31.5, hour_bucket: 9, app_version: "1.0.0")
    }
}

private final class FakeSigner: PassSigning {
    var supported = true
    var generated = 0
    var attested: [String] = []
    var attestHashes: [Data] = []
    var assertHashes: [Data] = []
    var attestError: Error?
    var assertionError: Error?
    var generationGate: SuspensionGate?
    var attestGate: SuspensionGate?
    var assertionGate: SuspensionGate?
    var isSupported: Bool { supported }

    func generateKey() async throws -> String {
        generated += 1
        await generationGate?.pause()
        return "key-\(generated)"
    }

    func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data {
        await attestGate?.pause()
        if let attestError { throw attestError }
        attested.append(keyID)
        attestHashes.append(clientDataHash)
        return Data("attestation-\(attested.count)".utf8)
    }

    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data {
        await assertionGate?.pause()
        if let assertionError { throw assertionError }
        assertHashes.append(clientDataHash)
        return Data("assertion-\(assertHashes.count)".utf8)
    }
}

private final class MemoryKeys: SigningKeyStoring {
    var onRelease: (() -> Void)?
    deinit { onRelease?() }

    private var key: SigningKey?
    var failClear = false
    func load() -> SigningKey? { key }
    func save(_ key: SigningKey) { self.key = key }
    @discardableResult func clear() -> Bool {
        guard !failClear else { return false }
        key = nil
        return true
    }
}

/// A deterministic suspension point, released even if an assertion times out.
private final class SuspensionGate {
    let entered = XCTestExpectation(description: "asynchronous operation suspended")
    private let lock = NSLock()
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    func pause() async {
        await withCheckedContinuation { next in
            lock.lock()
            if released {
                lock.unlock()
                next.resume()
                return
            }
            continuation = next
            lock.unlock()
            entered.fulfill()
        }
    }

    func release() {
        lock.lock()
        released = true
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume()
    }
}

private final class StubProtocol: URLProtocol {
    static var respond: (URLRequest) -> (Int, Data) = { _ in (500, Data()) }
    static var posts: [(path: String, body: Data)] = []
    static var challengeGate: SuspensionGate?
    private let stopLock = NSLock()
    private var stopped = false

    static func reset() {
        respond = { _ in (500, Data()) }
        posts = []
        challengeGate = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if request.url?.path == "/api/challenge", let gate = Self.challengeGate {
            Task { [weak self] in
                await gate.pause()
                self?.finishLoading()
            }
            return
        }
        finishLoading()
    }

    private func finishLoading() {
        stopLock.lock()
        let wasStopped = stopped
        stopLock.unlock()
        guard !wasStopped else { return }
        if request.httpMethod == "POST", let body = request.httpBody ?? request.httpBodyStream.map(Self.read) {
            Self.posts.append((request.url?.path ?? "", body))
        }
        let (status, data) = Self.respond(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        stopLock.lock()
        stopped = true
        stopLock.unlock()
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
