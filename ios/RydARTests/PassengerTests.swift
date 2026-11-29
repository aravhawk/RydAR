import XCTest
@testable import RydAR

/// Gap F1. Pure logic and engine behavior, so these also run on Linux in tools/replay.
final class PassengerTests: XCTestCase {
    func testTheGateOpensWithNothingChosenAndPassengerIsNeverTheDefault() {
        XCTAssertNil(DriverGateRules.defaultSelection)
        XCTAssertFalse(DriverGateRules.canStart(DriverGateRules.defaultSelection))
        XCTAssertTrue(DriverGateRules.canStart(.adult))
        XCTAssertTrue(DriverGateRules.canStart(.passenger))
        XCTAssertEqual(DriverGateRules.startLabel(.passenger), PassengerCopy.startLabel)
        XCTAssertEqual(DriverGateRules.startLabel(.adult), PassengerCopy.driverStartLabel)
        XCTAssertNotEqual(PassengerCopy.startLabel, PassengerCopy.driverStartLabel)
    }

    func testPassengerWarnsInPlainWordsThatItNeverSpeaksOrVibrates() {
        XCTAssertTrue(PassengerCopy.warning.contains("Choose Driver if you are driving"))
        XCTAssertTrue(PassengerCopy.detail.contains("No spoken warnings or vibration"))
    }

    func testPassengerGateAllowsNothingForAnyInput() {
        var generator = SeededRandom(seed: 17)
        for _ in 0..<500 {
            let gate = driveGate(
                mode: .passenger,
                speedMps: Double.random(in: -1...45, using: &generator),
                dashEnabled: Bool.random(using: &generator),
                uploadOptIn: Bool.random(using: &generator)
            )
            XCTAssertEqual(gate, DriveGate(allowsSound: false, allowsCamera: false, allowsUpload: false))
        }
    }

    func testDriverAndTeenGatesAreUnchanged() {
        for camera in [false, true] {
            for upload in [false, true] {
                XCTAssertEqual(
                    driveGate(mode: .adult, speedMps: 10, dashEnabled: camera, uploadOptIn: upload),
                    DriveGate(allowsSound: true, allowsCamera: camera, allowsUpload: upload)
                )
                XCTAssertEqual(
                    driveGate(mode: .under18, speedMps: 10, dashEnabled: camera, uploadOptIn: upload),
                    DriveGate(allowsSound: true, allowsCamera: false, allowsUpload: upload)
                )
            }
        }
        XCTAssertTrue(allowsInDriveSound(.adult))
        XCTAssertTrue(allowsInDriveSound(.under18))
        XCTAssertFalse(allowsInDriveSound(.passenger))
    }

    func testPassengerTripHasNoEffectThatReachesTheDriverOrLeavesThePhone() {
        let effects = DriverGateRules.effects(of: .passenger, uploadOptIn: true, cameraOn: true)
        XCTAssertFalse(effects.speaks)
        XCTAssertFalse(effects.vibrates)
        XCTAssertFalse(effects.camera)
        XCTAssertFalse(effects.logs)
        XCTAssertFalse(effects.uploads)
        let driver = DriverGateRules.effects(of: .adult, uploadOptIn: true, cameraOn: true)
        XCTAssertTrue(driver.speaks && driver.vibrates && driver.camera && driver.logs && driver.uploads)
    }

    func testStoredPassengerTripsFromOlderVersionsStillReadAsDriverTrips() {
        XCTAssertEqual(DriverMode.fromStored("passenger"), .adult)
    }

    private func driveTowardACurve(mode: DriverMode) throws -> (updates: [TripUpdate], speech: PlatformSpy, log: PassLog, tripID: String?) {
        let (engine, speech, log) = try makePlatformEngine()
        engine.uploadOptIn = true
        engine.dashEnabled = true
        try engine.beginTrip(driverMode: mode, startSensors: false)
        let tripID = engine.snapshot.tripID
        let curve = PlatformFixtures.curve(id: "c", north: 200, length: 40, radius: 150)
        let start = PlatformFixtures.date(hour: 14)
        var updates: [TripUpdate] = []
        for index in 0...22 {
            let when = start.addingTimeInterval(Double(index))
            updates.append(engine.handle(fix: PlatformFixtures.fix(north: Double(index) * 20, speed: 20, at: when), nearby: [curve], now: when))
        }
        return (updates, speech, log, tripID)
    }

    func testDriverControlSpeaksTapsAndLogsThePass() throws {
        let drive = try driveTowardACurve(mode: .adult)
        XCTAssertFalse(drive.speech.spoken.isEmpty)
        XCTAssertGreaterThan(drive.speech.taps, 0)
        XCTAssertNotNil(try drive.log.trip(id: try XCTUnwrap(drive.tripID)))
        XCTAssertFalse(try drive.log.passes(forTrip: try XCTUnwrap(drive.tripID)).isEmpty)
    }

    func testPassengerTripStaysSilentAndLeavesNoRecord() throws {
        let drive = try driveTowardACurve(mode: .passenger)
        XCTAssertTrue(drive.speech.spoken.isEmpty)
        XCTAssertEqual(drive.speech.taps, 0)
        XCTAssertEqual(drive.speech.holds, 0)
        XCTAssertTrue(drive.updates.allSatisfy { $0.prompt == nil && $0.spokenLine == nil })
        XCTAssertTrue(drive.updates.allSatisfy { !$0.gate.allowsUpload && !$0.gate.allowsCamera && !$0.gate.allowsSound })
        let id = try XCTUnwrap(drive.tripID)
        XCTAssertNil(try drive.log.trip(id: id))
        XCTAssertTrue(try drive.log.passes(forTrip: id).isEmpty)
        XCTAssertTrue(try drive.log.contexts().isEmpty)
    }

    func testPassengerViewStillShowsTheCurveAheadSilently() throws {
        let passenger = try driveTowardACurve(mode: .passenger)
        let driver = try driveTowardACurve(mode: .adult)
        let shown = passenger.updates.compactMap(\.advisoryNotice)
        XCTAssertFalse(shown.isEmpty)
        XCTAssertEqual(shown, driver.updates.compactMap(\.advisoryNotice))
        XCTAssertEqual(passenger.updates.map(\.distanceMeters), driver.updates.map(\.distanceMeters))
    }
}
