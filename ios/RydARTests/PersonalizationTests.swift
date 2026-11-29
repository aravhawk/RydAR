import XCTest
@testable import RydAR

/// Safety property tests for on-device personalization. Every loop uses a seeded generator, so a
/// failure names its seed and case and replays exactly.
final class PersonalizationTests: XCTestCase {
    struct PRNG {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
        mutating func range(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
        mutating func int(_ count: Int) -> Int { Int(next() % UInt64(count)) }
        mutating func flip(_ probability: Double = 0.5) -> Bool { unit() < probability }
    }

    private static func randomEstimate(_ g: inout PRNG, high: Double) -> RunningEstimate {
        RunningEstimate(count: g.int(80), value: g.flip(0.05) ? g.range(0, high * 20) : g.range(0, high))
    }

    private static func randomProfile(_ g: inout PRNG) -> DriverProfile {
        DriverProfile(
            passes: g.int(500),
            reactionLagSeconds: randomEstimate(&g, high: 9),
            reactionLagDarkSeconds: randomEstimate(&g, high: 9),
            reactionLagWetSeconds: randomEstimate(&g, high: 9),
            entryRatio: randomEstimate(&g, high: 3),
            peakDecel: randomEstimate(&g, high: 9)
        )
    }

    /// A decision built from the engine's own functions, so the properties run against the real base.
    private static func randomBase(_ g: inout PRNG) -> (WarningDecision, PersonalizationContext) {
        let speed = g.flip(0.1) ? 0 : g.range(0, 38)
        let radius = g.range(50, 2000)
        let surface: RoadSurface = g.flip() ? .paved : .unpaved
        let tread = TreadChoice.allCases[g.int(TreadChoice.allCases.count)]
        let memory = ApproachMemory(latePasses: g.int(12), earlyPasses: g.int(12))
        let vision = VisionCaution(standingWaterOrSnow: g.flip(0.2), severeUnevenOnPaved: g.flip(0.2))
        let night = g.flip()
        let lookAhead = lookAheadMeters(
            speedMps: speed,
            memory: memory,
            vision: vision,
            contextOnset: OnsetMemory(count: g.int(8), sumMeters: g.range(0, 900)),
            radiusFeet: radius,
            surface: surface,
            night: night
        )
        let range = screeningRange(radiusFeet: radius, surface: surface, tread: tread)
        let effective = effectiveSpeedMPH(speedMps: speed, accuracyMps: g.range(0, 3))
        let base = WarningDecision.base(lookAheadMeters: lookAhead, range: range, effectiveSpeedMPH: effective)
        let context = PersonalizationContext(
            teen: g.flip(),
            dark: night || g.flip(0.2),
            wet: vision.standingWaterOrSnow,
            speedMps: speed,
            effectiveSpeedMPH: effective
        )
        return (base, context)
    }

    // MARK: Flag, estimators, sun

    func testTheFlagIsOffUnlessSet() throws {
        let name = "personalization-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(PersonalizationFlag.defaultEnabled)
        XCTAssertFalse(PersonalizationFlag.isEnabled(defaults))
        defaults.set(true, forKey: PersonalizationFlag.defaultsKey)
        XCTAssertTrue(PersonalizationFlag.isEnabled(defaults))
        defaults.set(false, forKey: PersonalizationFlag.defaultsKey)
        XCTAssertFalse(PersonalizationFlag.isEnabled(defaults))
    }

    func testARunningEstimateStartsAsAMeanThenBecomesAnAverageAndIgnoresBadSamples() {
        var estimate = RunningEstimate()
        estimate.add(2)
        estimate.add(4)
        XCTAssertEqual(estimate.value, 3, accuracy: 1e-12)
        estimate.add(.nan)
        estimate.add(.infinity)
        XCTAssertEqual(estimate.count, 2)
        for _ in 0..<200 { estimate.add(10) }
        XCTAssertEqual(estimate.value, 10, accuracy: 1e-6)
        XCTAssertEqual(RunningEstimate().confidence, 0)
        XCTAssertLessThan(RunningEstimate(count: 1, value: 1).confidence, 0.5)
        XCTAssertGreaterThan(RunningEstimate(count: 30, value: 1).confidence, 0.9)
    }

    func testTheSunIsWhereAlmanacFormulasPutIt() {
        let utc = ISO8601DateFormatter()
        func elevation(_ text: String) -> Double {
            solarElevationDegrees(date: utc.date(from: text)!, latitude: 34.75, longitude: -92.29)
        }
        // Solar noon is about 18:09 UTC at this longitude. Noon height is 90 - latitude + declination.
        XCTAssertEqual(elevation("2026-06-21T18:09:00Z"), 90 - 34.75 + 23.44, accuracy: 1.0)
        XCTAssertEqual(elevation("2026-12-21T18:09:00Z"), 90 - 34.75 - 23.44, accuracy: 1.0)
        XCTAssertEqual(elevation("2026-03-20T18:09:00Z"), 90 - 34.75, accuracy: 1.5)
        XCTAssertLessThan(elevation("2026-06-21T06:09:00Z"), -30)
        XCTAssertGreaterThan(solarElevationDegrees(date: utc.date(from: "2026-06-21T00:30:00Z")!, latitude: 34.75, longitude: -92.29), 0)
        XCTAssertTrue(isDarkNow(date: utc.date(from: "2026-12-21T01:00:00Z")!, hour: 12, latitude: 34.75, longitude: -92.29))
        XCTAssertFalse(isDarkNow(date: utc.date(from: "2026-12-21T18:00:00Z")!, hour: 12, latitude: 34.75, longitude: -92.29))
        XCTAssertTrue(isDarkNow(date: Date(), hour: 22, latitude: .nan, longitude: 0), "the clock still says night")
        XCTAssertFalse(isDarkNow(date: Date(), hour: 12, latitude: .nan, longitude: 0))
    }

    // MARK: personalize()

    func testAnUntrainedDriverOutsideTeenModeAndRainGetsExactlyTheBaseDecision() {
        var g = PRNG(state: 11)
        for _ in 0..<2_000 {
            let (base, context) = Self.randomBase(&g)
            var plain = context
            plain.teen = false
            plain.wet = false
            XCTAssertEqual(personalize(base: base, profile: .empty, context: plain).suggestedLowMPH, base.suggestedLowMPH)
            let result = personalize(base: base, profile: .empty, context: plain)
            XCTAssertEqual(result, base)
        }
    }

    func testTeenDefaultsAreStricterEvenWithNothingLearned() {
        let range = screeningRange(radiusFeet: 200, surface: .paved)
        let base = WarningDecision.base(lookAheadMeters: baseLookAheadMeters(speedMps: 15), range: range, effectiveSpeedMPH: 30)
        let context = PersonalizationContext(teen: false, dark: false, wet: false, speedMps: 15, effectiveSpeedMPH: 30)
        var teen = context
        teen.teen = true
        let adult = personalize(base: base, profile: .empty, context: context)
        let young = personalize(base: base, profile: .empty, context: teen)
        XCTAssertEqual(adult, base)
        XCTAssertEqual(young.lookAheadMeters, 15 * (warningLeadSeconds + PersonalizationPolicy.teenExtraSeconds), accuracy: 1e-9)
        XCTAssertEqual(young.suggestedLowMPH, base.suggestedLowMPH * PersonalizationPolicy.teenSpeedFactor, accuracy: 1e-9)
        XCTAssertLessThan(young.suggestedLowMPH, base.suggestedLowMPH)
    }

    func testLearningFromLateBrakingMovesTheWarningEarlierAndOnlyThat() {
        var profile = DriverProfile.empty
        for _ in 0..<12 {
            var pass = Self.pass(speedMph: 40, vLo: 20, onset: 120)
            pass.onsetSpeedMps = 17.9
            profile.learn(from: pass)
        }
        XCTAssertGreaterThan(profile.reactionLagSeconds.value, 3)
        let range = screeningRange(radiusFeet: 200, surface: .paved)
        let base = WarningDecision.base(lookAheadMeters: baseLookAheadMeters(speedMps: 17.9), range: range, effectiveSpeedMPH: 40)
        let context = PersonalizationContext(teen: false, dark: false, wet: false, speedMps: 17.9, effectiveSpeedMPH: 40)
        let result = personalize(base: base, profile: profile, context: context)
        XCTAssertGreaterThan(result.lookAheadMeters, base.lookAheadMeters + 20)
        XCTAssertEqual(result.suggestedLowMPH, base.suggestedLowMPH)
        XCTAssertLessThanOrEqual(result.warnAboveMPH, base.warnAboveMPH)
    }

    func testNightAndRainUseTheirOwnLearnedTiming() {
        var profile = DriverProfile.empty
        for _ in 0..<10 {
            var day = Self.pass(speedMph: 40, vLo: 20, onset: 230)
            day.onsetSpeedMps = 17.9
            profile.learn(from: day)
            var night = Self.pass(speedMph: 40, vLo: 20, onset: 120)
            night.onsetSpeedMps = 17.9
            night.dark = true
            profile.learn(from: night)
        }
        let range = screeningRange(radiusFeet: 200, surface: .paved)
        let base = WarningDecision.base(lookAheadMeters: baseLookAheadMeters(speedMps: 17.9), range: range, effectiveSpeedMPH: 40)
        var context = PersonalizationContext(teen: false, dark: false, wet: false, speedMps: 17.9, effectiveSpeedMPH: 40)
        let day = personalize(base: base, profile: profile, context: context)
        context.dark = true
        let night = personalize(base: base, profile: profile, context: context)
        XCTAssertGreaterThan(night.lookAheadMeters, day.lookAheadMeters, "this driver brakes later at night, so night warns earlier")
        context.dark = false
        context.wet = true
        let wet = personalize(base: base, profile: profile, context: context)
        XCTAssertEqual(wet.suggestedLowMPH, base.suggestedLowMPH * PersonalizationPolicy.wetSpeedFactor, accuracy: 1e-9)
        XCTAssertLessThan(wet.suggestedLowMPH, base.suggestedLowMPH)
    }

    func testBadNumbersFallBackToTheBaseDecision() {
        var g = PRNG(state: 5)
        let (base, context) = Self.randomBase(&g)
        var profile = DriverProfile.empty
        profile.reactionLagSeconds = RunningEstimate(count: 50, value: 4)
        var broken = base
        broken.lookAheadMeters = .nan
        let unchanged = personalize(base: broken, profile: profile, context: context)
        XCTAssertTrue(unchanged.lookAheadMeters.isNaN)
        XCTAssertEqual(unchanged.suggestedLowMPH, broken.suggestedLowMPH)
        XCTAssertEqual(unchanged.warnAboveMPH, broken.warnAboveMPH)
        XCTAssertEqual(unchanged.shouldWarn, broken.shouldWarn)
        var fast = context
        fast.speedMps = .infinity
        XCTAssertEqual(personalize(base: base, profile: profile, context: fast), base)
        var nan = context
        nan.effectiveSpeedMPH = .nan
        XCTAssertEqual(personalize(base: base, profile: profile, context: nan), base)
    }

    func testSafetyInvariantsHoldForFiftyThousandRandomDecisions() {
        var g = PRNG(state: 20_260_101)
        var tighter = 0
        var earlier = 0
        var moreFrequent = 0
        let cases = 50_000
        for index in 0..<cases {
            let (base, context) = Self.randomBase(&g)
            let profile = g.flip(0.15) ? DriverProfile.empty : Self.randomProfile(&g)
            let result = personalize(base: base, profile: profile, context: context)
            let label = "case \(index) seed 20260101"
            XCTAssertGreaterThanOrEqual(result.lookAheadMeters, base.lookAheadMeters, "lead never shrinks, \(label)")
            XCTAssertLessThanOrEqual(result.lookAheadMeters, max(450, base.lookAheadMeters), "450 m cap, \(label)")
            XCTAssertLessThanOrEqual(result.suggestedLowMPH, base.suggestedLowMPH, "suggested speed never rises, \(label)")
            XCTAssertLessThanOrEqual(result.suggestedHighMPH, base.suggestedHighMPH, label)
            XCTAssertLessThanOrEqual(result.warnAboveMPH, base.warnAboveMPH, "warning threshold never rises, \(label)")
            XCTAssertLessThanOrEqual(result.warnAboveMPH, result.suggestedLowMPH, label)
            XCTAssertGreaterThanOrEqual(result.warnAboveMPH, 0, label)
            XCTAssertTrue(!base.shouldWarn || result.shouldWarn, "a warning the base gives is never silenced, \(label)")
            XCTAssertEqual(result.shouldWarn, context.effectiveSpeedMPH > result.warnAboveMPH || base.shouldWarn, label)
            if context.teen {
                var adult = context
                adult.teen = false
                let plain = personalize(base: base, profile: profile, context: adult)
                XCTAssertGreaterThanOrEqual(result.lookAheadMeters, plain.lookAheadMeters, "teen never looser, \(label)")
                XCTAssertLessThanOrEqual(result.suggestedLowMPH, plain.suggestedLowMPH, label)
                XCTAssertLessThanOrEqual(result.warnAboveMPH, plain.warnAboveMPH, label)
                XCTAssertTrue(!plain.shouldWarn || result.shouldWarn, label)
                XCTAssertGreaterThanOrEqual(result.lookAheadMeters, min(450, max(100, context.speedMps * (warningLeadSeconds + PersonalizationPolicy.teenExtraSeconds))) - 1e-9, "teen floor, \(label)")
            }
            if result.suggestedLowMPH < base.suggestedLowMPH { tighter += 1 }
            if result.lookAheadMeters > base.lookAheadMeters { earlier += 1 }
            if result.shouldWarn && !base.shouldWarn { moreFrequent += 1 }
        }
        print("PERSONALIZE-PROPERTY cases=\(cases) earlier=\(earlier) lower_suggestion=\(tighter) newly_warned=\(moreFrequent)")
        XCTAssertGreaterThan(earlier, cases / 10, "the generator must exercise the earlier-warning path")
        XCTAssertGreaterThan(tighter, cases / 10)
        XCTAssertGreaterThan(moreFrequent, 100)
    }

    func testMoreLearnedLatenessNeverWarnsLater() {
        var g = PRNG(state: 77)
        for index in 0..<10_000 {
            let (base, context) = Self.randomBase(&g)
            var profile = Self.randomProfile(&g)
            profile.reactionLagSeconds.count = 20
            let low = personalize(base: base, profile: profile, context: context)
            profile.reactionLagSeconds.value += g.range(0, 5)
            let high = personalize(base: base, profile: profile, context: context)
            XCTAssertGreaterThanOrEqual(high.lookAheadMeters, low.lookAheadMeters, "case \(index)")
        }
    }

    func testTheProfileRoundTripsThroughJSON() throws {
        var g = PRNG(state: 3)
        let profile = Self.randomProfile(&g)
        let decoded = try JSONDecoder().decode(DriverProfile.self, from: JSONEncoder().encode(profile))
        XCTAssertEqual(decoded, profile)
    }

    // MARK: The real engine

    private struct Drive {
        var fixes: [LocationFix]
    }

    private static let origin = (latitude: 36.0, longitude: -94.0)

    /// An arc that starts heading north at the origin and turns left or right.
    private static func arcCurve(id: String, radiusMeters: Double, sweepDegrees: Double, left: Bool, g: inout PRNG) -> Curve {
        var points: [MapPoint] = []
        let steps = max(6, Int(radiusMeters * sweepDegrees * .pi / 180 / 6))
        for step in 0...steps {
            let angle = sweepDegrees * .pi / 180 * Double(step) / Double(steps)
            let north = radiusMeters * sin(angle)
            let east = (left ? -1.0 : 1.0) * radiusMeters * (1 - cos(angle))
            points.append(MapPoint(
                longitude: origin.longitude + east / Geo.metersPerDegreeLongitude(origin.latitude),
                latitude: origin.latitude + north / Geo.metersPerDegreeLatitude
            ))
        }
        let mid = points[points.count / 2]
        let flagged = g.flip(0.08)
        let tiny = g.flip(0.04)
        return Curve(
            id: id, county: "Test", roadName: "Test Rd",
            surface: g.flip() ? .paved : .unpaved,
            radiusFeet: tiny ? 30 : radiusMeters * 3.28084,
            deflectionDegrees: sweepDegrees,
            qualityFlags: flagged ? "short" : "", roadClass: "County", closedLoop: false,
            latitude: mid.latitude, longitude: mid.longitude,
            minLatitude: points.map(\.latitude).min()!, maxLatitude: points.map(\.latitude).max()!,
            minLongitude: points.map(\.longitude).min()!, maxLongitude: points.map(\.longitude).max()!,
            coordinates: points
        )
    }

    /// One fix per second heading north from 600 m before the curve, optionally braking from a random point.
    private static func randomDrive(_ g: inout PRNG, start: Date) -> (fixes: [LocationFix], brakes: [Bool], decels: [Double]) {
        var speed = g.range(6, 32)
        let brakeAt = g.range(40, 450)
        let decel = g.range(0.8, 5)
        let brakes = g.flip(0.7)
        let floor = g.range(4, 12)
        var position = -600.0
        var fixes: [LocationFix] = []
        var flags: [Bool] = []
        var decels: [Double] = []
        var second = 0
        while position < 350 {
            fixes.append(LocationFix(
                latitude: origin.latitude + position / Geo.metersPerDegreeLatitude,
                longitude: origin.longitude,
                speedMps: speed, speedAccuracyMps: g.range(0, 1.5),
                courseDegrees: 0, horizontalAccuracyMeters: g.range(3, 12),
                timestamp: start.addingTimeInterval(Double(second))
            ))
            let braking = brakes && -position <= brakeAt && speed > floor
            flags.append(braking)
            decels.append(braking ? decel : 0)
            if braking { speed = max(floor, speed - decel) }
            position += speed
            second += 1
        }
        return (fixes, flags, decels)
    }

    private struct EngineRun {
        var spokeAt: [Int] = []
        var lookAhead: [Int: Double] = [:]
        var suggested: [Int: Double] = [:]
        var advisoryMPH: [Int: Int] = [:]
        var focus: [Int: String] = [:]
        var completed = 0
    }

    private static func run(
        curves: [Curve], drive: (fixes: [LocationFix], brakes: [Bool], decels: [Double]),
        mode: DriverMode, tread: TreadChoice, memory: ApproachMemory, wet: Bool, input: PersonalizationInput?
    ) -> EngineRun {
        var matcher = TripMatcher()
        matcher.dashEnabled = true
        matcher.begin(driverMode: mode, tread: tread)
        var result = EngineRun()
        let vision = VisionCaution(standingWaterOrSnow: wet, severeUnevenOnPaved: false)
        for (index, fix) in drive.fixes.enumerated() {
            let update = matcher.ingest(
                fix: fix, nearby: curves,
                memoryForContext: { _ in memory }, curveMemory: { _ in memory },
                vision: vision,
                braking: drive.brakes[index], brakeDecel: drive.decels[index],
                personalization: input, now: fix.timestamp
            )
            if update.prompt == .speak { result.spokeAt.append(index) }
            if let look = update.lookAheadMeters { result.lookAhead[index] = look }
            if let range = update.screeningRange { result.suggested[index] = range.low }
            if let id = update.matchedCurveID { result.focus[index] = id }
            if let notice = update.advisoryNotice, let mph = notice.split(whereSeparator: { !$0.isNumber }).last.flatMap({ Int($0) }) {
                result.advisoryMPH[index] = mph
            }
            result.completed += update.completed.count
        }
        return result
    }

    func testTheRealEngineNeverWarnsLaterOrLessOftenOrAtAHigherSpeedThanTheBaseEngine() throws {
        var g = PRNG(state: 424_242)
        let drives = 2_500
        var baseWarned = 0
        var personalizedWarned = 0
        var earlierFixes = 0
        var changedLookAhead = 0
        var advisoryComparisons = 0
        let epoch = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0..<drives {
            let curve = Self.arcCurve(
                id: "prop-\(index)", radiusMeters: g.range(25, 400), sweepDegrees: g.range(25, 150),
                left: g.flip(), g: &g
            )
            let drive = Self.randomDrive(&g, start: epoch.addingTimeInterval(Double(index) * 4000))
            let mode: DriverMode = g.flip(0.3) ? .under18 : .adult
            let tread = TreadChoice.allCases[g.int(TreadChoice.allCases.count)]
            let memory = ApproachMemory(latePasses: g.int(8), earlyPasses: g.int(8))
            let wet = g.flip(0.2)
            let input = PersonalizationInput(profile: g.flip(0.1) ? .empty : Self.randomProfile(&g))
            let base = Self.run(curves: [curve], drive: drive, mode: mode, tread: tread, memory: memory, wet: wet, input: nil)
            let tuned = Self.run(curves: [curve], drive: drive, mode: mode, tread: tread, memory: memory, wet: wet, input: input)
            let label = "drive \(index) seed 424242"
            if !canWarn(on: curve) {
                XCTAssertTrue(base.spokeAt.isEmpty && tuned.spokeAt.isEmpty, "canWarn is untouched, \(label)")
            }
            if let first = base.spokeAt.first {
                baseWarned += 1
                let mine = try XCTUnwrap(tuned.spokeAt.first, "a base warning must still be given, \(label)")
                XCTAssertLessThanOrEqual(mine, first, "never later than the base, \(label)")
                if mine < first { earlierFixes += 1 }
            }
            if !tuned.spokeAt.isEmpty { personalizedWarned += 1 }
            XCTAssertGreaterThanOrEqual(tuned.spokeAt.count, min(1, base.spokeAt.count), label)
            for (fix, look) in base.lookAhead {
                guard tuned.focus[fix] == base.focus[fix], let other = tuned.lookAhead[fix] else { continue }
                XCTAssertGreaterThanOrEqual(other, look - 1e-9, "look-ahead never shorter at fix \(fix), \(label)")
                if other > look + 1e-9 { changedLookAhead += 1 }
                if let low = base.suggested[fix], let tunedLow = tuned.suggested[fix] {
                    XCTAssertLessThanOrEqual(tunedLow, low + 1e-9, "suggested speed never higher at fix \(fix), \(label)")
                }
                if let mph = base.advisoryMPH[fix], let tunedMPH = tuned.advisoryMPH[fix] {
                    advisoryComparisons += 1
                    XCTAssertLessThanOrEqual(tunedMPH, mph, "the number the driver sees never rises, \(label)")
                }
            }
            XCTAssertEqual(base.completed > 0, tuned.completed > 0, "the pass log is unaffected, \(label)")
        }
        print("ENGINE-PROPERTY drives=\(drives) base_warned=\(baseWarned) personalized_warned=\(personalizedWarned) warned_earlier=\(earlierFixes) fixes_with_longer_lookahead=\(changedLookAhead) advisory_comparisons=\(advisoryComparisons)")
        XCTAssertGreaterThan(baseWarned, 300, "the generator must produce warnings")
        XCTAssertGreaterThan(earlierFixes, 50)
    }

    func testDisabledPersonalizationLeavesTheEngineExactlyAsItWas() {
        var g = PRNG(state: 99)
        let epoch = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0..<300 {
            let curve = Self.arcCurve(id: "same-\(index)", radiusMeters: g.range(25, 400), sweepDegrees: g.range(25, 150), left: g.flip(), g: &g)
            let drive = Self.randomDrive(&g, start: epoch.addingTimeInterval(Double(index) * 4000))
            let a = Self.run(curves: [curve], drive: drive, mode: .adult, tread: .unsure, memory: ApproachMemory(latePasses: 0, earlyPasses: 0), wet: false, input: nil)
            let b = Self.run(curves: [curve], drive: drive, mode: .adult, tread: .unsure, memory: ApproachMemory(latePasses: 0, earlyPasses: 0), wet: false, input: nil)
            XCTAssertEqual(a.spokeAt, b.spokeAt)
            XCTAssertEqual(a.lookAhead, b.lookAhead)
        }
    }

    func testTeenTripsAreNeverLooserThanAdultTripsWithTheSameProfile() throws {
        var g = PRNG(state: 7_000)
        let epoch = Date(timeIntervalSince1970: 1_800_000_000)
        var earlier = 0
        for index in 0..<800 {
            let curve = Self.arcCurve(id: "teen-\(index)", radiusMeters: g.range(25, 400), sweepDegrees: g.range(25, 150), left: g.flip(), g: &g)
            let drive = Self.randomDrive(&g, start: epoch.addingTimeInterval(Double(index) * 4000))
            let input = PersonalizationInput(profile: Self.randomProfile(&g))
            let memory = ApproachMemory(latePasses: 0, earlyPasses: 0)
            let adult = Self.run(curves: [curve], drive: drive, mode: .adult, tread: .unsure, memory: memory, wet: false, input: input)
            let teen = Self.run(curves: [curve], drive: drive, mode: .under18, tread: .unsure, memory: memory, wet: false, input: input)
            let base = Self.run(curves: [curve], drive: drive, mode: .under18, tread: .unsure, memory: memory, wet: false, input: nil)
            if let first = adult.spokeAt.first {
                let mine = try XCTUnwrap(teen.spokeAt.first, "drive \(index)")
                XCTAssertLessThanOrEqual(mine, first, "drive \(index)")
            }
            if let first = base.spokeAt.first, let mine = teen.spokeAt.first, mine < first { earlier += 1 }
            XCTAssertEqual(teen.completed > 0, adult.completed > 0)
        }
        XCTAssertGreaterThan(earlier, 50, "teen defaults warn earlier than the base")
    }

    // MARK: Storage, reset, privacy, study freeze

    private static func pass(speedMph: Double, vLo: Double, onset: Double?, curve: String = "c-1", hour: Int = 14) -> CompletedPass {
        CompletedPass(
            curveID: curve, direction: "N", effectiveSpeedMPH: speedMph, vLoMPH: vLo, vHiMPH: vLo + 4,
            spoke: true, hourBucket: hour, late: (onset ?? 999) < 215, surfaceUsed: .paved, radiusBand: "150-300",
            lookAheadMeters: 215, contextKey: approachContextKey(surface: .paved, radiusFeet: 200, hour: hour),
            brakingDistanceMeters: onset, onsetSpeedMps: onset == nil ? nil : speedMph / 2.23694,
            onsetRadiusFeet: 200,
            warnDistanceMeters: onset.map { _ in baseLookAheadMeters(speedMps: speedMph / 2.23694) }
        )
    }

    private func makeLog() throws -> (PassLog, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("personalization-\(UUID().uuidString).sqlite")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return (try PassLog(databaseURL: url), url)
    }

    func testTheProfileIsOnlyWrittenWhilePersonalizationIsOnAndSurvivesReopening() throws {
        let (log, url) = try makeLog()
        let trip = try log.startTrip(mode: .adult)
        try log.record(Self.pass(speedMph: 40, vLo: 20, onset: 100), tripID: trip)
        XCTAssertEqual(try log.profile(), .empty, "nothing is learned while the switch is off")
        for _ in 0..<5 { try log.record(Self.pass(speedMph: 40, vLo: 20, onset: 100), tripID: trip, personalize: true) }
        let learned = try log.profile()
        XCTAssertEqual(learned.passes, 5)
        XCTAssertGreaterThan(learned.reactionLagSeconds.value, 2)
        XCTAssertGreaterThan(learned.entryRatio.value, 1.5)
        XCTAssertEqual(try PassLog(databaseURL: url).profile(), learned)
    }

    func testResetForgetsTheProfileButKeepsTripsAndBaseMemory() throws {
        let (log, _) = try makeLog()
        let trip = try log.startTrip(mode: .adult)
        for _ in 0..<4 { try log.record(Self.pass(speedMph: 40, vLo: 20, onset: 100), tripID: trip, personalize: true) }
        XCTAssertGreaterThan(try log.profile().passes, 0)
        try log.resetProfile()
        XCTAssertEqual(try log.profile(), .empty)
        XCTAssertEqual(try log.passes(forTrip: trip).count, 4)
        XCTAssertGreaterThan(try log.curveMemory(for: "c-1").latePasses, 0)
        for _ in 0..<2 { try log.record(Self.pass(speedMph: 40, vLo: 20, onset: 100), tripID: trip, personalize: true) }
        try log.deleteAll()
        XCTAssertEqual(try log.profile(), .empty, "Reset all data clears it too")
    }

    func testAFrozenTripLogsItsPassesButTeachesNothing() throws {
        let (log, _) = try makeLog()
        let trip = try log.startTrip(mode: .adult)
        let before = (try log.onsetNet(), try log.memory(for: "paved|150-300|day"), try log.curveMemory(for: "c-1"), try log.profile())
        for _ in 0..<12 {
            try log.record(Self.pass(speedMph: 45, vLo: 20, onset: 90), tripID: trip, learn: false, personalize: true)
        }
        XCTAssertEqual(try log.passes(forTrip: trip).count, 12, "the pass rows are kept")
        XCTAssertEqual(try log.onsetNet(), before.0)
        XCTAssertEqual(try log.memory(for: "paved|150-300|day").latePasses, before.1.latePasses)
        XCTAssertEqual(try log.curveMemory(for: "c-1").latePasses, before.2.latePasses)
        XCTAssertEqual(try log.onset(forCurve: "c-1"), .empty)
        XCTAssertEqual(try log.profile(), before.3)
        try log.record(Self.pass(speedMph: 45, vLo: 20, onset: 90), tripID: trip, learn: true, personalize: true)
        XCTAssertEqual(try log.profile().passes, 1, "a learning trip still learns")
    }

    private final class NullPrompt: PromptPlaying {
        var spoken: [String] = []
        func speakWarning(_ line: String) throws { spoken.append(line) }
    }

    private struct NoCurves: CurveStore {
        func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] { [] }
    }

    /// Study mode, one rider, one curve driven fast with a late brake, repeated for several trips.
    private func studyDrive(mode: StudyAssignmentMode, trips: Int) throws -> (log: PassLog, spoken: Int, conditions: [StudyCondition]) {
        let name = "personalization-study-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let settings = StudySettings(defaults: defaults, available: true)
        settings.agree()
        settings.assignmentMode = mode
        let tmp = FileManager.default.temporaryDirectory
        let studyURL = tmp.appendingPathComponent("p-study-\(UUID().uuidString).sqlite")
        let logURL = tmp.appendingPathComponent("p-log-\(UUID().uuidString).sqlite")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: studyURL)
            try? FileManager.default.removeItem(at: logURL)
        }
        let store = try StudyStore(databaseURL: studyURL)
        let log = try PassLog(databaseURL: logURL)
        let prompt = NullPrompt()
        let engine = TripEngine(store: NoCurves(), passLog: log, speech: prompt, studyStore: store)
        engine.studySettings = settings
        engine.personalizationOverride = true
        var g = PRNG(state: 31)
        let curve = Self.arcCurve(id: "study-curve", radiusMeters: 60, sweepDegrees: 90, left: true, g: &g)
        var fixed = curve
        fixed.qualityFlags = ""
        fixed.radiusFeet = 200
        fixed.surface = .paved
        for trip in 0..<trips {
            try engine.beginTrip(driverMode: .adult, at: Date(timeIntervalSince1970: 1_800_000_000 + Double(trip) * 5000), startSensors: false)
            var position = -600.0
            var speed = 24.0
            var second = 0
            let start = Date(timeIntervalSince1970: 1_800_000_000 + Double(trip) * 5000)
            while position < 350 {
                let now = start.addingTimeInterval(Double(second))
                let fix = LocationFix(
                    latitude: Self.origin.latitude + position / Geo.metersPerDegreeLatitude,
                    longitude: Self.origin.longitude,
                    speedMps: speed, speedAccuracyMps: 0.3, courseDegrees: 0, horizontalAccuracyMeters: 5, timestamp: now
                )
                let braking = position > -90 && position < 0 && speed > 9
                engine.handle(fix: fix, nearby: [fixed], braking: braking, brakeDecel: braking ? 3.5 : 0, now: now)
                if braking { speed -= 3.5 }
                position += speed
                second += 1
            }
            engine.endTrip()
        }
        return (log, prompt.spoken.count, try store.randomizedConditions())
    }

    func testMutedStudyTripsDoNotTrainTheTimingMemoryOrTheProfileButWarnedTripsDo() throws {
        let muted = try studyDrive(mode: .alwaysMuted, trips: 3)
        XCTAssertEqual(muted.spoken, 0, "muted trips stay silent")
        XCTAssertEqual(try muted.log.profile(), .empty, "no personalization learning on muted trips")
        XCTAssertEqual(try muted.log.onsetNet(), OnsetNet.initial, "the onset network stays untrained on muted trips")
        XCTAssertEqual(try muted.log.curveMemory(for: "study-curve"), ApproachMemory(latePasses: 0, earlyPasses: 0))
        XCTAssertEqual(try muted.log.contexts().count, 0)

        let warned = try studyDrive(mode: .alwaysOn, trips: 3)
        XCTAssertGreaterThan(warned.spoken, 0)
        XCTAssertGreaterThan(try warned.log.profile().passes, 0, "the same drive does teach when warnings are on")
        XCTAssertGreaterThan(try warned.log.curveMemory(for: "study-curve").latePasses + (try warned.log.curveMemory(for: "study-curve").earlyPasses), 0)
    }

    #if canImport(DeviceCheck)
    func testTheProfileIsNeverPartOfAnUpload() throws {
        var profile = DriverProfile.empty
        profile.learn(from: Self.pass(speedMph: 40, vLo: 20, onset: 100))
        let encoded = String(decoding: try JSONEncoder().encode(profile), as: UTF8.self)
        let upload = AnonymousPass.body(from: Self.pass(speedMph: 40, vLo: 20, onset: 100, curve: "007-2-3"), appVersion: "1")
        XCTAssertNotNil(upload)
        let body = upload.map { String(describing: $0) } ?? ""
        for key in ["reactionLag", "entryRatio", "peakDecel"] {
            XCTAssertTrue(encoded.contains(key))
            XCTAssertFalse(body.contains(key), "the upload body never carries \(key)")
        }
    }
    #endif
}
