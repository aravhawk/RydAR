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

    func testShippedLaunchIsArkansasOnlyAndTheCopySaysSo() throws {
        let defaults = try freshDefaults()
        XCTAssertFalse(MultiStateFlag.isEnabled(defaults))
        XCTAssertEqual(CoverageCopy.outsideHeadline(defaults), "Outside Arkansas")
        XCTAssertTrue(CoverageCopy.homeExplanation(defaults).contains("Arkansas"))
        XCTAssertTrue(CoverageCopy.homeExplanation(defaults).contains("No warnings will play"))
    }

    func testOfflineUSFlagIsOffAndWithoutTheBundledFileChangesNothing() throws {
        let defaults = try freshDefaults()
        XCTAssertFalse(OfflineUSFlag.defaultEnabled)
        XCTAssertFalse(OfflineUSFlag.isActive(defaults))
        defaults.set(true, forKey: OfflineUSFlag.defaultsKey)
        XCTAssertTrue(OfflineUSFlag.isEnabled(defaults))
        XCTAssertEqual(OfflineUSFlag.isActive(defaults), RydUStore.bundledCoverage != nil)
        if RydUStore.bundledCoverage == nil {
            XCTAssertEqual(CoverageCopy.outsideHeadline(defaults), "Outside Arkansas")
            XCTAssertFalse(try BundledCurveStore.open(defaults: defaults, packs: nil) is RydUStore, "no file in the bundle: the old store opens")
        }
        defaults.set(true, forKey: MultiStateFlag.defaultsKey)
        if RydUStore.bundledCoverage == nil {
            XCTAssertTrue(RoadDataVisibility.showsPackManagement(defaults, installedCount: 1), "no offline file: packs behave as before")
        } else {
            XCTAssertFalse(RoadDataVisibility.showsPackManagement(defaults, installedCount: 1), "the offline file holds every state: no pack controls")
        }
    }

    func testLocationPurposeStringMatchesTheLaunchState() throws {
        let purpose = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String)
        if MultiStateFlag.defaultEnabled {
            XCTAssertFalse(purpose.contains("check that you are in Arkansas"))
        } else {
            XCTAssertTrue(purpose.contains("Arkansas"))
        }
        XCTAssertTrue(purpose.contains("precise location"))
        XCTAssertTrue(purpose.contains("during a trip"))
    }

    func testRoadDataControlsAreHiddenWhenThereIsNothingToDownloadOrDelete() throws {
        let defaults = try freshDefaults()
        XCTAssertFalse(RoadDataVisibility.showsPackManagement(defaults, installedCount: 0))
        XCTAssertFalse(RoadDataVisibility.showsPackManagement(defaults, installedCount: 2), "flag off: packs are not used")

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
