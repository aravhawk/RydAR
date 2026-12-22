import XCTest

final class WetRoadLayoutUITests: RydARUITestCase {
    func testWetRoadNativeSwitchCanBeReachedAndToggledInDarkDrive() {
        checkWetRoad(language: "en", size: "large")
    }

    func testWetRoadNativeSwitchCanBeReachedWithSpanishAccessibilityText() {
        checkWetRoad(language: "es", size: "accessibility-extra-extra-extra-large")
    }

    private func checkWetRoad(language: String, size: String) {
        HostAgent.call("/ui", ["appearance": "dark", "content_size": size])
        HostAgent.privacy("grant")
        let fixture = DriveReplayUITests.routeInfo("old-wire-approach", speed: 10)
        HostAgent.setLocation(fixture.start.0, fixture.start.1)
        launch(language: language)
        startTrip(as: "adult")
        let pause = require("pauseTrip", timeout: 45)
        let wet = reveal("wetRoad")
        scrollIntoView(wet)
        XCTAssertTrue(wet.isHittable)
        XCTAssertLessThan(wet.frame.maxX, pause.frame.maxX - 3, "The switch needs a trailing drawing gutter")
        snap("wet-road-" + language)
        let before = wet.value as? String
        flip("wetRoad")
        XCTAssertNotEqual(wet.value as? String, before)
        flip("wetRoad")
        XCTAssertEqual(wet.value as? String, before)
    }
}
