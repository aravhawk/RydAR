import ActivityKit
import CoreLocation
import XCTest
@testable import RydAR

@MainActor
final class DriveSystemBehaviorTests: XCTestCase {
    func testLocationDelegateRejectsCoarseJitterAndStaleFixesAndRecoversAfterATunnel() throws {
        let (engine, speech, _) = try makePlatformEngine()
        engine.coverageProvider = { nil }
        try engine.beginTrip(driverMode: .adult, startSensors: false)
        defer { engine.endTrip() }
        let manager = ScriptedLocationManager()
        manager.delegate = engine
        var updates: [TripUpdate] = []
        var notices: [DriveNotice] = []
        engine.onHandled = { update, _ in updates.append(update) }
        engine.onNotice = { notices.append($0) }

        manager.emit(north: 0)
        XCTAssertEqual(updates.last?.gpsStatus, "GPS ready")
        manager.emit(north: 150, accuracy: 150)
        manager.emit(north: -150, accuracy: 150)
        manager.emit(north: 12, age: 120)
        XCTAssertEqual(updates.map(\.gpsStatus), [
            "GPS ready", "Location isn't precise enough", "Location isn't precise enough", "Waiting for location",
        ])
        XCTAssertEqual(notices, [])
        XCTAssertEqual(speech.spoken, [])

        let lastFix = Date()
        engine.tickNotices(at: lastFix.addingTimeInterval(4))
        XCTAssertEqual(notices, [])
        engine.tickNotices(at: lastFix.addingTimeInterval(6))
        engine.tickNotices(at: lastFix.addingTimeInterval(7))
        XCTAssertEqual(notices, [.gpsLost])
        XCTAssertEqual(engine.warningAvailability, .gpsLost)
        XCTAssertEqual(speech.spoken, ["GPS signal lost. Curve warnings are paused."])

        let recovery = lastFix.addingTimeInterval(8)
        for step in 0...3 {
            let moment = recovery.addingTimeInterval(Double(step))
            let fix = PlatformFixtures.fix(north: Double(100 + step * 12), speed: 12, at: moment)
            engine.handle(fix: fix, now: moment)
            XCTAssertEqual(updates.last?.gpsStatus, "GPS ready")
            XCTAssertEqual(engine.warningAvailability, step == 3 ? .on : .gpsLost)
        }
        XCTAssertEqual(notices, [.gpsLost, .gpsRestored])
        XCTAssertEqual(engine.noticeLine(at: recovery.addingTimeInterval(3)), "GPS restored. Curve warnings are on.")
        XCTAssertEqual(speech.spoken.count, 1)
        XCTAssertEqual(speech.taps, 2)
    }

    func testDisplayHoldDoesNotReportMissingFixesAtFourOrFifteenSeconds() {
        let last = Date(timeIntervalSince1970: 1_000)
        for seconds in [4.1, 6, 15] {
            XCTAssertFalse(DriveDisplayHold.signalIsMissing(lastFix: last, now: last.addingTimeInterval(seconds)))
        }
        XCTAssertTrue(DriveDisplayHold.signalIsMissing(lastFix: last, now: last.addingTimeInterval(15.001)))
    }

    func testReducedAccuracyBlocksStartAndReportsPreciseLocationOff() {
        let readiness = TripReadiness.evaluate(
            authorization: .authorizedWhenInUse, accuracy: .reducedAccuracy,
            latitude: 36.3, longitude: -94.2, coverage: nil
        )
        XCTAssertFalse(readiness.canStart)
        XCTAssertEqual(readiness.explanation, "Trips need Precise Location to match the curve you're approaching.")
        XCTAssertEqual(locationBanner(authorization: .authorizedWhenInUse, accuracy: .reducedAccuracy), "Precise location is off")
    }

    func testPowerNotificationsStopCameraWithoutChangingWarningOutput() throws {
        let (engine, speech, _) = try makePlatformEngine()
        engine.coverageProvider = { nil }
        let center = NotificationCenter()
        var conditions = PowerConditions()
        let monitor = PowerMonitor(conditions: { conditions }, center: center)
        let bridge = TripScreenBridge()
        let camera = PowerCamera()
        let session = LiveTripSession(engine: engine, bridge: bridge, curves: PlatformEmptyStore(),
                                      startSensors: false, camera: camera, uploader: PassUpload(endpoint: nil), power: monitor)
        let previous = UserDefaults.standard.object(forKey: DashPreference.key)
        UserDefaults.standard.set(true, forKey: DashPreference.key)
        defer {
            bridge.onFinish?()
            UserDefaults.standard.set(previous, forKey: DashPreference.key)
            withExtendedLifetime(session) {}
        }
        bridge.start(mode: .adult, uploadOptIn: false)
        let trip = try XCTUnwrap(engine.snapshot.tripID)
        XCTAssertTrue(camera.running)
        XCTAssertNil(bridge.powerNotice)
        let curve = PlatformFixtures.curve(id: "power-parity", north: 80)
        let time = PlatformFixtures.date(hour: 14)
        func replay() -> [String] {
            (0..<3).compactMap { index in
                let when = time.addingTimeInterval(Double(index))
                let update = engine.handle(fix: PlatformFixtures.fix(speed: 20, at: when), nearby: [curve], now: when)
                guard update.prompt == .speak, let line = update.spokenLine else { return nil }
                return "\(index)|\(update.matchedCurveID ?? "")|\(line)"
            }
        }
        let nominal = replay()
        XCTAssertEqual(nominal.count, 1)
        let nominalSpeech = speech.spoken
        XCTAssertEqual(nominalSpeech.count, 1)

        conditions.lowPowerMode = true
        center.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
        XCTAssertFalse(camera.running)
        XCTAssertEqual(bridge.powerNotice, "Camera check paused because Low Power Mode is on. Curve warnings stay on.")
        XCTAssertEqual(monitor.plan.hudMinIntervalSeconds, 2)
        XCTAssertEqual(engine.snapshot.tripID, trip)
        bridge.onFinish?()
        bridge.start(mode: .adult, uploadOptIn: false)
        XCTAssertEqual(replay(), nominal)
        XCTAssertEqual(speech.spoken, nominalSpeech + nominalSpeech)

        conditions.thermal = DeviceThermal(ProcessInfo.ThermalState.serious)
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        XCTAssertFalse(camera.running)
        XCTAssertEqual(bridge.powerNotice, "Camera check paused because the phone is hot. Curve warnings stay on.")
        conditions = PowerConditions(thermal: DeviceThermal(ProcessInfo.ThermalState.fair))
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        XCTAssertTrue(camera.running)
        XCTAssertEqual(monitor.plan.hudMinIntervalSeconds, 1)
        XCTAssertNil(bridge.powerNotice)
    }

    func testActivityKitUpdatesAndEndsTheSameActivity() async throws {
        try XCTSkipUnless(ActivityAuthorizationInfo().areActivitiesEnabled, "ActivityKit is disabled on this simulator")
        DriveLiveActivity.begin(speaks: true)
        defer { DriveLiveActivity.end() }
        let waiting = try await activity(with: "Listening")
        var snapshot = DriveScreenSnapshot()
        snapshot.isPaused = true
        DriveLiveActivity.render(snapshot, speaks: true)
        let paused = try await activity(with: "Paused")
        XCTAssertEqual(waiting.id, paused.id)
        XCTAssertEqual(paused.content.state.detail, "Warnings paused.")
        DriveLiveActivity.end()
        for _ in 0..<30 {
            if Activity<DriveActivityAttributes>.activities.isEmpty { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Drive Live Activity was not removed after ending")
    }

    private func activity(with headline: String) async throws -> Activity<DriveActivityAttributes> {
        for _ in 0..<30 {
            if let activity = Activity<DriveActivityAttributes>.activities.first(where: { $0.content.state.headline == headline }) {
                return activity
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        return try XCTUnwrap(nil, "No Drive Live Activity with headline: \(headline)")
    }
}

private final class ScriptedLocationManager: CLLocationManager, @unchecked Sendable {
    func emit(north: Double, accuracy: Double = 5, age: TimeInterval = 0) {
        let coordinate = CLLocationCoordinate2D(latitude: 36.3 + north / 111_320, longitude: -94.2)
        let location = CLLocation(coordinate: coordinate, altitude: 0, horizontalAccuracy: accuracy,
                                  verticalAccuracy: 5, course: 0, courseAccuracy: 3, speed: 12,
                                  speedAccuracy: 0.5, timestamp: Date().addingTimeInterval(-age))
        delegate?.locationManager?(self, didUpdateLocations: [location])
    }
}

private final class PowerCamera: DashRunning {
    var onChange: ((DashReading) -> Void)?
    private(set) var running = false
    func start() { running = true }
    func stop() { running = false }
    func pause() { running = false }
    func noteMatchedSurface(_ surface: RoadSurface?) {}
}
