import XCTest

final class DrivePermissionUITests: RydARUITestCase {
    private let oldWire = DriveReplayUITests.routeInfo("old-wire-approach", speed: 10)

    func testLocationDeniedAtFirstHomeLaunchShowsSettingsAction() {
        setPrivacy("revoke")
        defer { setPrivacy("grant") }
        launch()
        assertLocationOff()
    }

    func testRevokingLocationDuringTripLeavesNoStartableTripWithoutPermission() {
        setPrivacy("grant")
        defer { setPrivacy("grant") }
        HostAgent.setLocation(oldWire.start.0, oldWire.start.1)
        launch()
        startTrip(as: "adult")
        require("pauseTrip")
        for _ in 0..<10 where fixCount() == 0 { pause(1) }
        XCTAssertGreaterThan(fixCount(), 0)
        setPrivacy("revoke")
        pause(2)
        let terminated = app.state == .notRunning
        if terminated {
            launch(reset: false)
        } else {
            XCTAssertEqual(app.state, .runningForeground)
            tap("pauseTrip")
            tap("endTrip")
            tap("debriefDone")
        }
        assertLocationOff()
        print("WS23-B2 mid-trip location revocation terminatedBySimulator=\(terminated)")
    }

    func testDenyingTheCameraPromptKeepsTheTripOnRoadRecords() throws {
        setPrivacy("grant")
        HostAgent.setLocation(oldWire.start.0, oldWire.start.1)
        launch(extra: ["-rydar.dashEnabled", "YES"])
        XCTAssertEqual(require("cameraStatus").label, "Camera check is on.")
        startTrip(as: "adult")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.alerts.firstMatch.buttons.matching(identifier: "Don’t Allow").firstMatch
        let asciiDeny = springboard.alerts.firstMatch.buttons.matching(identifier: "Don't Allow").firstMatch
        if deny.waitForExistence(timeout: 12) {
            deny.tap()
        } else if asciiDeny.exists {
            asciiDeny.tap()
        } else {
            throw XCTSkip("No first-use camera prompt; this test requires a fresh/erased simulator with the camera model bundled.")
        }
        require("pauseTrip")
        XCTAssertTrue(app.staticTexts["Using road records"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(el("liveRoadSurface").exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func assertLocationOff() {
        XCTAssertEqual(require("tripReadiness").label, "Location is off for RydAR, and trips need it to find the curves ahead. You can turn it on in Settings whenever you like.")
        XCTAssertEqual(require("openLocationSettings").label, "Open Settings")
        let start = el("startTrip")
        XCTAssertFalse(start.exists && start.isEnabled)
    }

    private func setPrivacy(_ action: String, file: StaticString = #filePath, line: UInt = #line) {
        let result = HostAgent.call("/privacy", ["action": action, "service": "location", "bundle": Env.bundleID])
        XCTAssertEqual(result["ok"] as? Bool, true, "\(result)", file: file, line: line)
    }
}
