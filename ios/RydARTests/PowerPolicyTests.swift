import XCTest
@testable import RydAR

/// Gap E5. Pure logic, so these run on Linux in tools/replay as well as on the iOS simulator.
final class PowerPolicyTests: XCTestCase {
    func testNominalPhoneGetsTheFullPlan() {
        XCTAssertEqual(PowerPlan.plan(for: PowerConditions(thermal: .nominal, lowPowerMode: false)), .full)
    }

    func testHotOrLowPowerPhoneStopsTheCameraAndSaysWarningsStayOn() {
        for thermal in [DeviceThermal.serious, .critical] {
            let plan = PowerPlan.plan(for: PowerConditions(thermal: thermal, lowPowerMode: false))
            XCTAssertFalse(plan.cameraAllowed)
            XCTAssertTrue(plan.notice?.contains("Curve warnings stay on") == true)
        }
        let lowPower = PowerPlan.plan(for: PowerConditions(thermal: .nominal, lowPowerMode: true))
        XCTAssertFalse(lowPower.cameraAllowed)
        XCTAssertTrue(lowPower.notice?.contains("Low Power Mode") == true)
        let fair = PowerPlan.plan(for: PowerConditions(thermal: .fair, lowPowerMode: false))
        XCTAssertTrue(fair.cameraAllowed)
        XCTAssertNil(fair.notice)
    }

    func testMoreHeatNeverTurnsSomethingBackOn() {
        for lowPower in [false, true] {
            let plans = DeviceThermal.allCases.map { PowerPlan.plan(for: PowerConditions(thermal: $0, lowPowerMode: lowPower)) }
            for (cooler, hotter) in zip(plans, plans.dropFirst()) {
                XCTAssertTrue(!hotter.cameraAllowed || cooler.cameraAllowed)
                XCTAssertGreaterThanOrEqual(hotter.hudMinIntervalSeconds, cooler.hudMinIntervalSeconds)
            }
        }
    }

    func testRedrawGapIsShortEnoughToStayGlanceable() {
        for thermal in DeviceThermal.allCases {
            for lowPower in [false, true] {
                XCTAssertLessThanOrEqual(PowerPlan.plan(for: PowerConditions(thermal: thermal, lowPowerMode: lowPower)).hudMinIntervalSeconds, 2)
            }
        }
    }

    // MARK: HUD throttle

    func testAnUrgentOrChangedUpdateIsNeverHeldBack() {
        var generator = SeededRandom(seed: 16)
        for _ in 0..<300 {
            var throttle = HUDThrottle()
            var clock = Date(timeIntervalSince1970: 1_000)
            var previousKey: String?
            for _ in 0..<60 {
                clock.addTimeInterval(Double.random(in: 0.05...1.5, using: &generator))
                let key = "k\(Int.random(in: 0...3, using: &generator))"
                let urgent = Bool.random(using: &generator)
                let published = throttle.shouldPublish(now: clock, minInterval: 2, key: key, urgent: urgent)
                if urgent || key != previousKey { XCTAssertTrue(published) }
                previousKey = key
            }
        }
    }

    func testRoutineUpdatesAreSpacedByTheIntervalAndFullPowerNeverThrottles() {
        var throttle = HUDThrottle()
        var clock = Date(timeIntervalSince1970: 1_000)
        var published: [Date] = []
        for _ in 0..<40 {
            clock.addTimeInterval(0.25)
            if throttle.shouldPublish(now: clock, minInterval: 2, key: "same", urgent: false) { published.append(clock) }
        }
        XCTAssertGreaterThan(published.count, 1)
        for (earlier, later) in zip(published, published.dropFirst()) {
            XCTAssertGreaterThanOrEqual(later.timeIntervalSince(earlier), 2 - 1e-9)
        }
        var full = HUDThrottle()
        for index in 0..<40 {
            XCTAssertTrue(full.shouldPublish(now: Date(timeIntervalSince1970: Double(index) * 0.01), minInterval: PowerPlan.full.hudMinIntervalSeconds, key: "same", urgent: false))
        }
    }

    func testRoutineRedrawsResumeImmediatelyAfterClockMovesBackward() {
        var throttle = HUDThrottle()
        let start = Date(timeIntervalSince1970: 10_000)
        func publish(_ offset: TimeInterval) -> Bool {
            throttle.shouldPublish(now: start.addingTimeInterval(offset), minInterval: 2, key: "same", urgent: false)
        }
        XCTAssertTrue(publish(0))
        XCTAssertTrue(publish(-3600))
        XCTAssertFalse(publish(-3599))
        XCTAssertTrue(publish(-3598))
    }

    // MARK: Idle trip

    private func parked(_ seconds: Int, monitor: inout IdleTripMonitor, from start: Date) -> IdleTripMonitor.State {
        var state = IdleTripMonitor.State.active
        for second in 0...seconds {
            state = monitor.note(speedMps: -1, stationary: true, latitude: 36, longitude: -94, at: start.addingTimeInterval(Double(second)))
        }
        return state
    }

    func testAParkedTripSavesPowerAfterTenMinutesAndAsksAfterThirty() {
        let start = Date(timeIntervalSince1970: 5_000)
        var monitor = IdleTripMonitor()
        XCTAssertEqual(parked(599, monitor: &monitor, from: start), .active)
        monitor.reset()
        XCTAssertEqual(parked(600, monitor: &monitor, from: start), .saving)
        monitor.reset()
        XCTAssertEqual(parked(1799, monitor: &monitor, from: start), .saving)
        monitor.reset()
        XCTAssertEqual(parked(1800, monitor: &monitor, from: start), .askEnd)
    }

    func testOneFixThatShowsMovementEndsTheIdleStateAtOnce() {
        let start = Date(timeIntervalSince1970: 5_000)
        var monitor = IdleTripMonitor()
        XCTAssertEqual(parked(2_000, monitor: &monitor, from: start), .askEnd)
        let state = monitor.note(speedMps: 6, stationary: false, latitude: 36, longitude: -94, at: start.addingTimeInterval(2_001))
        XCTAssertEqual(state, .active)
        let again = monitor.note(speedMps: -1, stationary: true, latitude: 36, longitude: -94, at: start.addingTimeInterval(2_002))
        XCTAssertEqual(again, .active)
    }

    func testDriftingAwayFromTheStopEndsItWhateverTheFixSaysAboutSpeed() {
        let start = Date(timeIntervalSince1970: 5_000)
        var monitor = IdleTripMonitor()
        XCTAssertEqual(parked(900, monitor: &monitor, from: start), .saving)
        let moved = 36.0 + 100 / Geo.metersPerDegreeLatitude
        XCTAssertEqual(monitor.note(speedMps: -1, stationary: true, latitude: moved, longitude: -94, at: start.addingTimeInterval(901)), .active)
    }

    func testCreepingTrafficNeverCountsAsParked() {
        let start = Date(timeIntervalSince1970: 5_000)
        var monitor = IdleTripMonitor()
        for second in 0..<3_000 {
            let speed = second % 40 == 0 ? 0.8 : -1
            let state = monitor.note(speedMps: speed, stationary: true, latitude: 36, longitude: -94, at: start.addingTimeInterval(Double(second)))
            XCTAssertEqual(state, .active)
        }
    }

    /// Reference check: the monitor may leave .active only if every fix in the last ten minutes was still and near the start.
    func testIdleNeverStartsWhileAnyRecentFixShowsMovement() {
        var generator = SeededRandom(seed: 1616)
        for _ in 0..<200 {
            var monitor = IdleTripMonitor()
            var history: [(time: Double, still: Bool)] = []
            var clock = 0.0
            for _ in 0..<900 {
                clock += Double.random(in: 0.5...2, using: &generator)
                let moving = Int.random(in: 0..<400, using: &generator) == 0
                let speed = moving ? Double.random(in: 1...30, using: &generator) : -1
                let state = monitor.note(speedMps: speed, stationary: true, latitude: 36, longitude: -94, at: Date(timeIntervalSince1970: clock))
                history.append((clock, !moving))
                guard state != .active else { continue }
                let window = history.filter { clock - $0.time <= IdleTripMonitor.savingAfter }
                XCTAssertTrue(window.allSatisfy(\.still), "idle began with a moving fix inside the window")
                if moving { XCTAssertEqual(state, .active) }
            }
        }
    }

    // MARK: Motion rate

    func testHalvingTheMotionRateKeepsTheBrakingWindowTheSameLength() {
        XCTAssertEqual(MotionSampling.intervalSeconds, 0.02)
        XCTAssertEqual(MotionSampling.windowCapacity, 5)
        XCTAssertEqual(Double(MotionSampling.windowCapacity) * MotionSampling.intervalSeconds, 0.01 * 10, accuracy: 1e-12)
    }

    /// Braking is decided from the mean horizontal g over the last 0.1 s. Subsampling a 100 Hz signal to 50 Hz must
    /// give the same decision unless the signal sits right on the threshold.
    func testBrakingDecisionDoesNotChangeAtFiftyHertz() {
        var generator = SeededRandom(seed: 5050)
        for _ in 0..<2_000 {
            let level = Double.random(in: 0...0.35, using: &generator)
            guard abs(level - DriveRules.brakingGs) > 0.02 else { continue }
            let signal = (0..<10).map { _ in max(0, level + Double.random(in: -0.008...0.008, using: &generator)) }
            let at100 = signal.reduce(0, +) / Double(signal.count)
            let subsampled = stride(from: 0, to: signal.count, by: 2).map { signal[$0] }
            let at50 = subsampled.reduce(0, +) / Double(subsampled.count)
            XCTAssertEqual(at100 >= DriveRules.brakingGs, at50 >= DriveRules.brakingGs)
        }
    }

    // MARK: Engine

    func testIdleStatesAreReportedAndNothingElseAboutTheTripChanges() throws {
        let (engine, _, _) = try makePlatformEngine()
        var states: [IdleTripMonitor.State] = []
        engine.onIdleChange = { states.append($0) }
        try engine.beginTrip(driverMode: .adult, startSensors: false)
        let start = PlatformFixtures.date(hour: 14)
        for second in 0...1_900 {
            let when = start.addingTimeInterval(Double(second))
            engine.handle(fix: PlatformFixtures.parkedFix(at: when), nearby: [], now: when)
        }
        XCTAssertEqual(states, [.saving, .askEnd])
        XCTAssertFalse(engine.snapshot.paused)
        XCTAssertNotNil(engine.snapshot.tripID)
        let when = start.addingTimeInterval(1_901)
        engine.handle(fix: PlatformFixtures.fix(speed: 15, at: when), nearby: [], now: when)
        XCTAssertEqual(states, [.saving, .askEnd, .active])
        XCTAssertEqual(engine.idleState, .active)
    }

    private func spokenWhileDriving(idleSeconds: Int) throws -> [(index: Int, line: String)] {
        let (engine, speech, _) = try makePlatformEngine()
        try engine.beginTrip(driverMode: .adult, startSensors: false)
        let start = PlatformFixtures.date(hour: 14)
        for second in 0..<idleSeconds {
            let when = start.addingTimeInterval(Double(second))
            engine.handle(fix: PlatformFixtures.parkedFix(at: when), nearby: [], now: when)
        }
        let curve = PlatformFixtures.curve(id: "tight", north: 300, radius: 100)
        var result: [(Int, String)] = []
        var seen = 0
        for index in 0..<24 {
            let when = start.addingTimeInterval(Double(idleSeconds + index))
            engine.handle(fix: PlatformFixtures.fix(north: Double(index) * 20, speed: 20, at: when), nearby: [curve], now: when)
            while seen < speech.spoken.count {
                result.append((index, speech.spoken[seen]))
                seen += 1
            }
        }
        return result.map { (index: $0.0, line: $0.1) }
    }

    /// The idle saver is a power feature. A warning after a long stop is spoken at the same fix with the same words.
    func testAWarningAfterALongStopMatchesAWarningOnATripThatNeverStopped() throws {
        let direct = try spokenWhileDriving(idleSeconds: 0)
        let afterStop = try spokenWhileDriving(idleSeconds: 2_000)
        XCTAssertFalse(direct.isEmpty)
        XCTAssertEqual(direct.map(\.index), afterStop.map(\.index))
        XCTAssertEqual(direct.map(\.line), afterStop.map(\.line))
    }
}
