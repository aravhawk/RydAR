import CoreLocation
import XCTest
@testable import RydAR

/// Non-Arkansas curves from an installed state pack reaching the trip engine's inputs, behind
/// `rydar.multiStateCoverage`. The pack is a real RYDC file (StatePackFixture), installed through a
/// local-file manifest like a download would be.
final class MultiStateStoreTests: XCTestCase {
    private var directory: URL!
    private var packs: StatePackStore!
    private var defaults: UserDefaults!

    /// Stands in for the bundled Arkansas store.
    private struct ArkansasStub: CurveStore {
        static let curve = Curve(
            id: "007-2-3", county: "Benton", roadName: "N Old Wire Rd", surface: .unpaved, radiusFeet: 114.5,
            deflectionDegrees: 139.2, qualityFlags: "", roadClass: "County", closedLoop: false,
            latitude: 36.275376, longitude: -94.117058, minLatitude: 36.27487, maxLatitude: 36.275379,
            minLongitude: -94.117497, maxLongitude: -94.116852,
            coordinates: [MapPoint(longitude: -94.117497, latitude: 36.27487), MapPoint(longitude: -94.116852, latitude: 36.275379)]
        )

        func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] {
            Geo.distanceMeters(fromLat: latitude, fromLon: longitude, toLat: Self.curve.latitude, toLon: Self.curve.longitude) <= radiusMeters
                ? [Self.curve] : []
        }

        func curve(id: String) -> Curve? { id == Self.curve.id ? Self.curve : nil }
    }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("multistate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        packs = StatePackStore(directory: directory.appendingPathComponent("installed"))
        let suite = "multistate-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: OfflineUSFlag.defaultsKey)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func installOklahoma() async throws {
        let file = directory.appendingPathComponent("OK.rydc")
        try StatePackFixture.oklahoma.write(to: file)
        let entry = StatePackEntry(
            code: "OK", name: "Oklahoma", curves: 10, bytes: StatePackFixture.oklahoma.count,
            sha256: try PackHash.sha256Hex(of: file), url: "OK.rydc", format: "rydc",
            sourceExtractDate: "2026-11-28", outline: StatePackFixture.oklahomaOutline
        )
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let manifestURL = directory.appendingPathComponent("manifest.json")
        try encoder.encode(StatePackManifest(version: 1, generated: "2026-11-28", packs: [entry])).write(to: manifestURL)
        let manager = StatePackManager(store: packs, manifestURL: manifestURL)
        try await manager.install("OK", from: try await manager.fetchManifest())
    }

    func testCoverageAndCurvesRecoverAfterTemporaryIndexReadFailure() async throws {
        try await installOklahoma()
        let index = packs.directory.appendingPathComponent("index.json")
        let saved = try Data(contentsOf: index)
        try Data("[{".utf8).write(to: index)
        XCTAssertNil(packs.coverage())
        XCTAssertTrue(packs.openStores().isEmpty)

        try saved.write(to: index, options: .atomic)
        XCTAssertEqual(packs.installed().map(\.code), ["OK"])
        XCTAssertEqual(packs.coverage()?.covers(
            latitude: StatePackFixture.curveLatitude, longitude: StatePackFixture.curveLongitude
        ), true)
        XCTAssertEqual(packs.openStores().first?.curve(id: StatePackFixture.curveID)?.roadName, StatePackFixture.curveRoad)
    }

    func testAnInstalledPackAnswersCurveLookupsInANonArkansasState() async throws {
        try await installOklahoma()
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        let store = BundledCurveStore.compose(bundled: ArkansasStub(), defaults: defaults, packs: packs)
        XCTAssertTrue(store is MultiStateCurveStore)

        let near = store.curves(nearLatitude: StatePackFixture.curveLatitude, longitude: StatePackFixture.curveLongitude, radiusMeters: 200)
        let curve = try XCTUnwrap(near.first { $0.id == StatePackFixture.curveID })
        XCTAssertEqual(curve.roadName, StatePackFixture.curveRoad)
        XCTAssertEqual(curve.county, "Oklahoma")
        XCTAssertEqual(curve.radiusFeet, 207.04, accuracy: 0.05)
        XCTAssertGreaterThan(curve.coordinates.count, 3)
        XCTAssertTrue(canWarn(on: curve))
        XCTAssertEqual(store.curve(id: StatePackFixture.curveID)?.id, StatePackFixture.curveID)

        let arkansas = store.curves(nearLatitude: 36.275376, longitude: -94.117058, radiusMeters: 200)
        XCTAssertEqual(arkansas.map(\.id), ["007-2-3"], "Arkansas stays answered by the bundled store")
        XCTAssertNotNil(store.curve(id: "007-2-3"))
        XCTAssertTrue(store.curves(nearLatitude: 32.78, longitude: -96.80, radiusMeters: 5_000).isEmpty, "Dallas has no pack")
    }

    func testTheTripMatcherMatchesAPackCurveWhenDrivingAlongIt() async throws {
        try await installOklahoma()
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        let store = BundledCurveStore.compose(bundled: ArkansasStub(), defaults: defaults, packs: packs)
        let curve = try XCTUnwrap(store.curve(id: StatePackFixture.curveID))
        let path = curve.coordinates
        let first = path[0]
        let second = path[1]
        let heading = atan2((second.longitude - first.longitude) * Geo.metersPerDegreeLongitude(first.latitude),
                            (second.latitude - first.latitude) * Geo.metersPerDegreeLatitude)
        let courseDegrees = (heading * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)

        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        var matched = Set<String>()
        let start = Date()
        for step in 0..<8 {
            let back = 120.0 - Double(step) * 12
            let latitude = first.latitude - back * cos(heading) / Geo.metersPerDegreeLatitude
            let longitude = first.longitude - back * sin(heading) / Geo.metersPerDegreeLongitude(first.latitude)
            let moment = start.addingTimeInterval(Double(step))
            let fix = LocationFix(
                latitude: latitude, longitude: longitude, speedMps: 12, speedAccuracyMps: 1,
                courseDegrees: courseDegrees, horizontalAccuracyMeters: 5, timestamp: moment
            )
            let nearby = store.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: 550)
            if let id = matcher.ingest(fix: fix, nearby: nearby, now: moment).matchedCurveID { matched.insert(id) }
        }
        XCTAssertTrue(matched.contains(StatePackFixture.curveID), "matched \(matched)")
    }

    func testFlagOffIsTheBundledStoreItselfAndIgnoresInstalledPacks() async throws {
        try await installOklahoma()
        defaults.set(false, forKey: MultiStateFlag.defaultsKey)
        let bundled = ArkansasStub()
        let store = BundledCurveStore.compose(bundled: bundled, defaults: defaults, packs: packs)
        XCTAssertTrue(store is ArkansasStub, "flag off returns the bundled store unchanged")
        XCTAssertNil(store.curve(id: StatePackFixture.curveID))
        XCTAssertTrue(store.curves(nearLatitude: StatePackFixture.curveLatitude, longitude: StatePackFixture.curveLongitude, radiusMeters: 200).isEmpty)
    }

    func testFlagOnWithNoPackStillAnswersArkansasAndPicksUpALaterInstall() async throws {
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        let store = BundledCurveStore.compose(bundled: ArkansasStub(), defaults: defaults, packs: packs)
        XCTAssertNotNil(store.curve(id: "007-2-3"))
        XCTAssertNil(store.curve(id: StatePackFixture.curveID))
        try await installOklahoma()
        XCTAssertNotNil(store.curve(id: StatePackFixture.curveID), "a pack installed while the app runs is used without a relaunch")
        try packs.remove("OK")
        XCTAssertNil(store.curve(id: StatePackFixture.curveID))
    }

    func testTheShippedDefaultIsOneConstantAndAStoredValueOverridesIt() {
        XCTAssertEqual(MultiStateFlag.isEnabled(defaults), MultiStateFlag.defaultEnabled)
        defaults.set(!MultiStateFlag.defaultEnabled, forKey: MultiStateFlag.defaultsKey)
        XCTAssertEqual(MultiStateFlag.isEnabled(defaults), !MultiStateFlag.defaultEnabled)
    }

    #if !os(Linux)
    func testOutsideCoverageStaysForAreasWithoutAPack() async throws {
        func readiness(latitude: Double, longitude: Double) -> TripReadiness {
            TripReadiness.evaluate(
                authorization: .authorizedWhenInUse, accuracy: .fullAccuracy, latitude: latitude, longitude: longitude,
                coverage: AppCoverage.current(defaults: defaults, packs: packs)
            )
        }
        try await installOklahoma()
        defaults.set(false, forKey: MultiStateFlag.defaultsKey)
        XCTAssertEqual(readiness(latitude: 35.47, longitude: -97.52), .outsideArkansas, "flag off: the pack is ignored")
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        XCTAssertEqual(readiness(latitude: 35.47, longitude: -97.52), .ready, "Oklahoma City with the pack installed")
        XCTAssertEqual(readiness(latitude: 32.78, longitude: -96.80), .outsideArkansas, "Dallas has no pack")
        XCTAssertEqual(CoverageCopy.outsideHeadline(defaults), "Outside coverage")
    }
    #endif

    func testTheCountyAndSearchCallsSpanStores() async throws {
        try await installOklahoma()
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        let store = BundledCurveStore.compose(bundled: ArkansasStub(), defaults: defaults, packs: packs)
        XCTAssertTrue(store.counties().contains { $0.name == "Oklahoma" })
        XCTAssertTrue(store.searchRoads("Shartel", limit: 5).contains { $0.id == StatePackFixture.curveID })
    }
}
