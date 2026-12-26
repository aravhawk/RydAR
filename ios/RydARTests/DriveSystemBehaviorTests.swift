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

    func testPermissionMustBeAuthorizedAndPrecise() {
        XCTAssertFalse(tripLocationPermission(authorization: .notDetermined, accuracy: .fullAccuracy))
        XCTAssertFalse(tripLocationPermission(authorization: .denied, accuracy: .fullAccuracy))
        XCTAssertFalse(tripLocationPermission(authorization: .restricted, accuracy: .fullAccuracy))
        XCTAssertFalse(tripLocationPermission(authorization: .authorizedWhenInUse, accuracy: .reducedAccuracy))
        XCTAssertFalse(tripLocationPermission(authorization: .authorizedAlways, accuracy: .reducedAccuracy))
        XCTAssertTrue(tripLocationPermission(authorization: .authorizedWhenInUse, accuracy: .fullAccuracy))
        XCTAssertTrue(tripLocationPermission(authorization: .authorizedAlways, accuracy: .fullAccuracy))
    }

    func testFirstFixWatchdogAndCoarseFixesNeverStartWarnings() throws {
        let (engine, speech, _) = try makePlatformEngine()
        engine.coverageProvider = { nil }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try engine.beginTrip(driverMode: .under18, at: start, startSensors: false)
        defer { engine.endTrip() }
        XCTAssertEqual(engine.warningAvailability, .waitingForLocation)
        var coarse = PlatformFixtures.fix(speed: 12, at: start.addingTimeInterval(2))
        coarse.horizontalAccuracyMeters = 200
        engine.handle(fix: coarse, nearby: [], now: start.addingTimeInterval(2))
        XCTAssertEqual(engine.warningAvailability, .waitingForLocation)
        engine.tickNotices(at: start.addingTimeInterval(6))
        XCTAssertEqual(engine.warningAvailability, .initialFixUnavailable)
        XCTAssertTrue(speech.spoken.isEmpty)
        let good = PlatformFixtures.fix(speed: 12, at: start.addingTimeInterval(7))
        engine.handle(fix: good, nearby: [], now: start.addingTimeInterval(7))
        XCTAssertEqual(engine.warningAvailability, .on)
        XCTAssertTrue(speech.spoken.isEmpty)
        engine.pause()
        engine.resume(at: start.addingTimeInterval(8))
        XCTAssertEqual(engine.warningAvailability, .waitingForLocation)
        engine.tickNotices(at: start.addingTimeInterval(14))
        XCTAssertEqual(engine.warningAvailability, .initialFixUnavailable)
        XCTAssertTrue(speech.spoken.isEmpty)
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

    func testActivityDoesNotClaimAClearRoadWithoutAMatchableFix() {
        let now = Date()
        var coarse = PlatformFixtures.fix(speed: 12, at: now)
        coarse.horizontalAccuracyMeters = 200
        var noCourse = PlatformFixtures.fix(speed: 12, at: now)
        noCourse.courseDegrees = -1
        let denied = locationBanner(authorization: .denied, accuracy: .fullAccuracy)
        let reduced = locationBanner(authorization: .authorizedWhenInUse, accuracy: .reducedAccuracy)
        let fixes = [coarse, noCourse].map {
            DriveScreenSnapshot(
                gpsStatus: gpsStatusText(for: $0, now: now),
                measuredSpeedMPH: displayedSpeedMPH(for: $0, now: now)
            )
        }
        let permissions = [denied, reduced].map { DriveScreenSnapshot(gpsStatus: $0) }
        for snapshot in permissions + fixes {
            let card = DriveLiveActivity.content(snapshot, speaks: true)
            XCTAssertEqual(
                card,
                .init(headline: snapshot.gpsStatus, detail: "Warnings paused.", compact: "Paused", alerting: false)
            )
        }
        let ready = DriveScreenSnapshot(gpsStatus: "GPS ready", measuredSpeedMPH: 25, warningAvailability: .on)
        XCTAssertEqual(DriveLiveActivity.content(ready, speaks: true).headline, "No curve ahead")
    }

    func testLostFixDoesNotDisplayPreviousActivitySpeedOrDistance() {
        var snapshot = DriveScreenSnapshot()
        snapshot.measuredSpeedMPH = 45
        snapshot.distanceMeters = 300
        snapshot.advisoryNotice = "Old advisory"
        snapshot.advisoryWarning = true
        for availability in [WarningAvailability.gpsLost, .initialFixUnavailable] {
            snapshot.warningAvailability = availability
            let card = DriveLiveActivity.content(snapshot, speaks: true)
            XCTAssertEqual(card.compact, "Paused")
            XCTAssertEqual(card.headline, "Warnings paused.")
            XCTAssertEqual(card.detail, warningStatusLine(paused: false, availability: availability))
            XCTAssertFalse(card.alerting)
        }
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
