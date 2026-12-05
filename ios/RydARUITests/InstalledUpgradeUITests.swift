import XCTest

final class InstalledUpgradeUITests: RydARUITestCase {
    func testOpensV1DataWithoutReonboardingAndStartsATrip() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RYDAR_INSTALLED_UPGRADE"] == "1",
                          "Run tools/ci/run_installed_upgrade.sh on a fresh simulator")
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.271890976, -94.116214967)
        launch(onboarded: false, reset: false)
        require("settings", timeout: 45)
        XCTAssertFalse(el("finishOnboarding").exists, "The upgrade showed onboarding again")
        tap("settings")
        XCTAssertEqual(reveal("metricUnits").value as? String, "1")
        XCTAssertEqual(reveal("settingsUpload").value as? String, "0")
        app.navigationBars.buttons.firstMatch.tap()
        startTrip(as: "adult")
        require("pauseTrip", timeout: 45)

        HostAgent.call("/events/open", ["name": "upgrade-old-wire"])
        let playback = HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10", "interval": "1"])
        XCTAssertEqual(playback["ok"] as? Bool, true, "\(playback)")
        defer { HostAgent.clearLocation() }
        let deadline = Date().addingTimeInterval(110)
        while Date() < deadline {
            let events = probe()["events"] as? [[String: Any]] ?? []
            if let event = events.first(where: { $0["type"] as? String == "curve" }) {
                XCTAssertEqual(event["line"] as? String, "Slow to 17 km/h for the curve ahead.")
                XCTAssertEqual(el("pauseTrip").label, "Pause")
                snap("upgraded-metric-drive")
                app.terminate()
                return
            }
            pause(1)
        }
        XCTFail("The upgraded trip did not emit a metric warning: \(probe())")
    }
}
