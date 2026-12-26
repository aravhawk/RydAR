import XCTest
@testable import RydAR

final class StatePackTests: XCTestCase {
    private var directory: URL!
    private var store: StatePackStore!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("statepacks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = StatePackStore(directory: directory.appendingPathComponent("installed"))
        let suite = "statepack-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: OfflineUSFlag.defaultsKey)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A box roughly the size of Oklahoma: lon -103...-94.4, lat 33.6...37.
    private let oklahomaOutline: [[Double]] = [[-103.0, 33.6, -94.4, 33.6, -94.4, 37.0, -103.0, 37.0, -103.0, 33.6]]

    private func makePack(code: String = "OK", payload: String = "pack bytes", outline: [[Double]]? = nil) throws -> (StatePackEntry, URL) {
        let file = directory.appendingPathComponent("\(code).pack")
        try Data(payload.utf8).write(to: file)
        let entry = StatePackEntry(
            code: code, name: "Oklahoma", curves: 12, bytes: payload.utf8.count,
            sha256: try PackHash.sha256Hex(of: file), url: "\(code).pack", format: "sqlite",
            sourceExtractDate: "2026-11-28", outline: outline ?? oklahomaOutline
        )
        return (entry, file)
    }

    private func writeManifest(_ entries: [StatePackEntry], version: Int = 1) throws -> URL {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let url = directory.appendingPathComponent("manifest.json")
        try encoder.encode(StatePackManifest(version: version, generated: "2026-11-28", packs: entries)).write(to: url)
        return url
    }

    func testSHA256MatchesKnownVector() throws {
        let file = directory.appendingPathComponent("abc")
        try Data("abc".utf8).write(to: file)
        XCTAssertEqual(try PackHash.sha256Hex(of: file), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testRegionCoversInsideAndMargin() throws {
        let region = try XCTUnwrap(CoverageRegion.from(flatRings: oklahomaOutline))
        XCTAssertTrue(region.covers(latitude: 35.47, longitude: -97.52))
        XCTAssertFalse(region.covers(latitude: 32.78, longitude: -96.80))
        XCTAssertFalse(region.covers(latitude: 37.01, longitude: -97.52))
        XCTAssertTrue(region.covers(latitude: 37.01, longitude: -97.52, marginMeters: CoverageRegion.startMarginMeters))
        XCTAssertFalse(region.covers(latitude: .nan, longitude: -97.52))
        XCTAssertNil(CoverageRegion.from(flatRings: [[1, 2, 3, 4]]))
    }

    func testMergedRegionCoversBothParts() throws {
        let box = try XCTUnwrap(CoverageRegion.from(flatRings: [[-94.0, 33.0, -90.0, 33.0, -90.0, 36.0, -94.0, 36.0, -94.0, 33.0]]))
        let oklahoma = try XCTUnwrap(CoverageRegion.from(flatRings: oklahomaOutline))
        let merged = box.merged(with: oklahoma)
        XCTAssertTrue(merged.covers(latitude: 34.7, longitude: -92.3))
        XCTAssertTrue(merged.covers(latitude: 35.47, longitude: -97.52))
        XCTAssertFalse(merged.covers(latitude: 40.0, longitude: -97.52))
    }

    func testManifestDecodesSnakeCaseAndRejectsOtherVersions() throws {
        let json = """
        {"version":1,"generated":"2026-11-28","packs":[{"code":"OK","name":"Oklahoma","curves":3,"bytes":10,
        "sha256":"00","url":"packs/OK.pack","format":"sqlite","source_extract_date":"2026-11-27"}]}
        """
        let manifest = try StatePackManifest.decode(Data(json.utf8))
        XCTAssertEqual(manifest.packs.first?.sourceExtractDate, "2026-11-27")
        XCTAssertNil(manifest.packs.first?.outline)
        XCTAssertThrowsError(try StatePackManifest.decode(Data(json.replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8))) {
            XCTAssertEqual($0 as? StatePackError, .unsupportedManifestVersion(2))
        }
        XCTAssertThrowsError(try StatePackManifest.decode(Data("{}".utf8))) {
            XCTAssertEqual($0 as? StatePackError, .badManifest)
        }
    }

    func testInstallFromLocalFileManifestVerifiesAndRecords() async throws {
        let (entry, _) = try makePack()
        let manifestURL = try writeManifest([entry])
        let manager = StatePackManager(store: store, manifestURL: manifestURL)
        let manifest = try await manager.fetchManifest()
        let installed = try await manager.install("OK", from: manifest)
        XCTAssertEqual(installed, entry)
        XCTAssertEqual(store.installed().map(\.code), ["OK"])
        let file = try XCTUnwrap(store.packFile(for: "OK"))
        XCTAssertEqual(try String(contentsOf: file), "pack bytes")
        XCTAssertTrue(store.verify("OK"))
    }

    func testChecksumMismatchIsRejectedAndLeavesNothingInstalled() async throws {
        var (entry, _) = try makePack()
        entry.sha256 = String(repeating: "0", count: 64)
        let manager = StatePackManager(store: store, manifestURL: try writeManifest([entry]))
        let manifest = try await manager.fetchManifest()
        do {
            try await manager.install("OK", from: manifest)
            XCTFail("a pack with the wrong sha256 must not install")
        } catch {
            XCTAssertEqual(error as? StatePackError, .checksumMismatch)
        }
        XCTAssertTrue(store.installed().isEmpty)
        XCTAssertNil(store.coverage())
    }

    func testSizeMismatchIsRejected() async throws {
        var (entry, _) = try makePack()
        entry.bytes += 1
        let manager = StatePackManager(store: store, manifestURL: try writeManifest([entry]))
        let manifest = try await manager.fetchManifest()
        do {
            try await manager.install("OK", from: manifest)
            XCTFail("a pack with the wrong size must not install")
        } catch {
            XCTAssertEqual(error as? StatePackError, .sizeMismatch(expected: entry.bytes, actual: entry.bytes - 1))
        }
        XCTAssertTrue(store.installed().isEmpty)
    }

    func testNoManifestURLMeansNoDownloadsAndPlainHttpIsRefused() async throws {
        let none = StatePackManager(store: store, manifestURL: nil)
        do {
            _ = try await none.fetchManifest()
            XCTFail("no manifest is configured")
        } catch {
            XCTAssertEqual(error as? StatePackError, .noManifestConfigured)
        }
        XCTAssertNil(StatePackManager.configuredManifestURL(defaults))
        let insecure = StatePackManager(store: store, manifestURL: URL(string: "http://example.invalid/manifest.json"))
        do {
            _ = try await insecure.fetchManifest()
            XCTFail("plain http is refused")
        } catch {
            XCTAssertEqual(error as? StatePackError, .insecureURL)
        }
    }

    func testUnknownStateIsReported() async throws {
        let (entry, _) = try makePack()
        let manager = StatePackManager(store: store, manifestURL: try writeManifest([entry]))
        let manifest = try await manager.fetchManifest()
        do {
            try await manager.install("TX", from: manifest)
            XCTFail("TX is not in the manifest")
        } catch {
            XCTAssertEqual(error as? StatePackError, .unknownState("TX"))
        }
    }

    func testVerifyDetectsACorruptedInstalledPack() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        let installed = try XCTUnwrap(store.packFile(for: "OK"))
        try Data("tampered!!".utf8).write(to: installed)
        XCTAssertFalse(store.verify("OK"))
    }

    func testReinstallReplacesTheOldVersionAndRemoveDeletesIt() throws {
        let (first, firstFile) = try makePack(payload: "version one")
        try store.install(first, from: firstFile)
        let oldFile = try XCTUnwrap(store.packFile(for: "OK"))
        let (second, secondFile) = try makePack(payload: "version two!")
        try store.install(second, from: secondFile)
        XCTAssertEqual(store.installed(), [second])
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFile.path))
        try store.remove("OK")
        XCTAssertTrue(store.installed().isEmpty)
    }

    func testIndexSurvivesANewStoreInstance() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        let reopened = StatePackStore(directory: store.directory)
        XCTAssertEqual(reopened.installed(), [entry])
        XCTAssertNotNil(reopened.coverage())
    }

    func testInstallPreservesUnreadableIndexAndCleansUpDownload() throws {
        let (first, file) = try makePack()
        try store.install(first, from: file)
        let index = store.directory.appendingPathComponent("index.json")
        let damaged = Data("[{".utf8)
        try damaged.write(to: index)
        let (second, download) = try makePack(code: "TX")

        XCTAssertThrowsError(try store.install(second, from: download))
        XCTAssertEqual(try Data(contentsOf: index), damaged)
        XCTAssertFalse(FileManager.default.fileExists(atPath: download.path))
        let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        XCTAssertEqual(files.filter { $0.hasSuffix(".pack") }.count, 1)
    }

    func testRemovalPreservesUnreadableIndexAndInstalledFile() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        let installed = try XCTUnwrap(store.packFile(for: entry.code))
        let index = store.directory.appendingPathComponent("index.json")
        let damaged = Data("[{".utf8)
        try damaged.write(to: index)

        XCTAssertThrowsError(try store.remove(entry.code))
        XCTAssertEqual(try Data(contentsOf: index), damaged)
        XCTAssertTrue(FileManager.default.fileExists(atPath: installed.path))
    }

    func testIndexReadErrorDoesNotLeaveAnUnindexedPack() throws {
        let index = store.directory.appendingPathComponent("index.json")
        try FileManager.default.createDirectory(at: index, withIntermediateDirectories: true)
        let (entry, download) = try makePack()

        XCTAssertThrowsError(try store.install(entry, from: download))
        XCTAssertFalse(FileManager.default.fileExists(atPath: download.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.directory.path), ["index.json"])
    }

    private func makeImmutable(_ file: URL) throws {
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file.path)
        addTeardownBlock {
            try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file.path)
        }
    }

    func testFailedIndexWriteKeepsPreviousVersionWithoutOrphaningReplacement() throws {
        let (first, file) = try makePack()
        try store.install(first, from: file)
        let index = store.directory.appendingPathComponent("index.json")
        let (replacement, download) = try makePack(payload: "replacement")
        try makeImmutable(index)

        XCTAssertThrowsError(try store.install(replacement, from: download))
        XCTAssertEqual(store.installed(), [first])
        XCTAssertTrue(store.verify(first.code))
        let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        XCTAssertEqual(files.filter { $0.hasSuffix(".pack") }.count, 1)
    }

    func testFailedPackDeletionKeepsEntryForRetry() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        let installed = try XCTUnwrap(store.packFile(for: entry.code))
        try makeImmutable(installed)

        XCTAssertThrowsError(try store.remove(entry.code))
        XCTAssertEqual(store.installed(), [entry])
        XCTAssertTrue(store.verify(entry.code))
    }

    func testFailedIndexWriteOnRemovalKeepsThePack() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        let index = store.directory.appendingPathComponent("index.json")
        try makeImmutable(index)

        XCTAssertThrowsError(try store.remove(entry.code))
        XCTAssertEqual(store.installed(), [entry])
        XCTAssertTrue(store.verify(entry.code))
    }

    func testReplacementDoesNotHideAnUndeletablePreviousPack() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        let installed = try XCTUnwrap(store.packFile(for: entry.code))
        let (replacement, download) = try makePack(payload: "replacement")
        try makeImmutable(installed)

        XCTAssertThrowsError(try store.install(replacement, from: download))
        XCTAssertEqual(store.installed(), [entry])
        XCTAssertTrue(store.verify(entry.code))
        let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        XCTAssertEqual(files.filter { $0.hasSuffix(".pack") }.count, 1)
    }

    func testFlagOffIgnoresInstalledPacksAndKeepsLegacyCopy() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        defaults.set(false, forKey: MultiStateFlag.defaultsKey)
        XCTAssertFalse(MultiStateFlag.isEnabled(defaults))
        XCTAssertEqual(AppCoverage.current(defaults: defaults, packs: store)?.rings.count, CoverageRegion.bundled?.rings.count)
        XCTAssertFalse(AppCoverage.current(defaults: defaults, packs: store)?.covers(latitude: 35.47, longitude: -97.52) ?? false)
        XCTAssertEqual(CoverageCopy.outsideHeadline(defaults), "Outside coverage")
        XCTAssertEqual(CoverageCopy.homeExplanation(defaults), "RydAR doesn't have curve data for this area. No warnings will play here.")
        XCTAssertEqual(CoverageCopy.allRegions(defaults), "All coverage")
    }

    func testFlagOnAddsInstalledStatesAndStillRefusesElsewhere() throws {
        let (entry, file) = try makePack()
        try store.install(entry, from: file)
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        let region = try XCTUnwrap(AppCoverage.current(defaults: defaults, packs: store))
        XCTAssertTrue(region.covers(latitude: 35.47, longitude: -97.52), "Oklahoma City, pack installed")
        XCTAssertFalse(region.covers(latitude: 32.78, longitude: -96.80), "Dallas, no pack: stays outside coverage")
        if let arkansas = CoverageRegion.bundled {
            XCTAssertTrue(region.covers(latitude: 34.7465, longitude: -92.2896), "Little Rock stays covered")
            XCTAssertEqual(region.rings.count, arkansas.rings.count + 1)
        }
        XCTAssertEqual(CoverageCopy.outsideHeadline(defaults), "Outside coverage")
        XCTAssertFalse(CoverageCopy.homeExplanation(defaults).contains("Arkansas"))
        try store.remove("OK")
        XCTAssertFalse(AppCoverage.current(defaults: defaults, packs: store)?.covers(latitude: 35.47, longitude: -97.52) ?? false)
    }

    func testCommittedManifestDecodes() throws {
        let manifest = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("data/state-manifest.json")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: manifest.path), "data/state-manifest.json is not next to the sources")
        let decoded = try StatePackManifest.decode(Data(contentsOf: manifest))
        XCTAssertFalse(decoded.packs.isEmpty)
        for pack in decoded.packs {
            XCTAssertEqual(pack.sha256.count, 64, pack.code)
            XCTAssertGreaterThan(pack.bytes, 0, pack.code)
        }
    }
}
