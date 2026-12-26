import XCTest

/// Every main screen in light and dark, English and Spanish, at the default and the largest accessibility text size.
/// Each shot goes to the host agent (simctl io screenshot) and to the xcresult. tools/ci/make_contact_sheet.py turns
/// the folder into one index.html.
final class ScreenshotTourUITests: RydARUITestCase {
    struct Variant {
        let name: String
        let language: String
        let dark: Bool
        let largeText: Bool
        let drive: Bool
    }

    static let variants = [
        Variant(name: "en-light", language: "en", dark: false, largeText: false, drive: true),
        Variant(name: "en-dark", language: "en", dark: true, largeText: false, drive: false),
        Variant(name: "es-light", language: "es", dark: false, largeText: false, drive: false),
        Variant(name: "es-dark", language: "es", dark: true, largeText: false, drive: true),
        Variant(name: "en-light-ax5", language: "en", dark: false, largeText: true, drive: true),
        Variant(name: "en-dark-ax5", language: "en", dark: true, largeText: true, drive: false),
        Variant(name: "es-light-ax5", language: "es", dark: false, largeText: true, drive: false),
        Variant(name: "es-dark-ax5", language: "es", dark: true, largeText: true, drive: false),
    ]

    private func shoot(_ variant: Variant) {
        let old = DriveReplayUITests.routeInfo("old-wire-approach", speed: 10)
        HostAgent.call("/ui", [
            "appearance": variant.dark ? "dark" : "light",
            "content_size": variant.largeText ? "accessibility-extra-extra-extra-large" : "large",
        ])
        HostAgent.privacy("reset", service: "all")
        HostAgent.setLocation(old.start.0, old.start.1)

        launch(onboarded: false, language: variant.language)
        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 45), "The app never drew onboarding")
        snap("\(variant.name)/00-launch")
        snap("\(variant.name)/01-onboarding-top")
        allowLocationInOnboarding(language: variant.language)
        let tread = el("tread-Not sure")
        let finish = reveal("finishOnboarding")
        var chosen = false
        for _ in 0..<8 {
            reveal("tread-Not sure")
            if tread.isHittable, tread.frame.midY < finish.frame.minY - 8 {
                tread.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                pause(0.6)
                if finish.isEnabled { chosen = true; break }
            }
            app.swipeUp()
        }
        XCTAssertTrue(chosen, "The tire choice never registered above the Continue bar")
        snap("\(variant.name)/02-onboarding-bottom")
        finish.tap()
        require("helpMapCurvesShare", timeout: 30)
        snap("\(variant.name)/02b-help-map-curves")
        app.terminate()

        launch(onboarded: true, language: variant.language)
        waitForStartTrip()
        snap("\(variant.name)/03-home")

        tap("openMap")
        pause(3)
        snap("\(variant.name)/04-map")
        app.navigationBars.buttons.firstMatch.tap()

        let mount = reveal("checkMount")
        scrollIntoView(mount)
        // The link wraps at AX5 and counts as hittable while its first line is still under the
        // navigation bar, so bring all of it below the bar first.
        let barBottom = app.navigationBars.firstMatch.frame.maxY
        for _ in 0..<6 where mount.frame.minY < barBottom {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertGreaterThanOrEqual(mount.frame.minY, barBottom, "The mount link stayed under the navigation bar")
        // Aim at the first line, not the gap between lines.
        mount.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        let back = app.navigationBars.buttons["BackButton"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "The mount guide did not open")
        snap("\(variant.name)/05-mount-check")
        back.tap()

        tap("settings")
        require("appearance")
        snap("\(variant.name)/06-settings-top")
        app.swipeUp()
        snap("\(variant.name)/07-settings-middle")
        for _ in 0..<5 { app.swipeUp() }
        snap("\(variant.name)/08-settings-bottom")
        app.navigationBars.buttons.firstMatch.tap()

        tap("startTrip")
        require("driver-adult")
        snap("\(variant.name)/09-driver-gate")
        tap("driver-passenger")
        snap("\(variant.name)/10-driver-gate-passenger")
        tap("driver-adult")
        tap("confirmDriver")
        require("pauseTrip", timeout: 45)
        snap("\(variant.name)/11-drive-waiting")

        if variant.drive {
            HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10"])
            var shot = false
            let deadline = Date().addingTimeInterval(old.seconds + 15)
            while Date() < deadline {
                let events = (probe()["events"] as? [[String: Any]]) ?? []
                if events.contains(where: { $0["type"] as? String == "curve" }) {
                    pause(1)
                    snap("\(variant.name)/12-drive-warning")
                    shot = true
                    break
                }
                pause(0.7)
            }
            XCTAssertTrue(shot, "No warning reached the screen for the tour")
            HostAgent.clearLocation()
        }
        tap("pauseTrip")
        snap("\(variant.name)/13-drive-paused")
        tap("endTrip")
        require("debriefDone", timeout: 30)
        snap("\(variant.name)/14-debrief")
        tap("debriefDone")
    }

    func testTourLightEnglish() throws { shoot(Self.variants[0]) }
    func testTourDarkEnglish() throws { shoot(Self.variants[1]) }
    func testTourLightSpanish() throws { shoot(Self.variants[2]) }
    func testTourDarkSpanish() throws { shoot(Self.variants[3]) }
    func testTourLightEnglishLargestText() throws { shoot(Self.variants[4]) }
    func testTourDarkEnglishLargestText() throws { shoot(Self.variants[5]) }
    func testTourLightSpanishLargestText() throws { shoot(Self.variants[6]) }
    func testTourDarkSpanishLargestText() throws { shoot(Self.variants[7]) }
}
