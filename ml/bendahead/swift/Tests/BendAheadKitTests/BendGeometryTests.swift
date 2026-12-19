import BendAheadKit
import XCTest

final class BendGeometryTests: XCTestCase {
    let config = BendGeometryConfig()

    func arc(radius: Double, degrees: Double, leadIn: Double = 100) -> [BendPoint] {
        var pts = stride(from: 0.0, through: leadIn, by: 5).map { BendPoint(x: $0, y: 0) }
        let n = Int(degrees)
        for i in 1...n {
            let a = Double(i) * Double.pi / 180
            pts.append(BendPoint(x: leadIn + radius * sin(a), y: radius * (1 - cos(a))))
        }
        let end = pts[pts.count - 1]
        let h = degrees * Double.pi / 180
        for i in 1...20 { pts.append(BendPoint(x: end.x + Double(i * 5) * cos(h), y: end.y + Double(i * 5) * sin(h))) }
        return pts
    }

    func testStraightRoadHasNoBends() {
        let pts = stride(from: 0.0, through: 400, by: 10).map { BendPoint(x: $0, y: 0) }
        let k = BendGeometry.signedCurvature(BendGeometry.resample(pts, step: 1), config: config)
        XCTAssertTrue(BendGeometry.detectBends(k, config: config).isEmpty)
    }

    func testArcRadiusAndTurnAreRecovered() throws {
        let k = BendGeometry.signedCurvature(BendGeometry.resample(arc(radius: 40, degrees: 90), step: 1), config: config)
        let bends = BendGeometry.detectBends(k, config: config)
        XCTAssertEqual(bends.count, 1)
        let b = try XCTUnwrap(bends.first)
        XCTAssertEqual(b.sign, 1)
        XCTAssertEqual(b.minRadiusM, 40, accuracy: 3)
        XCTAssertEqual(b.deflectionDeg, 90, accuracy: 6)
        let p = BendGeometry.profile(k, entry: b.start, sign: b.sign, config: config)
        XCTAssertEqual(p.count, 41)
        XCTAssertEqual(p[0], 0, accuracy: 1e-12)  // straight approach
        XCTAssertGreaterThan(p[25], 0.5)            // inside the bend, same direction
    }
}
