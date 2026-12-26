import XCTest
@testable import RydAR

final class WhyThisSpeedTests: XCTestCase {
    private var savedSpeed: String?
    private var savedDistance: String?

    override func setUp() {
        super.setUp()
        savedSpeed = UserDefaults.standard.string(forKey: UnitSystem.key)
        savedDistance = UserDefaults.standard.string(forKey: UnitSystem.distanceKey)
        UserDefaults.standard.set("imperial", forKey: UnitSystem.key)
        UserDefaults.standard.removeObject(forKey: UnitSystem.distanceKey)
    }

    override func tearDown() {
        UserDefaults.standard.set(savedSpeed, forKey: UnitSystem.key)
        UserDefaults.standard.set(savedDistance, forKey: UnitSystem.distanceKey)
        super.tearDown()
    }

    func testPavedCurveExplainsRadiusSurfaceWetRoadAndThatItIsNotALimit() {
        let range = screeningRange(radiusFeet: 250, surface: .paved, tread: .unsure)
        let explanation = SpeedExplanation.make(radiusFeet: 250, surface: .paved, tread: .unsure, range: range)
        XCTAssertEqual(explanation.rangeLine, "Suggested speed: 22–25 mph")
        XCTAssertTrue(explanation.lines[0].contains("250 ft"))
        XCTAssertTrue(explanation.lines.contains { $0.contains("recorded as paved") })
        XCTAssertTrue(explanation.lines.contains { $0.contains("assumes a wet road") && $0.contains("0.15") })
        XCTAssertTrue(explanation.lines.contains { $0.contains("low end of the range, rounded down") })
        XCTAssertTrue(explanation.lines.last?.contains("not a posted speed limit") == true)
    }

    func testWornTiresAndGravelChangeTheExplanationTheSameWayTheyChangeTheAdvice() {
        let range = screeningRange(radiusFeet: 120, surface: .unpaved, tread: .low)
        let explanation = SpeedExplanation.make(radiusFeet: 120, surface: .unpaved, tread: .low, range: range)
        XCTAssertTrue(explanation.lines.contains { $0.contains("recorded as unpaved") })
        XCTAssertTrue(explanation.lines.contains { $0.contains("0.08") })
        XCTAssertTrue(explanation.lines.contains { $0.contains("tires are worn") })
    }

    func testTheExplainedLowEndIsTheSpokenAdvisory() {
        let range = screeningRange(radiusFeet: 400, surface: .paved, tread: .unsure)
        let explanation = SpeedExplanation.make(radiusFeet: 400, surface: .paved, tread: .unsure, range: range)
        XCTAssertTrue(explanation.rangeLine.contains("\(advisorySpeedMPH(range))"))
        XCTAssertTrue(spokenCurveWarning(advisoryMPH: advisorySpeedMPH(range)).contains("\(advisorySpeedMPH(range))"))
    }

    func testCameraLoweredSurfaceIsExplained() {
        let range = screeningRange(radiusFeet: 200, surface: .unpaved)
        let explanation = SpeedExplanation.make(radiusFeet: 200, surface: .unpaved, tread: .unsure, range: range, cameraLowered: true)
        XCTAssertTrue(explanation.lines.contains { $0.contains("camera saw gravel") })
    }

    func testDebriefAttributesAnUnpavedPassOnAPavedRoadToTheCamera() {
        let curve = PlatformFixtures.curve(id: "paved", north: 100)
        let range = screeningRange(radiusFeet: curve.radiusFeet, surface: .unpaved)
        var pass = TripCurvePass(id: "pass", curve: curve, effectiveMPH: 35, range: range, surfaceUsed: .unpaved)
        XCTAssertTrue(pass.speedExplanation.lines.contains { $0.contains("camera saw gravel") })

        pass.curve.surface = .unpaved
        XCTAssertTrue(pass.speedExplanation.lines.contains { $0.contains("recorded as unpaved") })
    }

    func testMetricRiderGetsMetricNumbers() {
        UserDefaults.standard.set("metric", forKey: UnitSystem.key)
        let range = screeningRange(radiusFeet: 328.084, surface: .paved)
        let explanation = SpeedExplanation.make(radiusFeet: 328.084, surface: .paved, tread: .unsure, range: range)
        XCTAssertTrue(explanation.lines[0].contains("100 m"))
        XCTAssertTrue(explanation.rangeLine.contains("km/h"))
    }
}
