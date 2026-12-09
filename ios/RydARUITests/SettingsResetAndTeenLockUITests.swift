import XCTest

final class SettingsResetAndTeenLockUITests: RydARUITestCase {
    func testSettingsResetPreservesTripsAndPasscodeProtectsDataReset() {
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.2719, -94.1162)
        launch()
        let initial = tripCount()
        startTrip(as: "adult")
        endTrip()
        XCTAssertEqual(tripCount(), initial + 1)

        tap("settings")
        let metric = reveal("metricUnits")
        if metric.value as? String != "1" { flip("metricUnits") }
        XCTAssertEqual(metric.value as? String, "1")
        XCTAssertEqual(reveal("settingsUpload").value as? String, "0")
        tap("resetSettings")
        let reset = app.alerts["Reset all settings?"]
        XCTAssertTrue(reset.waitForExistence(timeout: 10))
        reset.buttons["Reset all settings"].tap()
        XCTAssertEqual(reveal("settingsUpload").value as? String, "0")
        XCTAssertEqual(reveal("metricUnits").value as? String, "0")
        XCTAssertEqual(tripCount(), initial + 1, "Settings reset deleted trip history")

        tap("openTeenMode")
        tap("teenLockSetUp")
        fill("passcodeNew", "2468")
        fill("passcodeAgain", "2468")
        tap("passcodeDone")
        reveal("teenLockState")
        app.terminate()
        launch(onboarded: false, reset: false)

        waitForStartTrip().tap()
        require("driver-under18")
        XCTAssertFalse(el("driver-adult").exists)
        XCTAssertFalse(el("driver-passenger").exists)
        tap("unlockDriver")
        submit("2468")
        tap("driver-adult")
        tap("confirmDriver")
        endTrip()

        waitForStartTrip().tap()
        require("unlockDriver")
        XCTAssertFalse(el("driver-adult").exists, "The parent passcode unlocked more than one trip")
        tap("driver-under18")
        tap("confirmDriver")
        endTrip()
        XCTAssertEqual(tripCount(), initial + 3)

        tap("settings")
        tap("deleteAllData")
        submit("1248")
        XCTAssertTrue(require("passcodeError").label.contains("Wrong passcode"))
        XCTAssertEqual(tripCount(), initial + 3, "A rejected passcode let data reset proceed")
        let field = require("passcodeCurrent")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "2468")
        tap("passcodeDone")
        let delete = app.alerts["Reset all data?"]
        XCTAssertTrue(delete.waitForExistence(timeout: 15))
        delete.buttons["Reset all data"].tap()
        XCTAssertEqual(tripCount(), 0)
        snap("data-reset-immediate")
        app.terminate()
        launch(onboarded: false, reset: false)
        let finish = require("finishOnboarding")
        XCTAssertFalse(finish.isEnabled, "Reset carried an old tire answer into onboarding")
        XCTAssertFalse(el("settings").exists)
        XCTAssertEqual(tripCount(), 0)
        XCTAssertFalse(el("helpMapCurvesShare").exists, "Nothing asks about sharing before setup is finished")
        snap("data-reset-onboarding-after-relaunch")
    }

    private func fill(_ identifier: String, _ code: String) {
        let field = require(identifier)
        field.tap()
        field.typeText(code)
    }

    private func submit(_ code: String) {
        fill("passcodeCurrent", code)
        tap("passcodeDone")
    }

    private func endTrip() {
        tap("pauseTrip")
        tap("endTrip")
        tap("debriefDone")
    }

    private func tripCount() -> Int {
        let reading = HostAgent.call("/history/trip-count")
        guard let count = reading["trips"] as? Int else {
            XCTFail("Could not count fixture trips: \(reading)")
            return -1
        }
        return count
    }
}
