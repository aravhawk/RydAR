import XCTest

/// State packs from a local https server (tools/ci/serve_statepacks.py, a throwaway root certificate installed in
/// the simulator) and the whole-US RYDU file (the 40-curve DC and RI test file bundled as us.rydu by the job).
final class PacksAndOfflineUITests: RydARUITestCase {
    static let manifestArguments = ["-rydar.multiStateCoverage", "YES", "-rydar.statePackManifestURL", Env.packServer + "/manifest.json"]
    private let oklahomaCity = (latitude: 35.4967, longitude: -97.5255)
    private let washington = (latitude: 38.88926, longitude: -76.93846)

    func testStatePackDownloadFromLocalServerThenDelete() throws {
        HostAgent.privacy("grant")
        HostAgent.setLocation(oklahomaCity.latitude, oklahomaCity.longitude)
        launch(extra: Self.manifestArguments)

        let start = require("startTrip", timeout: 60)
        require("statePackPrompt", timeout: 90)
        XCTAssertFalse(start.isEnabled, "Start trip must stay off outside the installed regions")
        snap("statepack-offered")
        tap("downloadStatePack")

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: el("statePackPrompt"))
        waitForExpectations(timeout: 90)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: el("startTrip"))
        waitForExpectations(timeout: 60)
        snap("statepack-installed-home")

        tap("settings")
        require("deleteStatePack-OK", timeout: 30)
        snap("statepack-installed-settings")
        tap("deleteStatePack-OK")
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: el("deleteStatePack-OK"))
        waitForExpectations(timeout: 30)
        snap("statepack-deleted")
    }

    func testWholeUSFileMakesPacksUnnecessary() throws {
        HostAgent.privacy("grant")
        HostAgent.setLocation(washington.latitude, washington.longitude)
        launch(extra: ["-rydar.offlineUS", "YES"] + Self.manifestArguments)

        let start = require("startTrip", timeout: 60)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)
        waitForExpectations(timeout: 90)
        XCTAssertFalse(el("statePackPrompt").exists, "The whole-US file is bundled, so no state pack should be offered")
        snap("offline-us-home-dc")
        tap("settings")
        require("appearance")
        XCTAssertFalse(el("downloadStatePack-OK").exists, "No pack downloads are offered with the whole-US file")
        snap("offline-us-settings")
    }

    func testWithoutTheFlagWashingtonIsOutsideCoverage() throws {
        HostAgent.privacy("grant")
        HostAgent.setLocation(washington.latitude, washington.longitude)
        launch()
        let start = require("startTrip", timeout: 60)
        require("tripReadiness", timeout: 60)
        XCTAssertFalse(start.isEnabled, "Arkansas-only coverage must not start a trip in Washington, DC")
        snap("arkansas-only-outside")
    }
}
