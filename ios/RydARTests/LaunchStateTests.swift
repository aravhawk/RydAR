import XCTest
@testable import RydAR

/// The launch state is stated in several places. These tests pin the ones the app can see.
/// `tools/check-launch-state.mjs` (run by the web tests in CI) checks the README and the site copy.
final class LaunchStateTests: XCTestCase {
    private func freshDefaults() throws -> UserDefaults {
        let name = "rydar.launch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testNationwideIsOnOnlyWhenAPackHostIsConfigured() {
        XCTAssertEqual(MultiStateFlag.defaultEnabled, StatePackManager.defaultManifestURL != nil,
                       "a flag with no host offers downloads that cannot work; a host with the flag off is never used")
    }

    func testShippingBundleCoversArkansasAndTheNationWithoutPacks() throws {
        let defaults = try freshDefaults()
        XCTAssertTrue(OfflineUSFlag.defaultEnabled)
        XCTAssertTrue(OfflineUSFlag.isActive(defaults), "Shipping builds must bundle the licensed US resource")
        XCTAssertFalse(MultiStateFlag.isEnabled(defaults))
        XCTAssertNil(StatePackManager.configuredManifestURL(defaults))
        let national = try RydUStore.openBundled()
        XCTAssertEqual(national.curveCount, 10_339_070)
        let region = try XCTUnwrap(AppCoverage.current(defaults: defaults, packs: nil))
        XCTAssertTrue(region.covers(latitude: 34.7465, longitude: -92.2896))
        XCTAssertTrue(region.covers(latitude: 38.88926, longitude: -76.93846))
        XCTAssertTrue(region.covers(latitude: 61.2181, longitude: -149.9003))
        XCTAssertTrue(region.covers(latitude: 21.3069, longitude: -157.8583))
        XCTAssertFalse(region.covers(latitude: 48.8566, longitude: 2.3522))
        let combined = try XCTUnwrap(BundledCurveStore.open(defaults: defaults, packs: nil) as? OfflineNationalCurveStore)
        let legacy = try SQLiteCurveStore.openBundled()
        let arkansasIDs = legacy.curves(nearLatitude: 36.272, longitude: -94.116, radiusMeters: 450).map(\.id)
        XCTAssertFalse(arkansasIDs.isEmpty)
        XCTAssertEqual(combined.curves(nearLatitude: 36.272, longitude: -94.116, radiusMeters: 450).map(\.id), arkansasIDs)
        XCTAssertEqual(CoverageCopy.outsideHeadline(defaults), "Outside coverage")
        XCTAssertFalse(RoadDataVisibility.showsPackManagement(defaults, installedCount: 1))
    }

    func testNationwideStoreKeepsLegacyHairpinCandidatesAtTheArkansasOutline() throws {
        let defaults = try freshDefaults()
        let combined = try XCTUnwrap(BundledCurveStore.open(defaults: defaults, packs: nil) as? OfflineNationalCurveStore)
        let legacy = try SQLiteCurveStore.openBundled()
        let cases = [
            ("115-133006-202868", 35.72497289248516, -92.95123931861353),
            ("007-7334-7950", 36.20281525208909, -94.56878160720507),
            ("007-7334-7949", 36.20276151208104, -94.56877267309793),
        ]
        for (id, latitude, longitude) in cases {
            let source = legacy.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: 550)
            XCTAssertTrue(source.contains { $0.id == id && SharpTurnCaution.qualifies($0) }, id)
            let candidates = combined.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: 550)
            XCTAssertEqual(candidates.filter { $0.id == id }.count, 1, id)
        }
    }

    func testBellaVistaBorderApproachAddsTheMissouriCurveCue() throws {
        let defaults = try freshDefaults()
        let store = try BundledCurveStore.open(defaults: defaults, packs: nil)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = try PassLog(databaseURL: directory.appendingPathComponent("bella-vista.sqlite"))
        let engine = TripEngine(store: store, passLog: log, speech: PlatformSpy())
        engine.personalizationOverride = false

        let approach: [(latitude: Double, longitude: Double, speed: Double, course: Double)] = [
            (36.49799275, -94.27578531, 16.1759, 347.620),
            (36.49814055, -94.27582566, 17.4759, 347.620),
            (36.49829977, -94.27586914, 18.7759, 347.620),
            (36.49847040, -94.27591573, 20.0759, 347.620),
            (36.49865282, -94.27596333, 21.3759, 348.412),
            (36.49884687, -94.27601283, 22.6759, 348.412),
            (36.49905237, -94.27606525, 23.9759, 348.412),
            (36.49926932, -94.27612059, 25.2759, 348.480),
            (36.49949779, -94.27617844, 26.5759, 348.495),
            (36.49973769, -94.27623939, 27.8759, 348.436),
            (36.49998750, -94.27630298, 28.1370, 348.436),
            (36.50022751, -94.27636090, 26.2370, 349.355),
        ]
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
        defer { engine.endTrip() }
        var speechFixes: [Int] = []
        for (index, point) in approach.enumerated() {
            let moment = start.addingTimeInterval(Double(index + 200))
            let update = engine.handle(fix: LocationFix(
                latitude: point.latitude, longitude: point.longitude, speedMps: point.speed, speedAccuracyMps: 0.6,
                courseDegrees: point.course, horizontalAccuracyMeters: 5, timestamp: moment
            ), braking: false, now: moment)
            if update.prompt == .speak && update.warnedCurves.contains(where: { $0.curveID == "29119-15-368271" }) {
                speechFixes.append(index + 200)
            }
        }
        let spokenAt = try XCTUnwrap(speechFixes.first)
        XCTAssertLessThanOrEqual(spokenAt, 210)
        XCTAssertEqual(speechFixes.count, 1)
    }

    func testLocationPurposeStringMatchesTheLaunchState() throws {
        let purpose = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String)
        XCTAssertTrue(purpose.contains("United States"))
        XCTAssertTrue(purpose.contains("precise location"))
        XCTAssertTrue(purpose.contains("during a trip"))
    }

    func testRoadDataControlsAreHiddenWhenThereIsNothingToDownloadOrDelete() throws {
        let defaults = try freshDefaults()
        XCTAssertFalse(RoadDataVisibility.showsPackManagement(defaults, installedCount: 0))
        XCTAssertFalse(RoadDataVisibility.showsPackManagement(defaults, installedCount: 2), "flag off: packs are not used")

        defaults.set(false, forKey: OfflineUSFlag.defaultsKey)
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        XCTAssertEqual(StatePackManager.configuredManifestURL(defaults) != nil, StatePackManager.defaultManifestURL != nil)
        if StatePackManager.defaultManifestURL == nil {
            XCTAssertFalse(RoadDataVisibility.showsPackManagement(defaults, installedCount: 0), "no host and nothing installed: no dead Download button")
        }
        XCTAssertTrue(RoadDataVisibility.showsPackManagement(defaults, installedCount: 1), "an installed pack can always be deleted")

        defaults.set("https://example.com/manifest.json", forKey: StatePackManager.manifestURLKey)
        XCTAssertTrue(RoadDataVisibility.showsPackManagement(defaults, installedCount: 0))
    }
}
