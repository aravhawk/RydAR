import XCTest
import ImageIO
import UIKit
@testable import RydAR

final class DriveAccessibilityTests: XCTestCase {
    func testSummaryReadsTheCurveInOrderAndSkipsMissingParts() {
        let full = driveAccessibilitySummary(
            distance: "400 ft", headline: "Main Street", notice: "Suggested speed: 25 mph",
            surface: "Paved", range: "Suggested range 22 to 25 mph"
        )
        XCTAssertEqual(full, "Next curve in 400 ft. Main Street. Suggested speed: 25 mph. Paved. Suggested range 22 to 25 mph")
        let sparse = driveAccessibilitySummary(distance: nil, headline: "No curve ahead", notice: nil, surface: nil, range: nil)
        XCTAssertEqual(sparse, "No curve ahead")
    }

    func testIncreaseContrastAndBoldTextAreHonored() {
        let none = DriveContrast(userHighContrast: false, systemIncreasedContrast: false, boldText: false)
        XCTAssertFalse(none.highContrast)
        XCTAssertFalse(none.secondaryUsesPrimary)
        XCTAssertTrue(none.showsGlass)
        let system = DriveContrast(userHighContrast: false, systemIncreasedContrast: true, boldText: false)
        XCTAssertTrue(system.highContrast)
        XCTAssertTrue(system.secondaryUsesPrimary)
        XCTAssertFalse(system.showsGlass)
        let own = DriveContrast(userHighContrast: true, systemIncreasedContrast: false, boldText: false)
        XCTAssertTrue(own.highContrast)
        let bold = DriveContrast(userHighContrast: false, systemIncreasedContrast: false, boldText: true)
        XCTAssertFalse(bold.highContrast)
        XCTAssertTrue(bold.secondaryUsesPrimary)
    }

    func testDriveHighContrastIsOnByDefault() {
        XCTAssertTrue(DriveContrast.defaultEnabled)
    }

    func testHighContrastColorsMeetSevenToOne() {
        XCTAssertGreaterThanOrEqual(DrivePalette.lightWarning.contrast(with: DrivePalette.lightBackground), 7)
        XCTAssertGreaterThanOrEqual(DrivePalette.darkWarning.contrast(with: DrivePalette.darkBackground), 7)
        XCTAssertGreaterThanOrEqual(DrivePalette.bannerText.contrast(with: DrivePalette.bannerBackground), 7)
        XCTAssertGreaterThanOrEqual(DrivePalette.standardLightWarning.contrast(with: DrivePalette.lightBackground), 4.5)
    }

    func testWarningBannerKeepsSevenToOneAtTheLightestPointOfItsPulse() {
        let red = DrivePalette.bannerBackground
        let opacity = DrivePalette.bannerPulseOpacity
        // The light system background is the worst case for white text.
        let faded = RGB(red: red.red * opacity + (1 - opacity),
                        green: red.green * opacity + (1 - opacity),
                        blue: red.blue * opacity + (1 - opacity))
        XCTAssertGreaterThanOrEqual(DrivePalette.bannerText.contrast(with: faded), 7)
    }

    func testContrastRatioMatchesTheWCAGDefinition() {
        let black = RGB(red: 0, green: 0, blue: 0)
        let white = RGB(red: 1, green: 1, blue: 1)
        XCTAssertEqual(black.contrast(with: white), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrast(with: white), 1, accuracy: 0.001)
    }

    func testDeviceOrientationMapsToTheImageOrientationThatPutsTheRoadAtTheBottom() {
        XCTAssertEqual(DashOrientation.imageOrientation(for: .portrait), .right)
        XCTAssertEqual(DashOrientation.imageOrientation(for: .portraitUpsideDown), .left)
        XCTAssertEqual(DashOrientation.imageOrientation(for: .landscapeLeft), .up)
        XCTAssertEqual(DashOrientation.imageOrientation(for: .landscapeRight), .down)
        XCTAssertNil(DashOrientation.imageOrientation(for: .faceUp))
        XCTAssertNil(DashOrientation.imageOrientation(for: .faceDown))
        XCTAssertNil(DashOrientation.imageOrientation(for: .unknown))
    }

    func testRoadCropStaysLowerCenterInALandscapeFrame() {
        let landscape = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let crop = DashCrop.road(in: landscape)
        XCTAssertEqual(crop.midX, landscape.midX, accuracy: 0.001)
        XCTAssertEqual(crop.minY, landscape.minY, accuracy: 0.001)
        XCTAssertEqual(crop.width, 640, accuracy: 0.001)
        XCTAssertEqual(crop.height, 324, accuracy: 0.001)
    }

    func testTrackerStartsInPortrait() {
        let tracker = DashOrientationTracker()
        XCTAssertEqual(tracker.orientation, .right)
    }
}

final class MapEncodingTests: XCTestCase {
    func testPavedAndUnpavedDifferByDashWidthAndMarkerNotJustColor() {
        for selected in [false, true] {
            let paved = MapEncoding.style(for: .paved, selected: selected)
            let unpaved = MapEncoding.style(for: .unpaved, selected: selected)
            XCTAssertTrue(paved.dash.isEmpty)
            XCTAssertFalse(unpaved.dash.isEmpty)
            XCTAssertNotEqual(paved.width, unpaved.width)
            XCTAssertFalse(paved.diamondMarker)
            XCTAssertTrue(unpaved.diamondMarker)
        }
    }

    func testStrokeStyleCarriesTheDashPattern() {
        XCTAssertTrue(MapEncoding.stroke(for: .paved, selected: false).dash.isEmpty)
        XCTAssertEqual(MapEncoding.stroke(for: .unpaved, selected: false).dash, [7, 5])
        XCTAssertEqual(MapEncoding.stroke(for: .unpaved, selected: false).lineCap, .butt)
    }

    func testLegendDescribesBothEncodings() {
        XCTAssertTrue(MapEncoding.legendText(for: .paved).contains("solid"))
        XCTAssertTrue(MapEncoding.legendText(for: .unpaved).contains("dashed"))
    }

    func testSuggestedRangeUsesTheLocaleConnectorInBothUnits() throws {
        let key = UnitSystem.key
        let saved = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        let spanishPath = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "es", ofType: "lproj")
            ?? Bundle.main.path(forResource: "es", ofType: "lproj"))
        let spanish = try XCTUnwrap(Bundle(path: spanishPath))
        let english = Bundle.main

        UserDefaults.standard.set(UnitSystem.imperial.rawValue, forKey: key)
        XCTAssertEqual(suggestedSpeedRangeText(low: 22, high: 25, bundle: english), "22 to 25 mph")
        XCTAssertEqual(suggestedSpeedRangeText(low: 22, high: 25, bundle: spanish), "22 a 25 mph")

        UserDefaults.standard.set(UnitSystem.metric.rawValue, forKey: key)
        XCTAssertEqual(suggestedSpeedRangeText(low: 11, high: 14, bundle: english), "17 to 22 km/h")
        XCTAssertEqual(suggestedSpeedRangeText(low: 11, high: 14, bundle: spanish), "17 a 22 km/h")
    }

    func testSummaryDoesNotDoublePunctuation() {
        let text = driveAccessibilitySummary(
            distance: "400 ft", headline: "Main Street", notice: "Slow down.",
            surface: "Paved", range: "Suggested range 22 to 25 mph"
        )
        XCTAssertFalse(text.contains(".."))
        XCTAssertEqual(text, "Next curve in 400 ft. Main Street. Slow down. Paved. Suggested range 22 to 25 mph")
    }

    func testGlanceMapRebuildWaitsForTheTimerAndHoldsDuringAWarning() {
        XCTAssertFalse(GlanceMapRefresh.shouldRebuild(secondsSinceBuild: 599, warningVisible: false, memoryWarning: false))
        XCTAssertTrue(GlanceMapRefresh.shouldRebuild(secondsSinceBuild: 600, warningVisible: false, memoryWarning: false))
        XCTAssertTrue(GlanceMapRefresh.shouldRebuild(secondsSinceBuild: 5, warningVisible: false, memoryWarning: true))
        XCTAssertFalse(GlanceMapRefresh.shouldRebuild(secondsSinceBuild: 5000, warningVisible: true, memoryWarning: true))
    }
}
