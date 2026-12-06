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
