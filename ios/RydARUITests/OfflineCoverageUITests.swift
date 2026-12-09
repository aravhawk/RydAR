import XCTest

final class OfflineCoverageUITests: RydARUITestCase {
    func testUnreachableStatePackServiceBlocksUncoveredStartButBundledRoadStillWarns() {
        HostAgent.privacy("grant")
        HostAgent.setLocation(35.4967, -97.5255)
        HostAgent.call("/events/open", ["name": "offline-coverage"])
        let unavailablePack = ["-rydar.multiStateCoverage", "YES", "-rydar.offlineUS", "NO",
                               "-rydar.statePackManifestURL", "https://127.0.0.1:1/manifest.json"]
        launch(extra: unavailablePack)
        let allow = app.buttons["tripLocationContinue"]
        if allow.waitForExistence(timeout: 6) {
            allow.tap()
            _ = allowLocationPrompt()
        }
        let start = require("startTrip", timeout: 60)
        require("tripReadiness")
        let unavailable = waitForEvent(type: "diagnostic", prefix: "state pack manifest fetch failed:", timeout: 60)
        XCTAssertNotNil(unavailable, "The test never observed the real manifest fetch failure")
        XCTAssertFalse(start.isEnabled, "App offered an uncovered trip while the pack service was unreachable")
        XCTAssertFalse(el("downloadStatePack").exists)
        snap("offline-uncovered-start-blocked")

        let route = "old-wire-approach"
        let fixture = DriveReplayUITests.routeInfo(route, speed: 10)
        app.terminate()
        HostAgent.setLocation(fixture.start.0, fixture.start.1)
        launch(onboarded: false, reset: false, extra: unavailablePack)
        startTrip(as: "adult")
        require("pauseTrip", timeout: 45)
        pause(2)
        let playback = HostAgent.call("/location/start", ["route": route, "speed": "10", "interval": "1"])
        XCTAssertEqual(playback["ok"] as? Bool, true, "\(playback)")
        defer { HostAgent.clearLocation() }
        let warning = waitForEvent(type: "curve", prefix: "Slow to ", timeout: fixture.seconds + 25)
        XCTAssertEqual(warning?["line"] as? String, "Slow to 11 mph for the curve ahead.")
        XCTAssertEqual(warning?["curve"] as? String, "007-2-3")
        snap("offline-bundled-road-warning")
    }

    private func waitForEvent(type: String, prefix: String, timeout: TimeInterval) -> [String: Any]? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let events = probe()["events"] as? [[String: Any]] ?? []
            if let event = events.first(where: { $0["type"] as? String == type && ($0["line"] as? String)?.hasPrefix(prefix) == true }) {
                return event
            }
            pause(0.7)
        }
        return nil
    }
}
