import XCTest
@testable import RydAR

/// Gap F2, on synthetic gravity vectors. Upright portrait is (0, -1, 0). Flat with the screen up is (0, 0, -1).
final class MountCheckTests: XCTestCase {
    private func upright(tiltBackDegrees degrees: Double) -> GravityVector {
        let radians = degrees * .pi / 180
        return GravityVector(x: 0, y: -cos(radians), z: -sin(radians))
    }

    func testUprightPortraitWithTheCameraOnTheRoadIsReady() {
        for tilt in [0.0, 5, 15, 24] {
            let result = MountCheck.assess(upright(tiltBackDegrees: tilt))
            XCTAssertEqual(result.orientation, .portraitUpright, "tilt \(tilt)")
            XCTAssertTrue(result.cameraCheckReady)
        }
        XCTAssertTrue(MountCheck.assess(upright(tiltBackDegrees: -8)).cameraCheckReady)
    }

    func testFlatOnASeatIsNotReadyAndSaysWarningsStillWork() {
        for z in [-1.0, 1.0] {
            let result = MountCheck.assess(GravityVector(x: 0, y: 0, z: z))
            XCTAssertEqual(result.orientation, .flat)
            XCTAssertEqual(result.verdict, .warningsOnly)
            XCTAssertTrue(result.detail.contains("Curve warnings still work"))
        }
    }

    func testLandscapeEitherWayIsNotReadyForTheCameraCheck() {
        XCTAssertEqual(MountCheck.assess(GravityVector(x: 1, y: 0, z: 0)).orientation, .landscapeRightEdgeDown)
        XCTAssertEqual(MountCheck.assess(GravityVector(x: -1, y: 0, z: 0)).orientation, .landscapeLeftEdgeDown)
        XCTAssertFalse(MountCheck.assess(GravityVector(x: 1, y: 0, z: 0)).cameraCheckReady)
        XCTAssertTrue(MountCheck.assess(GravityVector(x: 1, y: 0, z: 0)).detail.contains("camera check"))
    }

    func testUpsideDownAndDiagonalAreNotReady() {
        XCTAssertEqual(MountCheck.assess(GravityVector(x: 0, y: 1, z: 0)).orientation, .portraitUpsideDown)
        XCTAssertEqual(MountCheck.assess(GravityVector(x: -0.707, y: -0.707, z: 0)).orientation, .rotated)
        XCTAssertEqual(MountCheck.assess(GravityVector(x: 0.2, y: -0.98, z: 0)).orientation, .portraitUpright)
    }

    func testALeaningPhoneSaysWhichWayTheCameraPoints() {
        let low = MountCheck.assess(upright(tiltBackDegrees: 45))
        XCTAssertEqual(low.orientation, .leaning)
        XCTAssertEqual(low.headline, "Camera points too low")
        let high = MountCheck.assess(upright(tiltBackDegrees: -25))
        XCTAssertEqual(high.orientation, .leaning)
        XCTAssertEqual(high.headline, "Camera points too high")
    }

    func testNoUsableReadingIsUnknownAndNeverReady() {
        for vector in [GravityVector(x: 0, y: 0, z: 0), GravityVector(x: .nan, y: 0, z: 0), GravityVector(x: 0, y: -3, z: 0)] {
            let result = MountCheck.assess(vector)
            XCTAssertEqual(result.orientation, .unknown)
            XCTAssertFalse(result.cameraCheckReady)
        }
    }

    /// Ready means upright portrait, camera within range and no more than 20 degrees of roll, for every random orientation.
    func testReadyAlwaysMeansAnUprightForwardFacingMount() {
        var generator = SeededRandom(seed: 2026)
        var ready = 0
        for _ in 0..<5_000 {
            var x = Double.random(in: -1...1, using: &generator)
            var y = Double.random(in: -1...1, using: &generator)
            var z = Double.random(in: -1...1, using: &generator)
            let length = (x * x + y * y + z * z).squareRoot()
            guard length > 0.1 else { continue }
            x /= length; y /= length; z /= length
            let result = MountCheck.assess(GravityVector(x: x, y: y, z: z))
            guard result.cameraCheckReady else { continue }
            ready += 1
            XCTAssertEqual(result.orientation, .portraitUpright)
            XCTAssertLessThan(y, 0)
            let pitch = try? XCTUnwrap(result.cameraPitchDegrees)
            XCTAssertTrue(MountCheck.pitchRangeDegrees.contains(pitch ?? 999))
            XCTAssertLessThanOrEqual(abs(x), abs(y) * tan(MountCheck.rollToleranceDegrees * .pi / 180) + 1e-9)
        }
        XCTAssertGreaterThan(ready, 0)
    }

    func testInvalidGravityClearsReadinessAndDoesNotPoisonTheNextReading() {
        for invalid in [GravityVector(x: 0, y: 0, z: 0), GravityVector(x: .nan, y: -1, z: 0),
                        GravityVector(x: 0, y: -3, z: 0), GravityVector(x: 0, y: 0, z: .infinity)] {
            var smoother = GravitySmoother()
            let upright = upright(tiltBackDegrees: 0)
            XCTAssertTrue(MountCheck.assess(smoother.add(upright)).cameraCheckReady)
            XCTAssertEqual(MountCheck.assess(smoother.add(invalid)).orientation, .unknown)
            XCTAssertEqual(MountCheck.assess(smoother.add(GravityVector(x: 0, y: 0, z: -1))).orientation, .flat)
        }
    }

    func testOneBumpDoesNotFlipTheVerdict() {
        var smoother = GravitySmoother()
        var last = MountCheck.assess(GravityVector(x: 0, y: 0, z: 0))
        for _ in 0..<10 { last = MountCheck.assess(smoother.add(upright(tiltBackDegrees: 10))) }
        XCTAssertTrue(last.cameraCheckReady)
        let bumped = MountCheck.assess(smoother.add(GravityVector(x: 0, y: 0, z: -1)))
        XCTAssertTrue(bumped.cameraCheckReady)
        var steady = MountCheck.assess(smoother.add(GravityVector(x: 0, y: 0, z: -1)))
        for _ in 0..<30 { steady = MountCheck.assess(smoother.add(GravityVector(x: 0, y: 0, z: -1))) }
        XCTAssertEqual(steady.orientation, .flat)
    }

    func testPassengerAndDriverGateRowsAreWorded() {
        XCTAssertEqual(DriverMode.passenger.screenTitle, PassengerCopy.title)
        XCTAssertEqual(DriverMode.passenger.screenDetail, PassengerCopy.detail)
        XCTAssertNotEqual(DriverMode.passenger.screenTitle, DriverMode.adult.screenTitle)
        XCTAssertEqual(TripStatusText.parkedAction, "End trip")
    }
}
