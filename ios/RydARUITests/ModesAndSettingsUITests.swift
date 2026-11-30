import XCTest

/// Driver, Teen and Passenger choices at the gate, then Settings: units, appearance, accessibility, language.
final class ModesAndSettingsUITests: RydARUITestCase {
    private let benton = (latitude: 36.2719, longitude: -94.1162)

    private func readyHome(language: String = "en", extra: [String] = []) {
        HostAgent.privacy("grant")
        HostAgent.setLocation(benton.latitude, benton.longitude)
        launch(language: language, extra: extra)
        require("startTrip", timeout: 60)
    }

    func testDriverGateOffersAllThreeChoicesAndNeedsOne() throws {
        readyHome()
        let start = require("startTrip", timeout: 90)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)
        waitForExpectations(timeout: 90)
        start.tap()

        require("driver-adult")
        require("driver-under18")
        require("driver-passenger")
        XCTAssertFalse(el("confirmDriver").isEnabled, "The gate must open with nothing chosen")
        snap("gate-nothing-chosen")

        tap("driver-passenger")
        require("passengerWarning")
        snap("gate-passenger")
        tap("driver-adult")
        XCTAssertFalse(el("passengerWarning").exists, "Passenger warning stayed after choosing Driver")
        XCTAssertTrue(el("confirmDriver").isEnabled)
        snap("gate-driver")
    }

    func testEachModeStartsATrip() throws {
        for mode in ["adult", "under18", "passenger"] {
            readyHome()
            startTrip(as: mode)
            require("pauseTrip", timeout: 30)
            XCTAssertTrue(el("driveHeader").exists, "no drive header in \(mode) mode")
            snap("trip-\(mode)")
            tap("pauseTrip")
            tap("endTrip")
            require("debriefDone", timeout: 30)
            snap("debrief-\(mode)")
            tap("debriefDone")
            app.terminate()
        }
    }

    func testSettingsUnitsAppearanceAndAccessibilityControls() throws {
        readyHome()
        tap("settings")
        require("appearance")
        snap("settings-top")

        let metric = require("metricUnits")
        let before = metric.value as? String
        metric.tap()
        let after = el("metricUnits").value as? String
        XCTAssertNotEqual(before, after, "Use metric did not toggle")
        snap("settings-metric")

        el("appearance").buttons["Dark"].tap()
        snap("settings-dark")
        el("appearance").buttons["Light"].tap()

        let contrast = require("driveHighContrast")
        scrollIntoView(contrast)
        let contrastBefore = contrast.value as? String
        contrast.tap()
        XCTAssertNotEqual(contrastBefore, el("driveHighContrast").value as? String, "High-contrast did not toggle")

        let style = require("warningStyle")
        scrollIntoView(style)
        XCTAssertTrue(style.exists)
        snap("settings-warnings")

        for identifier in ["treadSetting", "personalization", "signLog", "resetSettings", "deleteAllData"] {
            let element = require(identifier)
            scrollIntoView(element)
            XCTAssertTrue(element.exists, "\(identifier) is missing from Settings")
        }
        snap("settings-bottom")
    }

    func testSpanishInterface() throws {
        HostAgent.privacy("grant")
        HostAgent.setLocation(benton.latitude, benton.longitude)
        launch(language: "es")
        require("startTrip", timeout: 60)
        XCTAssertTrue(app.staticTexts["Estacionado."].waitForExistence(timeout: 10), "Home is not in Spanish")
        XCTAssertTrue(el("startTrip").label.contains("Iniciar viaje"), "Start trip label: \(el("startTrip").label)")
        snap("es-home")
        tap("settings")
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 15) || app.staticTexts["Ajustes"].exists, "Settings title is not Spanish")
        snap("es-settings")
    }

    func testLargestAccessibilityTextKeepsActionsReachable() throws {
        HostAgent.call("/ui", ["content_size": "accessibility-extra-extra-extra-large"])
        readyHome()
        let start = require("startTrip", timeout: 60)
        scrollIntoView(start)
        XCTAssertTrue(start.exists)
        snap("ax5-home")
        let settings = require("settings")
        XCTAssertTrue(settings.isHittable, "Settings button is not reachable at the largest text size")
        settings.tap()
        require("appearance")
        snap("ax5-settings")
    }
}
