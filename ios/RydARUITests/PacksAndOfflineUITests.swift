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
        XCTAssertFalse(start.isEnabled, "Start trip must stay off outside the installed regions")
        if !el("statePackPrompt").waitForExistence(timeout: 45) {
            snap("statepack-home-missing")
            tap("settings")
            var offeredInSettings = false
            let download = el("downloadStatePack-OK")
            for _ in 0..<12 {
                if download.waitForExistence(timeout: 1) {
                    offeredInSettings = true
                    break
                }
                app.swipeUp()
            }
            snap("statepack-settings-diagnostic")
            XCTFail("Home did not offer Oklahoma. Settings offered it: \(offeredInSettings). Recent app events: \(probe()["events"] ?? "none")")
            return
        }
        snap("statepack-offered")
        tap("downloadStatePack")

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: el("statePackPrompt"))
        waitForExpectations(timeout: 90)
        waitForStartTrip(timeout: 60)
        snap("statepack-installed-home")

        tap("settings")
        let delete = reveal("deleteStatePack-OK")
        scrollIntoView(delete)
        snap("statepack-installed-settings")
        tap("deleteStatePack-OK")
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: el("deleteStatePack-OK"))
        waitForExpectations(timeout: 30)
        reveal("downloadStatePack-OK")
        snap("statepack-deleted")
    }

    func testWholeUSFileMakesPacksUnnecessary() throws {
        HostAgent.privacy("grant")
        HostAgent.setLocation(washington.latitude, washington.longitude)
        launch(extra: ["-rydar.offlineUS", "YES"] + Self.manifestArguments)

        waitForStartTrip()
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
