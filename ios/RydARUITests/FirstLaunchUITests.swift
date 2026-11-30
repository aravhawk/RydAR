import XCTest

/// A fresh install: no defaults, no location grant. Walks onboarding the way a rider would, including the real
/// system location prompt, then lands on Home.
final class FirstLaunchUITests: RydARUITestCase {
    func testFirstLaunchOnboardingThroughHome() throws {
        HostAgent.privacy("reset", service: "all")
        HostAgent.setLocation(36.2719, -94.1162)
        launch(onboarded: false)

        require("allowLocation", timeout: 45)
        snap("first-launch-onboarding-top")

        allowLocationInOnboarding()
        XCTAssertTrue(app.staticTexts["Location is on"].waitForExistence(timeout: 20), "Onboarding did not notice the location grant")

        let metricSegment = reveal("onboardingUnits").buttons["km/h"]
        scrollIntoView(metricSegment)
        XCTAssertTrue(metricSegment.isHittable, "The km/h segment is not visible")
        metricSegment.tap()

        tap("tread-Not sure")
        snap("first-launch-onboarding-bottom")
        let finish = reveal("finishOnboarding")
        XCTAssertTrue(finish.isEnabled, "Continue stays disabled after a tire answer")
        finish.tap()

        require("settings", timeout: 30)
        require("startTrip", timeout: 60)
        snap("first-launch-home")
        XCTAssertFalse(el("allowLocation").exists, "Onboarding is still on screen")
        tap("settings")
        let persistedUnits = reveal("metricUnits")
        XCTAssertEqual(persistedUnits.value as? String, "1", "Selecting km/h during onboarding did not persist in Settings")
    }

    func testOnboardingShowsSettingsLinkWhenLocationDenied() throws {
        HostAgent.privacy("reset", service: "all")
        HostAgent.privacy("revoke")
        launch(onboarded: false)
        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 45), "The app never drew onboarding")
        scrollIntoView(app.buttons["Turn on location in Settings"])
        XCTAssertTrue(app.buttons["Turn on location in Settings"].waitForExistence(timeout: 10), "A denied location grant should offer the Settings link")
        snap("first-launch-location-denied")
        XCTAssertFalse(el("allowLocation").exists)
    }

    func testRelaunchKeepsOnboardingDone() throws {
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.2719, -94.1162)
        launch(onboarded: true)
        require("settings", timeout: 45)
        app.terminate()
        launch(onboarded: true, reset: false)
        require("settings", timeout: 45)
        XCTAssertFalse(el("finishOnboarding").exists, "Onboarding came back after a relaunch")
    }
}
