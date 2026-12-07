import XCTest
@testable import RydAR

final class AnonymousPassTests: XCTestCase {
    func testUploadKeepsTheRecordedSpeed() {
        XCTAssertEqual(AnonymousPass.uploadSpeed(22.9), 22.9, accuracy: 0.001)
        XCTAssertEqual(AnonymousPass.uploadSpeed(44.7), 44.7, accuracy: 0.001)
        XCTAssertEqual(AnonymousPass.uploadSpeed(-4), 0, accuracy: 0.001)
        XCTAssertEqual(AnonymousPass.uploadSpeed(180), 150, accuracy: 0.001)
        XCTAssertEqual(AnonymousPass.uploadSpeed(.nan), 0, accuracy: 0.001)
    }

    func testBodyMatchesThePassContract() {
        let body = AnonymousPass.body(from: sample(id: "007-2-3", speed: 44.7, hour: 14), appVersion: "0.1.0")
        XCTAssertEqual(body?.curve_id, "007-2-3")
        XCTAssertEqual(body?.direction, "N")
        XCTAssertEqual(body?.speed_band_mph ?? -1, 44.7, accuracy: 0.001)
        XCTAssertEqual(body?.hour_bucket, 14)
        XCTAssertEqual(body?.app_version, "0.1.0")
        XCTAssertNil(AnonymousPass.body(from: sample(id: "preview-curve", speed: 20, hour: 14), appVersion: "0.1.0"))
        XCTAssertNil(AnonymousPass.body(from: sample(id: "143-9-1", speed: 20, hour: 14), appVersion: " "))
        XCTAssertNil(AnonymousPass.body(from: sample(id: "143-9-1", speed: 20, hour: 24), appVersion: "0.1.0"))
        XCTAssertNotNil(AnonymousPass.body(from: sample(id: "119-4-8", speed: 30, hour: 9), appVersion: "0.1.0"))
        XCTAssertNil(AnonymousPass.body(from: sample(id: "002-1-1", speed: 30, hour: 9), appVersion: "0.1.0"))
    }

    func testCurveIDsAcceptOnlyASCIIDigits() {
        XCTAssertTrue(AnonymousPass.isCurveID("007-2-3"))
        XCTAssertFalse(AnonymousPass.isCurveID("٠٠٧-2-3"), "Arabic-Indic digits are not curve ids")
        XCTAssertFalse(AnonymousPass.isCurveID("007-2"))
    }

    func testStatePackIDsMatchTheServerGrammar() {
        XCTAssertTrue(AnonymousPass.isCurveID("AL-16-1204-3"))
        XCTAssertTrue(AnonymousPass.isCurveID("AR-5-1-0"))
        XCTAssertTrue(AnonymousPass.isCurveID("WA-60-123456789-123456"))
        XCTAssertFalse(AnonymousPass.isCurveID("al-16-1204-3"))
        XCTAssertFalse(AnonymousPass.isCurveID("AL-0-1204-3"))
        XCTAssertFalse(AnonymousPass.isCurveID("AL-61-1204-3"))
        XCTAssertFalse(AnonymousPass.isCurveID("AL-05-1204-3"))
        XCTAssertFalse(AnonymousPass.isCurveID("AL-16-1234567890-3"))
        XCTAssertFalse(AnonymousPass.isCurveID("AL-16-1204-1234567"))
        XCTAssertFalse(AnonymousPass.isCurveID("AL-16-١٢٠٤-3"))
        XCTAssertFalse(AnonymousPass.isCurveID("ALA-16-1204-3"))
    }

    private func sample(id: String, speed: Double, hour: Int) -> CompletedPass {
        CompletedPass(
            curveID: id,
            direction: "N",
            effectiveSpeedMPH: speed,
            vLoMPH: 19,
            vHiMPH: 23,
            spoke: true,
            hourBucket: hour,
            late: false,
            surfaceUsed: .paved,
            radiusBand: "150-300",
            lookAheadMeters: 140,
            contextKey: "paved|150-300|day"
        )
    }
}
