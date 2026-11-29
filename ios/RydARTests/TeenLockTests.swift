import XCTest
@testable import RydAR

final class TeenLockTests: XCTestCase {
    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func lock() throws -> TeenLock {
        let name = "rydar.teenlock.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return TeenLock(defaults: defaults)
    }

    func testTheLockIsOffUntilAParentSetsAPasscode() throws {
        let lock = try lock()
        XCTAssertFalse(lock.isOn)
        XCTAssertEqual(lock.availableModes(unlockedForThisTrip: false), [.adult, .under18])
        try lock.setPasscode("2468")
        XCTAssertTrue(lock.isOn)
    }

    func testWithTheLockOnOnlyTeenDriverIsOfferedUntilTheParentUnlocksOneTrip() throws {
        let lock = try lock()
        try lock.setPasscode("2468")
        XCTAssertEqual(lock.availableModes(unlockedForThisTrip: false), [.under18])
        XCTAssertEqual(lock.verify("2468"), .accepted)
        XCTAssertEqual(lock.availableModes(unlockedForThisTrip: true), [.adult, .under18])
    }

    func testATripCanAlwaysStartAndTheLockNeverRemovesTeenMode() {
        var rng = SplitMix(state: 20_270_103)
        for _ in 0..<500 {
            let lockOn = Bool.random(using: &rng)
            let unlocked = Bool.random(using: &rng)
            let modes = TeenLock.availableModes(lockOn: lockOn, unlockedForThisTrip: unlocked)
            XCTAssertTrue(modes.contains(.under18), "teen mode is always there")
            XCTAssertFalse(modes.isEmpty)
            if !lockOn { XCTAssertEqual(modes, [.adult, .under18]) }
            if lockOn && !unlocked { XCTAssertEqual(modes, [.under18]) }
        }
    }

    func testOnlyFourToSixDigitsAreAccepted() throws {
        let lock = try lock()
        for bad in ["", "123", "1234567", "12a4", "12 4", "١٢٣٤"] {
            XCTAssertThrowsError(try lock.setPasscode(bad), bad) { XCTAssertEqual($0 as? TeenLock.SetupError, .badPasscode) }
            XCTAssertFalse(lock.isOn)
        }
        for good in ["1234", "12345", "123456"] {
            XCTAssertNoThrow(try lock.setPasscode(good))
        }
    }

    func testThePasscodeIsNotStoredInTheClear() throws {
        let lock = try lock()
        try lock.setPasscode("2468")
        let stored = [TeenLock.saltKey, TeenLock.hashKey].compactMap { lock.defaults.string(forKey: $0) }
        XCTAssertEqual(stored.count, 2)
        XCTAssertFalse(stored.contains { $0.contains("2468") })
    }

    func testWrongPasscodesCountDownThenLockOutAndTheRightOneStillWorksAfterTheWait() throws {
        let lock = try lock()
        try lock.setPasscode("2468")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(lock.verify("0000", now: now), .wrong(attemptsLeft: 4))
        XCTAssertEqual(lock.verify("0001", now: now), .wrong(attemptsLeft: 3))
        XCTAssertEqual(lock.verify("0002", now: now), .wrong(attemptsLeft: 2))
        XCTAssertEqual(lock.verify("0003", now: now), .wrong(attemptsLeft: 1))
        guard case .lockedOut(let until) = lock.verify("0004", now: now) else { return XCTFail("fifth miss locks") }
        XCTAssertEqual(until.timeIntervalSince(now), 60, accuracy: 0.001)
        XCTAssertEqual(lock.verify("2468", now: now.addingTimeInterval(10)), .lockedOut(until: until), "even the right code waits")
        XCTAssertEqual(lock.verify("2468", now: until.addingTimeInterval(1)), .accepted)
        XCTAssertEqual(lock.verify("0000", now: until.addingTimeInterval(2)), .wrong(attemptsLeft: 4), "a good entry resets the count")
    }

    func testTurningTheLockOffRemovesEverythingItStored() throws {
        let lock = try lock()
        try lock.setPasscode("2468")
        _ = lock.verify("0000")
        lock.clear()
        XCTAssertFalse(lock.isOn)
        for key in [TeenLock.enabledKey, TeenLock.saltKey, TeenLock.hashKey, TeenLock.failuresKey, TeenLock.lockedUntilKey] {
            XCTAssertNil(lock.defaults.object(forKey: key), key)
        }
    }

    // MARK: Weekly summary

    func testTheWeekCountsTeenTripsOnlyAndNamesNoPlace() throws {
        let log = try PassLog(databaseURL: FileManager.default.temporaryDirectory.appendingPathComponent("teenweek-\(UUID().uuidString).sqlite"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func pass(_ id: String, speed: Double, low: Double) -> CompletedPass {
            CompletedPass(curveID: id, direction: "N", effectiveSpeedMPH: speed, vLoMPH: low, vHiMPH: low + 5, spoke: true,
                          hourBucket: 14, late: false, surfaceUsed: .paved, radiusBand: "150-300", lookAheadMeters: 200, contextKey: "k")
        }
        let teen = try log.startTrip(mode: .under18, at: now.addingTimeInterval(-86_400))
        try log.record(pass("007-2-3", speed: 40, low: 30), tripID: teen)
        try log.record(pass("007-2-4", speed: 20, low: 30), tripID: teen)
        let old = try log.startTrip(mode: .under18, at: now.addingTimeInterval(-9 * 86_400))
        try log.record(pass("007-2-5", speed: 50, low: 30), tripID: old)
        let adult = try log.startTrip(mode: .adult, at: now.addingTimeInterval(-3_600))
        try log.record(pass("007-2-6", speed: 50, low: 30), tripID: adult)
        let week = try log.teenWeek(now: now)
        XCTAssertEqual(week.trips, 1)
        XCTAssertEqual(week.curvesPassed, 2)
        XCTAssertEqual(week.overSuggestedSpeed, 1)
        let text = week.text(locale: Locale(identifier: "en_US"))
        XCTAssertTrue(text.contains("Trips: 1"))
        XCTAssertTrue(text.contains("Curves passed: 2"))
        XCTAssertTrue(text.contains("no places, roads, routes, or times"))
        XCTAssertFalse(text.contains("007-"), "no curve ids in what a teen shares")
    }

    func testAnEmptyWeekSaysSo() throws {
        let log = try PassLog(databaseURL: FileManager.default.temporaryDirectory.appendingPathComponent("teenweek-\(UUID().uuidString).sqlite"))
        let week = try log.teenWeek()
        XCTAssertEqual(week.trips, 0)
        XCTAssertEqual(week.curvesPassed, 0)
        XCTAssertTrue(week.text().contains("No teen-mode trips this week."))
    }
}
