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

    private func tapStudySwitch(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = reveal(identifier, file: file, line: line)
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        for _ in 0..<12 {
            let screen = app.frame
            let frame = control.exists ? control.frame : .zero
            if !frame.isEmpty, frame.minY >= screen.minY + 120,
               frame.maxY <= screen.maxY - 140, control.isHittable {
                XCTAssertTrue(control.isEnabled, "\(identifier) is disabled", file: file, line: line)
                control.coordinate(withNormalizedOffset: CGVector(dx: 0.89, dy: 0.5)).tap()
                return
            }
            if frame.isEmpty || frame.midY >= screen.midY {
                bottom.press(forDuration: 0.05, thenDragTo: top)
            } else {
                top.press(forDuration: 0.05, thenDragTo: bottom)
            }
        }
        XCTFail("Could not move \(identifier) away from the viewport edges", file: file, line: line)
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
        tapStudySwitch("studyMode")
        snap("study-after-toggle")
        require("studyConsentAgree", timeout: 15)
        snap("study-consent")
        XCTAssertFalse(el("studyConsentAgree").isEnabled, "Agree must stay off until the confirmation switch is on")
        tapStudySwitch("studyConsentConfirm")
        tap("studyConsentAgree")
        reveal("studyAssignment")
        XCTAssertEqual(el("studyMode").value as? String, "1")
        snap("study-on")
        tapStudySwitch("studyMode")
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: el("studyAssignment"))
        waitForExpectations(timeout: 10)
        XCTAssertEqual(el("studyMode").value as? String, "0")
        snap("study-off")
    }
}
