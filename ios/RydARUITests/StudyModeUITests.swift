import XCTest

/// Study mode is compiled out unless the build has -DSTUDY_ENABLED. The CI runs this file twice: against a normal
/// build (RYDAR_STUDY unset, the section must be absent) and against a study build (RYDAR_STUDY=1).
final class StudyModeUITests: RydARUITestCase {
    private func openSettings() {
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.2719, -94.1162)
        launch()
        require("startTrip", timeout: 60)
        tap("settings")
        require("appearance")
    }

    func testStudySectionMatchesTheBuild() throws {
        openSettings()
        let toggle = el("studyMode")
        for _ in 0..<14 where !toggle.exists { app.swipeUp() }
        if Env.study {
            XCTAssertTrue(toggle.exists, "A study build should show the pilot study switch")
            snap("study-settings-on-build")
        } else {
            XCTAssertFalse(toggle.exists, "A normal build must not show the pilot study switch")
            XCTAssertFalse(app.staticTexts["Research"].exists, "A normal build must not show the Research section")
            snap("study-settings-off-build")
        }
    }

    func testStudyConsentFlowTurnsModeOnAndOff() throws {
        try XCTSkipUnless(Env.study, "STUDY_ENABLED is not set for this build")
        openSettings()
        let toggle = require("studyMode")
        scrollIntoView(toggle)
        toggle.tap()
        require("studyConsentConfirm")
        snap("study-consent")
        XCTAssertFalse(el("studyConsentAgree").isEnabled, "Agree must stay off until the confirmation switch is on")
        tap("studyConsentConfirm")
        tap("studyConsentAgree")
        require("studyAssignment")
        XCTAssertEqual(el("studyMode").value as? String, "1")
        snap("study-on")
        el("studyMode").tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("studyAssignment"))
        waitForExpectations(timeout: 10)
        XCTAssertEqual(el("studyMode").value as? String, "0")
        snap("study-off")
    }
}
