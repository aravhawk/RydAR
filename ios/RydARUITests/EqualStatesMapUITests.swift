import XCTest

/// Every state is equal on the Map and in About: the map opens on the rider wherever they are, or on the whole
/// country with no location, and the place menu groups counties under their state in alphabetical order.
final class EqualStatesMapUITests: RydARUITestCase {
    private func openMap(location: (Double, Double)?, granted: Bool) {
        HostAgent.privacy(granted ? "grant" : "revoke")
        if let location { HostAgent.setLocation(location.0, location.1) }
        launch(onboarded: true)
        tap("openMap")
        require("mapCounty", timeout: 45)
    }

    func testMapWithoutLocationOpensTheWholeCountryAndOffersEveryState() {
        openMap(location: nil, granted: false)
        pause(3)
        snap("equal-states/map-no-location")
        XCTAssertTrue(el("mapCounty").label.contains("All coverage"), "The place menu starts on All coverage: \(el("mapCounty").label)")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Arkansas'")).firstMatch.exists,
                       "Nothing on the opening map names Arkansas")
        tap("mapCounty")
        XCTAssertTrue(app.buttons["All coverage"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["All of Arkansas"].exists)
        let alabama = app.buttons["Alabama"].firstMatch
        let arkansas = app.buttons["Arkansas"].firstMatch
        XCTAssertTrue(alabama.waitForExistence(timeout: 10), "Alabama is missing from the place menu")
        XCTAssertTrue(arkansas.exists, "Arkansas is listed like every other state")
        XCTAssertLessThan(alabama.frame.minY, arkansas.frame.minY, "The states are alphabetical, no state first")
        snap("equal-states/map-place-menu")
        let alaska = app.buttons["Alaska"].firstMatch
        XCTAssertTrue(alaska.exists)
        alaska.tap()
        pause(3)
        XCTAssertTrue(app.buttons["mapCounty"].firstMatch.label.contains("Alaska"), "Picking a state names it: \(app.buttons["mapCounty"].firstMatch.label)")
        snap("equal-states/map-state-picked")
        tap("mapStateCounties")
        let county = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Anchorage'")).firstMatch
        XCTAssertTrue(county.waitForExistence(timeout: 10), "A state opens its counties. Buttons: \(app.buttons.allElementsBoundByIndex.prefix(30).map(\.label))")
        county.tap()
        pause(3)
        XCTAssertTrue(app.buttons["mapCounty"].firstMatch.label.contains(", Alaska"), "The menu names the county and its state: \(app.buttons["mapCounty"].firstMatch.label)")
        snap("equal-states/map-county-picked")
        tap("mapCounty")
        app.buttons["All coverage"].firstMatch.tap()
        pause(2)
        XCTAssertTrue(el("mapCounty").label.contains("All coverage"))
        snap("equal-states/map-all-coverage")
    }

    func testMapOpensOnTheRiderOutsideArkansas() {
        openMap(location: (30.2672, -97.7431), granted: true)
        pause(6)
        XCTAssertTrue(el("mapCounty").label.contains("All coverage"))
        snap("equal-states/map-rider-austin")
        tap("mapCounty")
        XCTAssertTrue(app.buttons["Alabama"].firstMatch.waitForExistence(timeout: 10), "The states are listed")
        app.buttons["All coverage"].firstMatch.tap()
        pause(2)
        snap("equal-states/map-reset-united-states")
    }

    func testAboutCreditsTheRoadSourcesWithoutAnArkansasLine() {
        HostAgent.privacy("grant")
        HostAgent.setLocation(36.2719, -94.1162)
        launch(onboarded: true)
        tap("settings")
        _ = reveal("openDashCredits")
        let credit = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'FHWA HPMS' AND label CONTAINS 'OpenStreetMap contributors' AND label CONTAINS 'Arkansas GIS Office'")).firstMatch
        XCTAssertTrue(credit.waitForExistence(timeout: 10), "About lists every road data source")
        XCTAssertFalse(credit.label.hasPrefix("Arkansas"))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Arkansas:'")).firstMatch.exists,
                       "The always-on Arkansas line is gone")
        snap("equal-states/about-road-data")
    }
}
