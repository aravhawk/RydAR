import XCTest

final class OldestIOSSmokeUITests: RydARUITestCase {
    func testFreshLaunchCanStartADriveAndRequestAWarning() {
        HostAgent.privacy("reset", service: "all")
        HostAgent.setLocation(36.271890976, -94.116214967)
        launch(onboarded: false)
        let finish = app.buttons["finishOnboarding"]
        XCTAssertTrue(finish.waitForExistence(timeout: 12), "Onboarding was not shown")
        let grant = HostAgent.call("/privacy", ["action": "grant", "service": "location", "bundle": Env.bundleID])
        XCTAssertEqual(grant["ok"] as? Bool, true, "\(grant)")
        let tire = app.buttons["tread-Not sure"]
        for _ in 0..<6 {
            if tire.exists, tire.isHittable, tire.frame.midY < finish.frame.minY { break }
            app.swipeUp()
        }
        XCTAssertTrue(tire.exists && tire.isHittable && tire.frame.midY < finish.frame.minY)
        tire.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(finish.isEnabled)
        finish.tap()
        answerHelpMapCurves()
        let start = app.buttons["startTrip"]
        for _ in 0..<10 {
            if start.exists && start.isEnabled { break }
            let allow = app.buttons["tripLocationContinue"]
            if allow.exists && allow.isHittable {
                allow.tap()
                _ = allowLocationPrompt(timeout: 8)
            }
            pause(0.8)
        }
        XCTAssertTrue(start.exists && start.isEnabled, "Home did not become ready")
        start.tap()
        let driver = app.buttons["driver-adult"]
        XCTAssertTrue(driver.waitForExistence(timeout: 8))
        driver.tap()
        app.buttons["confirmDriver"].tap()
        XCTAssertTrue(app.buttons["pauseTrip"].waitForExistence(timeout: 12))

        HostAgent.call("/events/open", ["name": "oldest-ios-smoke"])
        let playback = HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10", "interval": "1"])
        XCTAssertEqual(playback["ok"] as? Bool, true, "\(playback)")
        let deadline = Date().addingTimeInterval(80)
        defer { HostAgent.clearLocation() }
        while Date() < deadline {
            if let warning = HostAgent.call("/events/first-curve")["warning"] as? [String: Any] {
                XCTAssertEqual(warning["line"] as? String, "Slow to 11 mph for the curve ahead.")
                XCTAssertEqual(warning["curve"] as? String, "007-2-3")
                snap("oldest-ios-warning")
                return
            }
            pause(1)
        }
        XCTFail("No Old Wire speech request after starting the trip")
    }
}
