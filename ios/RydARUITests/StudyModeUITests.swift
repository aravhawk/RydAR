import XCTest

/// Study mode is compiled out unless the build has -DSTUDY_ENABLED. The CI runs this file twice: against a normal
/// build (RYDAR_STUDY unset, the section must be absent) and against a study build (RYDAR_STUDY=1).
final class StudyModeUITests: RydARUITestCase {
    private func openSettings() {
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.2719, -94.1162)
        launch()
        waitForStartTrip()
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
        reveal("studyMode")
        XCTAssertTrue(el("studyMode").isEnabled, "The app disabled Pilot study mode; check the simulator study store")
        pause(1)
        flip("studyMode")
        var attempts = ["edge"]
        if !el("studyConsentConfirm").waitForExistence(timeout: 4) {
            attempts.append("centre")
            el("studyMode").tap()
        }
        if !el("studyConsentConfirm").waitForExistence(timeout: 4) {
            attempts.append("switch")
            app.switches["studyMode"].firstMatch.tap()
        }
        snap("study-after-toggle")
        XCTAssertTrue(el("studyConsentConfirm").waitForExistence(timeout: 10),
                      "The consent sheet never opened after \(attempts). studyMode value: \(el("studyMode").value ?? "nil"), type \(el("studyMode").elementType.rawValue), frame \(el("studyMode").frame)")
        snap("study-consent")
        XCTAssertFalse(el("studyConsentAgree").isEnabled, "Agree must stay off until the confirmation switch is on")
        flip("studyConsentConfirm")
        tap("studyConsentAgree")
        reveal("studyAssignment")
        XCTAssertEqual(el("studyMode").value as? String, "1")
        snap("study-on")
        flip("studyMode")
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("studyAssignment"))
        waitForExpectations(timeout: 10)
        XCTAssertEqual(el("studyMode").value as? String, "0")
        snap("study-off")
    }
}
