import XCTest

/// A fresh install: no defaults, no location grant. Walks onboarding the way a rider would, including the real
/// system location prompt, then lands on Home.
final class FirstLaunchUITests: RydARUITestCase {
    func testFirstLaunchOnboardingThroughHome() throws {
        HostAgent.privacy("reset", service: "all")
        HostAgent.setLocation(36.2719, -94.1162)
        launch(onboarded: false)

        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 45), "The app never drew onboarding")
        snap("first-launch-onboarding-top")

        allowLocationInOnboarding()
        XCTAssertTrue(app.staticTexts["Location is on"].waitForExistence(timeout: 20), "Onboarding did not notice the location grant")

        let metricSegment = el("onboardingUnits").buttons["km/h"]
        XCTAssertTrue(revealAboveOnboardingBar(metricSegment), "The km/h segment did not clear the floating Continue bar")
        let beforeTap = HostAgent.call("/preferences/units")
        metricSegment.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let afterTap = HostAgent.call("/preferences/units")

        let tread = el("tread-Not sure")
        XCTAssertTrue(revealAboveOnboardingBar(tread), "The tire choice did not clear the floating Continue bar")
        tread.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        snap("first-launch-onboarding-bottom")
        let finish = reveal("finishOnboarding")
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: finish)
        waitForExpectations(timeout: 10)
        finish.tap()

        require("helpMapCurvesShare", timeout: 30)
        XCTAssertFalse(el("settings").exists, "Home showed before the sharing question was answered")
        snap("first-launch-help-map-curves")
        tap("helpMapCurvesNotNow")

        require("settings", timeout: 30)
        require("startTrip", timeout: 60)
        snap("first-launch-home")
        XCTAssertFalse(el("locationContinue").exists, "Onboarding is still on screen")
        app.terminate()
        launch(onboarded: false, reset: false)
        let afterRelaunch = HostAgent.call("/preferences/units")
        tap("settings")
        let persistedUnits = reveal("metricUnits")
        let settingsValue = persistedUnits.value as? String ?? "unavailable"
        let evidence: [String: Any] = ["before_tap": beforeTap, "after_tap": afterTap,
                                       "after_relaunch": afterRelaunch, "settings_switch": settingsValue]
        Repo.writeJSON(evidence, to: "build/ws18/observed/onboarding-units.json")
        XCTAssertEqual(afterRelaunch["units"] as? String, "metric", "Expected metric in the persisted app preference: \(evidence)")
        XCTAssertEqual(settingsValue, "1", "Settings did not reflect the persisted preference: \(evidence)")
        XCTAssertEqual(reveal("settingsUpload").value as? String, "0", "A new install must not opt into sharing")
    }

    func testOnboardingShowsSettingsLinkWhenLocationDenied() throws {
        HostAgent.privacy("reset", service: "all")
        HostAgent.privacy("revoke")
        launch(onboarded: false)
        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 45), "The app never drew onboarding")
        scrollIntoView(el("locationDeniedNote"))
        XCTAssertTrue(el("locationDeniedNote").waitForExistence(timeout: 10), "A denied location grant should show the calm note")
        XCTAssertEqual(el("locationDeniedNote").label, "Location is off for RydAR. You can turn it on in Settings whenever you like.")
        XCTAssertEqual(el("openLocationSettings").label, "Open Settings", "A denied location grant should offer the Settings link")
        snap("first-launch-location-denied")
        XCTAssertFalse(el("locationContinue").exists)
    }

    /// App Review 5.1.1(iv): our button in front of the location request says Continue, the system alert follows
    /// directly, and a refusal leaves a calm Settings note while onboarding still continues.
    func testLocationStepSaysContinueThenTheSystemPromptAndARefusalShowsASettingsNote() throws {
        HostAgent.privacy("reset", service: "all")
        launch(onboarded: false)
        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 45), "The app never drew onboarding")

        let next = el("locationContinue")
        XCTAssertTrue(revealAboveOnboardingBar(next), "The location step did not clear the floating Continue bar")
        XCTAssertEqual(next.label, "Continue")
        let gating = NSPredicate(format: "label CONTAINS[c] 'Allow' OR label CONTAINS[c] 'Enable' OR label CONTAINS[c] 'Turn on' OR label CONTAINS[c] 'Grant'")
        XCTAssertEqual(app.buttons.matching(gating).count, 0, "An onboarding button still reads like a permission gate")
        snap("first-launch-location-continue")
        next.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        XCTAssertTrue(denyLocationPrompt(timeout: 20), "The system location alert did not follow Continue")
        scrollIntoView(el("locationDeniedNote"))
        XCTAssertTrue(el("locationDeniedNote").waitForExistence(timeout: 15), "A refused location did not show the calm note")
        XCTAssertEqual(el("openLocationSettings").label, "Open Settings")
        XCTAssertFalse(el("locationContinue").exists, "Onboarding asked again after a refusal")
        snap("first-launch-location-denied-note")

        let tread = el("tread-Not sure")
        XCTAssertTrue(revealAboveOnboardingBar(tread), "The tire choice did not clear the floating Continue bar")
        tread.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let finish = reveal("finishOnboarding")
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: finish)
        waitForExpectations(timeout: 10)
        finish.tap()
        require("helpMapCurvesShare", timeout: 30)
        XCTAssertEqual(app.alerts.count, 0)
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists,
                       "No system prompt follows the data-sharing step")
        tap("helpMapCurvesNotNow")
        require("settings", timeout: 30)
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists,
                       "Not now must lead straight into the app with no system prompt")
        require("openLocationSettings", timeout: 30)
        XCTAssertEqual(el("openLocationSettings").label, "Open Settings")
        snap("first-launch-home-location-denied")
    }

    func testLocationStepSaysContinuarInSpanishAndLeavesTheSystemPromptToIOS() throws {
        HostAgent.privacy("reset", service: "all")
        launch(onboarded: false, language: "es")
        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 45), "The app never drew onboarding")
        let next = el("locationContinue")
        XCTAssertTrue(revealAboveOnboardingBar(next), "The location step did not clear the floating Continuar bar")
        XCTAssertEqual(next.label, "Continuar")
        let gating = NSPredicate(format: "label CONTAINS[c] 'Permitir' OR label CONTAINS[c] 'Habilitar' OR label CONTAINS[c] 'Activar' OR label CONTAINS[c] 'Conceder'")
        XCTAssertEqual(app.buttons.matching(gating).count, 0, "A Spanish onboarding button still reads like a permission gate")
        snap("first-launch-location-continuar")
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
