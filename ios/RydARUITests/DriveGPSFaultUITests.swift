import XCTest

final class DriveGPSFaultUITests: RydARUITestCase {
    func testClearingSimulatorLocationBetweenTunnelSegmentsShowsLossAndRecovery() throws {
        let entry = "system/tunnel-entry"
        let exit = "system/tunnel-exit"
        let info = DriveReplayUITests.routeInfo(entry, speed: 10)
        XCTAssertEqual(HostAgent.call("/privacy", ["action": "grant", "bundle": Env.bundleID])["ok"] as? Bool, true)
        HostAgent.setLocation(info.start.0, info.start.1)
        launch()
        startTrip(as: "under18")
        require("pauseTrip")
        play(entry)
        for _ in 0..<12 where probeGPSStatus() != "GPS ready" { pause(0.5) }
        XCTAssertEqual(probeGPSStatus(), "GPS ready")
        let lastFix = fixCount()
        XCTAssertEqual(HostAgent.call("/location/clear")["ok"] as? Bool, true)

        let notice = el("driveNotice")
        let lost = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            notice.exists && notice.label == "GPS signal lost. Curve warnings paused."
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [lost], timeout: 18), .completed)
        play(exit)
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            notice.exists && notice.label == "GPS restored. Curve warnings are on."
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 14), .completed)
        XCTAssertGreaterThan(fixCount(), lastFix)
        require("pauseTrip")
        print("WS23-B2 simulator tunnel lastEntryFix=\(lastFix) recoveredFix=\(fixCount())")
    }

    /// Adult screen: once the lost notice shows, the old distance, advice and speed are not shown as current.
    func testLostSignalHidesTheOldReadoutOnTheDriverScreen() throws {
        let entry = "system/tunnel-entry"
        let info = DriveReplayUITests.routeInfo(entry, speed: 10)
        XCTAssertEqual(HostAgent.call("/privacy", ["action": "grant", "bundle": Env.bundleID])["ok"] as? Bool, true)
        HostAgent.setLocation(info.start.0, info.start.1)
        launch()
        startTrip(as: "adult")
        require("pauseTrip")
        play(entry)
        for _ in 0..<12 where probeGPSStatus() != "GPS ready" { pause(0.5) }
        XCTAssertEqual(probeGPSStatus(), "GPS ready")
        XCTAssertTrue(el("driveReadout").waitForExistence(timeout: 5))
        XCTAssertEqual(HostAgent.call("/location/clear")["ok"] as? Bool, true)
        let notice = el("driveNotice")
        let lost = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            notice.exists && notice.label == "GPS signal lost. Curve warnings paused."
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [lost], timeout: 18), .completed)
        XCTAssertTrue(el("driveReadoutUnavailable").exists)
        for id in ["driveReadout", "nextCurveDistance", "advisorySpeed", "measuredSpeed", "riderLocation"] {
            XCTAssertFalse(el(id).exists, "\(id) must not show an old value as current")
        }
    }

    private func probeGPSStatus() -> String? {
        (probe()["last"] as? [String: Any])?["gps"] as? String
    }

    private func play(_ route: String) {
        let result = HostAgent.call("/location/start", ["route": route, "speed": "10", "interval": "1"])
        XCTAssertEqual(result["ok"] as? Bool, true, "\(result)")
    }
}
