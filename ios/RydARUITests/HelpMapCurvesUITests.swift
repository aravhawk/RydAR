import XCTest

/// The Help map curves step: the one place a new install, or an upgraded v1 install, is asked to share
/// anonymous curve data. Nothing is shared until Share is tapped, and either button ends the step.
final class HelpMapCurvesUITests: RydARUITestCase {
    private func launchStep(seed: String = "helpMapCurves", language: String = "en") {
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.2719, -94.1162)
        launch(onboarded: false, language: language, extra: ["-rydar.uiTestSeed", seed])
        require("helpMapCurvesShare", timeout: 45)
    }

    private func sharingState() -> String? {
        tap("settings")
        let value = reveal("settingsUpload").value as? String
        app.navigationBars.buttons.firstMatch.tap()
        return value
    }

    func testShareTurnsSharingOnAndOpensHome() throws {
        launchStep()
        XCTAssertTrue(require("helpMapCurvesTitle").label.contains("Help map curves"))
        XCTAssertFalse(el("settings").exists, "Home showed before the question was answered")
        snap("help-map-curves-light")
        tap("helpMapCurvesShare")
        require("settings", timeout: 30)
        XCTAssertFalse(el("helpMapCurvesShare").exists)
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists,
                       "Share is about our anonymous data and must not chain a system permission prompt")
        XCTAssertEqual(sharingState(), "1", "Share must record the consent")
        app.terminate()
        launch(onboarded: false, reset: false)
        require("settings", timeout: 45)
        XCTAssertFalse(el("helpMapCurvesShare").exists, "The step came back after an answer")
        XCTAssertEqual(sharingState(), "1", "The answer did not persist")
    }

    func testNotNowLeavesSharingOffAndOpensHome() throws {
        launchStep()
        tap("helpMapCurvesNotNow")
        require("settings", timeout: 30)
        XCTAssertFalse(el("helpMapCurvesShare").exists)
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists,
                       "Not now continues into the app with nothing blocked and no system prompt")
        XCTAssertEqual(sharingState(), "0", "Not now must leave sharing off")
        app.terminate()
        launch(onboarded: false, reset: false)
        require("settings", timeout: 45)
        XCTAssertFalse(el("helpMapCurvesShare").exists, "The step came back after Not now")
        XCTAssertEqual(sharingState(), "0")
    }

    func testSettingsWithdrawalPersistsAfterSharing() {
        launchStep()
        tap("helpMapCurvesShare")
        XCTAssertEqual(sharingState(), "1")
        tap("settings")
        flip("settingsUpload")
        XCTAssertEqual(reveal("settingsUpload").value as? String, "0")
        app.terminate()
        launch(onboarded: false, reset: false)
        require("settings", timeout: 45)
        XCTAssertEqual(sharingState(), "0")
        XCTAssertFalse(el("helpMapCurvesShare").exists, "Withdrawing consent must not reopen the step")
    }

    func testBothButtonsAreRealLabelledControlsAtDefaultAndLargestText() throws {
        for size in ["large", "accessibility-extra-extra-extra-large"] {
            HostAgent.call("/ui", ["content_size": size])
            launchStep()
            let share = require("helpMapCurvesShare")
            let notNow = require("helpMapCurvesNotNow")
            XCTAssertEqual(share.label, "Share anonymous curve data", size)
            XCTAssertEqual(notNow.label, "Not now, keep sharing off", size)
            XCTAssertTrue(app.buttons["helpMapCurvesShare"].exists && app.buttons["helpMapCurvesNotNow"].exists,
                          "Both answers must be buttons at \(size)")
            XCTAssertTrue(share.isHittable && notNow.isHittable, "A button is not reachable at \(size)")
            XCTAssertGreaterThanOrEqual(share.frame.height, 44, "Share is under 44 pt at \(size)")
            XCTAssertGreaterThanOrEqual(notNow.frame.height, 44, "Not now is under 44 pt at \(size)")
            XCTAssertGreaterThanOrEqual(notNow.frame.width, 44, "Not now is narrower than 44 pt at \(size)")
            XCTAssertFalse(share.isSelected || notNow.isSelected, "Neither answer may be pre-selected")
            XCTAssertTrue(app.staticTexts["Help map curves"].exists)
            snap(size == "large" ? "help-map-curves-default-text" : "help-map-curves-largest-text")
            app.terminate()
        }
    }

    func testSpanishStepHasBothButtons() throws {
        launchStep(language: "es")
        XCTAssertTrue(el("helpMapCurvesTitle").label.contains("Ayuda a mapear curvas"))
        XCTAssertTrue(app.buttons["Ahora no, mantener desactivado"].exists)
        XCTAssertEqual(el("helpMapCurvesNotNow").label, "Ahora no, mantener desactivado")
        snap("help-map-curves-es")
        tap("helpMapCurvesNotNow")
        require("settings", timeout: 30)
    }

    func testUpgradedInstallGetsTheSameStepNotAnAlert() throws {
        launchStep(seed: "reconsent")
        XCTAssertEqual(el("helpMapCurvesTitle").label, "Help map curves")
        XCTAssertEqual(el("helpMapCurvesShare").label, "Share anonymous curve data")
        XCTAssertEqual(el("helpMapCurvesNotNow").label, "Not now, keep sharing off")
        XCTAssertFalse(app.alerts.firstMatch.exists, "The old alert is gone")
        XCTAssertFalse(el("settings").exists)
        tap("helpMapCurvesShare")
        require("settings", timeout: 30)
        XCTAssertEqual(sharingState(), "1")
        app.terminate()
        launch(onboarded: false, reset: false)
        require("settings", timeout: 45)
        XCTAssertFalse(el("helpMapCurvesShare").exists, "Asked twice")
    }

    func testUpgradedInstallCanDeclineAndSharingStaysOff() throws {
        launchStep(seed: "reconsent")
        tap("helpMapCurvesNotNow")
        require("settings", timeout: 30)
        XCTAssertEqual(sharingState(), "0")
    }

    func testTeenLockNeverShowsTheStep() throws {
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.2719, -94.1162)
        launch(onboarded: false, extra: ["-rydar.uiTestSeed", "helpMapCurvesTeenLock"])
        require("settings", timeout: 45)
        XCTAssertFalse(el("helpMapCurvesShare").exists, "The teen lock path must never offer sharing")
        XCTAssertFalse(el("helpMapCurvesNotNow").exists)
        XCTAssertEqual(sharingState(), "0")
        waitForStartTrip().tap()
        require("driver-under18")
        XCTAssertFalse(el("driver-adult").exists)
    }
}
