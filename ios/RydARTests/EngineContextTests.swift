import XCTest
import Foundation
@testable import RydAR

/// Property and behavior tests for the engine-context work: vehicle profile, alert level, wet road,
/// darkness, sunrise and sunset, GPS and coverage notices, and the sharp-turn caution.
/// Every random loop uses a seeded generator, so a failure names its seed and case and replays exactly.
final class EngineContextTests: XCTestCase {
    typealias PRNG = PersonalizationTests.PRNG

    private let baseLat = 36.0
    private let baseLon = -94.0
    private let dayMoment = Date(timeIntervalSince1970: 1_792_000_000)

    // MARK: Helpers

    private static func randomContext(_ g: inout PRNG) -> EngineContext {
        EngineContext(
            vehicle: VehicleProfile.allCases[g.int(VehicleProfile.allCases.count)],
            alertLevel: AlertLevel.allCases[g.int(AlertLevel.allCases.count)],
            manualWet: g.flip(),
            cameraWet: g.flip(),
            dark: g.flip()
        )
    }

    private static func randomBase(_ g: inout PRNG) -> (WarningDecision, speed: Double, effective: Double) {
        let speed = g.flip(0.1) ? 0 : g.range(0, 38)
        let radius = g.range(50, 2000)
        let surface: RoadSurface = g.flip() ? .paved : .unpaved
        let tread = TreadChoice.allCases[g.int(TreadChoice.allCases.count)]
        let vision = VisionCaution(standingWaterOrSnow: g.flip(0.2), severeUnevenOnPaved: g.flip(0.2))
        let lookAhead = lookAheadMeters(
            speedMps: speed,
            memory: ApproachMemory(latePasses: g.int(12), earlyPasses: g.int(12)),
            vision: vision,
            radiusFeet: radius,
            surface: surface,
            night: g.flip()
        )
        let range = screeningRange(radiusFeet: radius, surface: surface, tread: tread)
        let effective = effectiveSpeedMPH(speedMps: speed, accuracyMps: g.range(0, 3))
        return (WarningDecision.base(lookAheadMeters: lookAhead, range: range, effectiveSpeedMPH: effective), speed, effective)
    }

    private func fix(north: Double, speed: Double, east: Double = 0, course: Double = 0, at moment: Date, accuracy: Double = 5) -> LocationFix {
        LocationFix(
            latitude: baseLat + north / Geo.metersPerDegreeLatitude,
            longitude: baseLon + east / Geo.metersPerDegreeLongitude(baseLat),
            speedMps: speed,
            speedAccuracyMps: 1,
            courseDegrees: course,
            horizontalAccuracyMeters: accuracy,
            timestamp: moment
        )
    }

    private func mapPoint(north: Double, east: Double = 0) -> MapPoint {
        MapPoint(
            longitude: baseLon + east / Geo.metersPerDegreeLongitude(baseLat),
            latitude: baseLat + north / Geo.metersPerDegreeLatitude
        )
    }

    private func line(
        id: String,
        north: Double,
        east: Double = 0,
        length: Double = 40,
        radius: Double = 200,
        deflection: Double = 45,
        roadName: String = "Test Rd",
        roadClass: String = "County",
        flags: String = "",
        closedLoop: Bool = false
    ) -> Curve {
        var points: [MapPoint] = []
        var cursor = north
        while cursor <= north + length + 0.01 {
            points.append(mapPoint(north: cursor, east: east))
            cursor += 10
        }
        return Curve(
            id: id, county: "Benton", roadName: roadName, surface: .paved, radiusFeet: radius,
            deflectionDegrees: deflection, qualityFlags: flags, roadClass: roadClass,
            roadDesign: "Single Carriageway", closedLoop: closedLoop,
            latitude: points[0].latitude, longitude: points[0].longitude,
            minLatitude: points.map(\.latitude).min() ?? baseLat, maxLatitude: points.map(\.latitude).max() ?? baseLat,
            minLongitude: points.map(\.longitude).min() ?? baseLon, maxLongitude: points.map(\.longitude).max() ?? baseLon,
            coordinates: points
        )
    }

    /// Drives straight north at a steady speed, one fix per second, and returns every update.
    private func drive(
        curves: [Curve],
        speed: Double,
        context: EngineContext = .standard,
        sharp: Bool = false,
        startNorth: Double = -20,
        seconds: Int = 40,
        at start: Date? = nil
    ) -> [TripUpdate] {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        matcher.engineContext = context
        matcher.sharpTurnEnabled = sharp
        let origin = start ?? dayMoment
        return (0..<seconds).map { second in
            let moment = origin.addingTimeInterval(Double(second))
            return matcher.ingest(fix: fix(north: startNorth + speed * Double(second), speed: speed, at: moment), nearby: curves, now: moment)
        }
    }

    private func spoken(_ updates: [TripUpdate]) -> [(index: Int, line: String)] {
        updates.enumerated().compactMap { $0.element.prompt == .speak ? ($0.offset, $0.element.spokenLine ?? "") : nil }
    }

    // MARK: D1 vehicle profile

    func testEveryProfileIsAtLeastAsConservativeAsACar() {
        XCTAssertEqual(VehicleProfile.car.speedFactor, 1)
        XCTAssertEqual(VehicleProfile.car.leadFactor, 1)
        XCTAssertEqual(VehicleProfile.stored(UserDefaults(suiteName: "vehicle-\(UUID().uuidString)")!), .car)
        for profile in VehicleProfile.allCases {
            XCTAssertLessThanOrEqual(profile.speedFactor, 1, profile.rawValue)
            XCTAssertGreaterThan(profile.speedFactor, 0.5, "a factor this low would be a different product")
            XCTAssertGreaterThanOrEqual(profile.leadFactor, 1, profile.rawValue)
            XCTAssertFalse(profile.footer.isEmpty)
        }
        XCTAssertLessThan(VehicleProfile.truckRV.speedFactor, 1)
        XCTAssertGreaterThan(VehicleProfile.truckRV.leadFactor, 1)
        XCTAssertLessThan(VehicleProfile.motorcycle.speedFactor, 1)
        XCTAssertGreaterThan(VehicleProfile.motorcycle.leadFactor, 1)
    }

    func testTheTruckFactorKeepsTheDocumentedRolloverMargin() {
        let factor = VehicleProfile.truckRV.speedFactor
        let demand = 0.17 * factor * factor
        XCTAssertEqual(demand, 0.12, accuracy: 0.002, "e + f of 0.17 g becomes about 0.12 g")
        XCTAssertGreaterThanOrEqual(0.25 - demand, 0.125, "a 0.25 g RV keeps nearly the 0.13 g margin FHWA allows a 0.30 g truck")
    }

    func testTheDefaultContextChangesNothing() {
        var g = PRNG(state: 15_001)
        for index in 0..<2_000 {
            let (base, speed, effective) = Self.randomBase(&g)
            let out = applyEngineContext(to: base, context: .standard, speedMps: speed, effectiveSpeedMPH: effective)
            XCTAssertEqual(out.suggestedLowMPH, base.suggestedLowMPH, "case \(index)")
            XCTAssertEqual(out.suggestedHighMPH, base.suggestedHighMPH, "case \(index)")
            XCTAssertEqual(out.warnAboveMPH, base.warnAboveMPH, "case \(index)")
            XCTAssertEqual(out.shouldWarn, base.shouldWarn, "case \(index)")
            XCTAssertEqual(out.lookAheadMeters, base.lookAheadMeters, accuracy: 1e-9, "case \(index)")
        }
    }

    func testNoContextCanRaiseASpeedDelayAWarningOrSilenceOne() {
        var g = PRNG(state: 15_002)
        for index in 0..<20_000 {
            let (base, speed, effective) = Self.randomBase(&g)
            let context = Self.randomContext(&g)
            let out = applyEngineContext(to: base, context: context, speedMps: speed, effectiveSpeedMPH: effective)
            let note = "case \(index) \(context)"
            XCTAssertGreaterThanOrEqual(out.lookAheadMeters, base.lookAheadMeters, note)
            XCTAssertLessThanOrEqual(out.lookAheadMeters, max(450, base.lookAheadMeters), note)
            XCTAssertLessThanOrEqual(out.suggestedLowMPH, base.suggestedLowMPH, note)
            XCTAssertLessThanOrEqual(out.suggestedHighMPH, base.suggestedHighMPH, note)
            XCTAssertLessThanOrEqual(out.warnAboveMPH, base.warnAboveMPH, note)
            XCTAssertLessThanOrEqual(out.warnAboveMPH, out.suggestedLowMPH, note)
            if base.shouldWarn { XCTAssertTrue(out.shouldWarn, note) }
            if effective > base.warnAboveMPH { XCTAssertTrue(out.shouldWarn, note) }
            XCTAssertGreaterThanOrEqual(advisorySpeedMPH(ScreeningRange(low: base.suggestedLowMPH, high: base.suggestedHighMPH)),
                                        advisorySpeedMPH(ScreeningRange(low: out.suggestedLowMPH, high: out.suggestedHighMPH)), note)
        }
    }

    func testAVehicleIsNeverAboveTheCarWithTheSameSettings() {
        var g = PRNG(state: 15_003)
        for index in 0..<10_000 {
            let (base, speed, effective) = Self.randomBase(&g)
            var context = Self.randomContext(&g)
            context.vehicle = .car
            let car = applyEngineContext(to: base, context: context, speedMps: speed, effectiveSpeedMPH: effective)
            for profile in VehicleProfile.allCases {
                context.vehicle = profile
                let other = applyEngineContext(to: base, context: context, speedMps: speed, effectiveSpeedMPH: effective)
                let note = "case \(index) \(profile)"
                XCTAssertLessThanOrEqual(other.suggestedLowMPH, car.suggestedLowMPH, note)
                XCTAssertLessThanOrEqual(other.suggestedHighMPH, car.suggestedHighMPH, note)
                XCTAssertLessThanOrEqual(other.warnAboveMPH, car.warnAboveMPH, note)
                XCTAssertGreaterThanOrEqual(other.lookAheadMeters, car.lookAheadMeters, note)
                if car.shouldWarn { XCTAssertTrue(other.shouldWarn, note) }
            }
        }
    }

    func testSettingsOnlyEverAddCaution() {
        var g = PRNG(state: 15_004)
        for index in 0..<10_000 {
            let (base, speed, effective) = Self.randomBase(&g)
            var plain = Self.randomContext(&g)
            plain.alertLevel = .standard
            plain.manualWet = false
            plain.cameraWet = false
            plain.dark = false
            var more = plain
            more.alertLevel = AlertLevel.allCases[g.int(AlertLevel.allCases.count)]
            more.manualWet = g.flip()
            more.cameraWet = g.flip()
            more.dark = g.flip()
            let a = applyEngineContext(to: base, context: plain, speedMps: speed, effectiveSpeedMPH: effective)
            let b = applyEngineContext(to: base, context: more, speedMps: speed, effectiveSpeedMPH: effective)
            XCTAssertLessThanOrEqual(b.suggestedLowMPH, a.suggestedLowMPH, "case \(index)")
            XCTAssertLessThanOrEqual(b.warnAboveMPH, a.warnAboveMPH, "case \(index)")
            XCTAssertGreaterThanOrEqual(b.lookAheadMeters, a.lookAheadMeters, "case \(index)")
            if a.shouldWarn { XCTAssertTrue(b.shouldWarn, "case \(index)") }
        }
    }

    func testBadInputsPassThroughUntouched() {
        let base = WarningDecision(lookAheadMeters: .nan, suggestedLowMPH: 20, suggestedHighMPH: 25, warnAboveMPH: 20, shouldWarn: false)
        let context = EngineContext(vehicle: .truckRV, alertLevel: .extra, manualWet: true)
        XCTAssertEqual(applyEngineContext(to: base, context: context, speedMps: 10, effectiveSpeedMPH: 30).suggestedLowMPH, 20)
        let fine = WarningDecision(lookAheadMeters: 200, suggestedLowMPH: 20, suggestedHighMPH: 25, warnAboveMPH: 20, shouldWarn: false)
        XCTAssertEqual(applyEngineContext(to: fine, context: context, speedMps: .infinity, effectiveSpeedMPH: 30).suggestedLowMPH, 20)
    }

    func testATruckHearsALowerSpeedAndHearsItSooner() {
        let curve = line(id: "bend", north: 400)
        let car = drive(curves: [curve], speed: 20)
        let truck = drive(curves: [curve], speed: 20, context: EngineContext(vehicle: .truckRV))
        let carAdvice = advisorySpeedMPH(screeningRange(radiusFeet: 200, surface: .paved))
        let truckLine = spoken(truck).first
        let carLine = spoken(car).first
        XCTAssertEqual(carLine?.line, spokenCurveWarning(advisoryMPH: carAdvice))
        let truckAdvice = Int((Double(carAdvice) * 0.84).rounded(.down))
        XCTAssertLessThanOrEqual(truckAdvice, carAdvice)
        XCTAssertNotNil(truckLine)
        let truckNumber = Int(truckLine?.line.filter(\.isNumber) ?? "") ?? 99
        XCTAssertLessThan(truckNumber, carAdvice)
        XCTAssertLessThanOrEqual(truckLine?.index ?? 99, carLine?.index ?? 0, "never later than the car")
    }

    func testATruckIsWarnedAtASpeedTheCarIsLeftAlone() {
        let curve = line(id: "bend", north: 400)
        let low = screeningRange(radiusFeet: 200, surface: .paved).low
        let speed = (low * 0.95) / 2.23694
        XCTAssertTrue(spoken(drive(curves: [curve], speed: speed)).isEmpty)
        XCTAssertFalse(spoken(drive(curves: [curve], speed: speed, context: EngineContext(vehicle: .truckRV))).isEmpty)
    }

    // MARK: D3 alert level

    func testAlertLevelsOnlyWarnSoonerAndNeverLeaveAChannelOut() {
        XCTAssertEqual(AlertLevel.stored(UserDefaults(suiteName: "alert-\(UUID().uuidString)")!), .standard)
        for level in AlertLevel.allCases {
            XCTAssertGreaterThanOrEqual(level.extraLeadSeconds, 0)
            XCTAssertLessThanOrEqual(level.warnThresholdFactor, 1)
            XCTAssertLessThanOrEqual(level.speedFactor, 1)
        }
        XCTAssertLessThan(AlertLevel.standard.extraLeadSeconds, AlertLevel.early.extraLeadSeconds)
        XCTAssertLessThan(AlertLevel.early.extraLeadSeconds, AlertLevel.extra.extraLeadSeconds)
        let curve = line(id: "bend", north: 400)
        var firstIndex: [AlertLevel: Int] = [:]
        for level in AlertLevel.allCases {
            let updates = drive(curves: [curve], speed: 20, context: EngineContext(alertLevel: level))
            firstIndex[level] = spoken(updates).first?.index
            XCTAssertNotNil(firstIndex[level], "\(level) still warns")
            XCTAssertTrue(updates.contains { $0.gate.allowsSound }, "the sound channel stays on at \(level)")
        }
        XCTAssertLessThanOrEqual(firstIndex[.early] ?? 99, firstIndex[.standard] ?? 0)
        XCTAssertLessThanOrEqual(firstIndex[.extra] ?? 99, firstIndex[.early] ?? 0)
        XCTAssertLessThan(firstIndex[.extra] ?? 99, firstIndex[.standard] ?? 0, "Extra is visibly earlier")
        XCTAssertEqual(firstIndex[.grouped], firstIndex[.standard], "Grouped keeps standard timing")
    }

    func testExtraWarnsJustBelowTheSuggestedSpeed() {
        let curve = line(id: "bend", north: 400)
        let low = screeningRange(radiusFeet: 200, surface: .paved).low
        let speed = (low * 0.95) / 2.23694
        XCTAssertTrue(spoken(drive(curves: [curve], speed: speed, context: EngineContext(alertLevel: .standard))).isEmpty)
        XCTAssertFalse(spoken(drive(curves: [curve], speed: speed, context: EngineContext(alertLevel: .extra))).isEmpty)
    }

    func testGroupedKeepsEveryCurveAndStartsAtTheSameBend() {
        var g = PRNG(state: 15_005)
        for index in 0..<5_000 {
            let count = 2 + g.int(7)
            var distance = g.range(60, 300)
            var ahead: [CurveApproach] = []
            for item in 0..<count {
                ahead.append(CurveApproach(id: "c\(item)", distanceMeters: distance, advisoryMPH: 10 + g.int(50)))
                distance += g.range(30, 900)
            }
            let focus = ahead[g.int(count)]
            let standard = CurveAlerts.stretch(focus: focus, ahead: ahead)
            let grouped = CurveAlerts.stretch(focus: focus, ahead: ahead, grouping: AlertLevel.grouped.grouping)
            let note = "case \(index)"
            XCTAssertTrue(Set(standard.map(\.id)).isSubset(of: Set(grouped.map(\.id))), note)
            XCTAssertEqual(standard.first?.id, grouped.first?.id, note)
            XCTAssertLessThanOrEqual(grouped.map(\.advisoryMPH).min() ?? 0, standard.map(\.advisoryMPH).min() ?? 0, note)
            for curve in standard {
                XCTAssertTrue(grouped.contains { $0.id == curve.id }, "\(note): a curve was dropped")
            }
        }
    }

    func testAGroupedCueCountsTheCurvesAndNamesTheLowestAdvice() {
        let stretch = [
            CurveApproach(id: "a", distanceMeters: 200, advisoryMPH: 40),
            CurveApproach(id: "b", distanceMeters: 450, advisoryMPH: 25),
            CurveApproach(id: "c", distanceMeters: 700, advisoryMPH: 35),
        ]
        let line = CurveAlerts.spokenLine(stretch: stretch, counted: true)
        XCTAssertTrue(line.hasPrefix("3 curves ahead"), line)
        XCTAssertTrue(line.contains("keep it under 25"), line)
        XCTAssertFalse(CurveAlerts.spokenLine(stretch: stretch).hasPrefix("3 curves"))
    }

    func testGroupedMergesBendsThatStandardSpeaksSeparately() {
        let near = line(id: "near", north: 300, roadName: "Same Rd")
        let far = line(id: "far", north: 300 + 40 + 600, roadName: "Same Rd")
        let standard = spoken(drive(curves: [near, far], speed: 20, seconds: 60))
        let grouped = spoken(drive(curves: [near, far], speed: 20, context: EngineContext(alertLevel: .grouped), seconds: 60))
        XCTAssertGreaterThanOrEqual(standard.count, 1)
        XCTAssertLessThanOrEqual(grouped.count, standard.count)
        XCTAssertEqual(grouped.first?.index, standard.first?.index)
        XCTAssertTrue(grouped.first?.line.contains("2 curves ahead") ?? false, grouped.first?.line ?? "nothing spoken")
    }

    // MARK: E1 wet road

    func testAWetRoadLowersAdviceAndNeverRaisesIt() {
        let curve = line(id: "bend", north: 400)
        let dry = drive(curves: [curve], speed: 20)
        let wet = drive(curves: [curve], speed: 20, context: EngineContext(manualWet: true))
        let dryRange = dry.compactMap(\.screeningRange).first
        let wetRange = wet.compactMap(\.screeningRange).first
        XCTAssertNotNil(dryRange)
        XCTAssertEqual(wetRange?.low ?? 0, (dryRange?.low ?? 0) * EngineContext.wetSpeedFactor, accuracy: 1e-9)
        XCTAssertLessThan(wetRange?.high ?? 99, dryRange?.high ?? 0)
        XCTAssertGreaterThan(wet.compactMap(\.lookAheadMeters).max() ?? 0, 0)
        XCTAssertGreaterThanOrEqual(wet.compactMap(\.lookAheadMeters).first ?? 0, dry.compactMap(\.lookAheadMeters).first ?? 0)
    }

    func testTheWetSwitchOffGivesTheDryAdviceBack() {
        let defaults = UserDefaults(suiteName: "wet-\(UUID().uuidString)")!
        XCTAssertFalse(RoadConditionStore.isWet(defaults))
        RoadConditionStore.setWet(true, defaults)
        XCTAssertTrue(EngineContext.current(defaults).manualWet)
        RoadConditionStore.setWet(false, defaults)
        XCTAssertEqual(EngineContext.current(defaults), .standard)
    }

    func testCameraWaterAlsoLowersTheAdvice() {
        let base = WarningDecision.base(
            lookAheadMeters: 200,
            range: screeningRange(radiusFeet: 200, surface: .paved),
            effectiveSpeedMPH: 19
        )
        var context = EngineContext.standard
        context.cameraWet = true
        let out = applyEngineContext(to: base, context: context, speedMps: 10, effectiveSpeedMPH: 19)
        XCTAssertLessThan(out.suggestedLowMPH, base.suggestedLowMPH)
        XCTAssertTrue(out.shouldWarn)
        XCTAssertFalse(base.shouldWarn)
    }

    // MARK: E2 sunrise, sunset, night

    /// Reference times come from tools/ws15/noaa_sun.py, an independent NOAA implementation.
    func testSunTimesMatchAnIndependentNOAACalculation() throws {
        let cases: [(name: String, lat: Double, lon: Double, day: TimeInterval, rise: Double, set: Double)] = [
            ("Little Rock, June", 34.7465, -92.2896, 1_782_043_200, 1782039429.5, 1782091569.5),
            ("Little Rock, December", 34.7465, -92.2896, 1_797_840_000, 1797858789.5, 1797894129.5),
            ("Fairbanks, June", 64.8378, -147.7164, 1_782_043_200, 1782039471.9, 1782118071.9),
            ("Sydney, December", -33.8688, 151.2093, 1_797_780_000, 1797792069.8, 1797843969.8),
        ]
        for item in cases {
            let times = sunTimes(near: Date(timeIntervalSince1970: item.day), latitude: item.lat, longitude: item.lon)
            XCTAssertFalse(times.polar, item.name)
            let rise = try XCTUnwrap(times.sunrise, item.name).timeIntervalSince1970
            let set = try XCTUnwrap(times.sunset, item.name).timeIntervalSince1970
            XCTAssertEqual(rise, item.rise, accuracy: 240, "\(item.name) sunrise")
            XCTAssertEqual(set, item.set, accuracy: 240, "\(item.name) sunset")
            XCTAssertGreaterThan(solarElevationDegrees(date: Date(timeIntervalSince1970: (rise + set) / 2), latitude: item.lat, longitude: item.lon), 0)
        }
    }

    func testPolarDayAndNightHaveNoSunriseOrSunset() {
        let june = Date(timeIntervalSince1970: 1_782_000_000)
        let december = Date(timeIntervalSince1970: 1_797_840_000)
        XCTAssertTrue(sunTimes(near: june, latitude: 78.22, longitude: 15.65).polar)
        XCTAssertTrue(sunTimes(near: december, latitude: 78.22, longitude: 15.65).polar)
        XCTAssertTrue(sunTimes(near: june, latitude: .nan, longitude: 0).sunrise == nil)
    }

    func testWinterEveningIsDarkByTheSunBeforeTheClockSaysNight() {
        let times = sunTimes(near: Date(timeIntervalSince1970: 1_797_840_000), latitude: 34.7465, longitude: -92.2896)
        let sunset = times.sunset ?? Date(timeIntervalSince1970: 0)
        let after = sunset.addingTimeInterval(20 * 60)
        XCTAssertTrue(isDarkNow(date: after, hour: 17, latitude: 34.7465, longitude: -92.2896), "5 pm clock, sun down")
        XCTAssertFalse(isNightHour(17))
        XCTAssertFalse(isDarkNow(date: sunset.addingTimeInterval(-20 * 60), hour: 16, latitude: 34.7465, longitude: -92.2896))
        XCTAssertTrue(isDarkNow(date: sunset.addingTimeInterval(-3_600), hour: 22, latitude: 34.7465, longitude: -92.2896), "the clock window still counts")
    }

    func testDarkAddsLeadAndNeverRemovesAny() {
        let base = WarningDecision.base(lookAheadMeters: 180, range: screeningRange(radiusFeet: 200, surface: .paved), effectiveSpeedMPH: 40)
        var context = EngineContext.standard
        let day = applyEngineContext(to: base, context: context, speedMps: 15, effectiveSpeedMPH: 40)
        context.dark = true
        let night = applyEngineContext(to: base, context: context, speedMps: 15, effectiveSpeedMPH: 40)
        XCTAssertEqual(day.lookAheadMeters, 180, accuracy: 1e-9)
        XCTAssertEqual(night.lookAheadMeters, 15 * (warningLeadSeconds + EngineContext.darkExtraLeadSeconds), accuracy: 1e-9)
        XCTAssertEqual(night.suggestedLowMPH, day.suggestedLowMPH, "darkness changes the lead, not the advice")
    }

    // MARK: E3 and G1 notices

    private func runMachine(_ events: [(second: Double, good: Bool?, inside: Bool?)]) -> [(second: Double, notice: DriveNotice)] {
        var machine = DriveNoticeMachine()
        let origin = Date(timeIntervalSince1970: 1_800_000_000)
        var out: [(Double, DriveNotice)] = []
        for event in events {
            let moment = origin.addingTimeInterval(event.second)
            var fired: [DriveNotice] = []
            if let good = event.good { fired += machine.noteFix(good: good, at: moment) } else { fired += machine.tick(at: moment) }
            if let inside = event.inside { fired += machine.noteCoverage(inside: inside, at: moment) }
            out += fired.map { (event.second, $0) }
        }
        return out
    }

    func testInitialNoFixNeverClaimsWarningsOnAndTimesOutWithoutAudio() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var machine = DriveNoticeMachine()
        machine.reset(at: start)
        XCTAssertEqual(machine.availability(), .waitingForLocation)
        XCTAssertEqual(warningStatusLine(paused: false, availability: machine.availability()), "Warnings paused.")
        XCTAssertTrue(machine.tick(at: start.addingTimeInterval(5.999)).isEmpty)
        XCTAssertEqual(machine.availability(), .waitingForLocation)
        XCTAssertTrue(machine.tick(at: start.addingTimeInterval(6)).isEmpty)
        XCTAssertEqual(machine.availability(), .initialFixUnavailable)
        XCTAssertEqual(machine.screenLine(at: start.addingTimeInterval(6)), "No GPS signal. Warnings paused.")
        XCTAssertTrue(machine.noteFix(good: false, at: start.addingTimeInterval(7)).isEmpty)
        XCTAssertEqual(machine.availability(), .initialFixUnavailable)
        // Precise stationary position, but no usable speed/course, is not protection yet.
        XCTAssertTrue(machine.noteFix(good: true, usable: false, at: start.addingTimeInterval(8)).isEmpty)
        XCTAssertEqual(machine.availability(), .waitingForLocation)
        XCTAssertTrue(machine.noteFix(good: true, usable: true, at: start.addingTimeInterval(9)).isEmpty)
        XCTAssertEqual(machine.availability(), .on)
    }

    func testPermissionLossAndReturnRequireFreshUsableFixWithoutSpuriousRestoredNotice() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var machine = DriveNoticeMachine()
        machine.reset(at: start, permissionAvailable: false)
        XCTAssertTrue(machine.tick(at: start.addingTimeInterval(7)).isEmpty)
        XCTAssertTrue(machine.noteFix(good: true, at: start.addingTimeInterval(8)).isEmpty)
        XCTAssertEqual(machine.availability(), .waitingForLocation)
        machine.setLocationPermission(available: true, at: start.addingTimeInterval(9))
        XCTAssertEqual(machine.availability(), .waitingForLocation)
        XCTAssertTrue(machine.noteFix(good: true, at: start.addingTimeInterval(10)).isEmpty)
        XCTAssertEqual(machine.availability(), .on)
        machine.setLocationPermission(available: false, at: start.addingTimeInterval(11))
        XCTAssertEqual(machine.availability(), .waitingForLocation)
        XCTAssertTrue(machine.noteFix(good: true, at: start.addingTimeInterval(12)).isEmpty)
        XCTAssertEqual(machine.availability(), .waitingForLocation)
        machine.setLocationPermission(available: true, at: start.addingTimeInterval(13))
        XCTAssertTrue(machine.tick(at: start.addingTimeInterval(19)).isEmpty)
        XCTAssertEqual(machine.availability(), .initialFixUnavailable)
        XCTAssertTrue(machine.noteFix(good: true, at: start.addingTimeInterval(20)).isEmpty)
        XCTAssertEqual(machine.availability(), .on)
    }

    func testGPSLossIsAnnouncedOnceAfterTheDebounceAndAgainOnlyAfterRecovery() {
        var events: [(second: Double, good: Bool?, inside: Bool?)] = []
        for s in 0..<10 { events.append((Double(s), true, nil)) }
        for s in 10..<40 { events.append((Double(s), s % 2 == 0 ? false : nil, nil)) }
        for s in 40..<50 { events.append((Double(s), true, nil)) }
        let result = runMachine(events)
        XCTAssertEqual(result.map(\.notice), [.gpsLost, .gpsRestored])
        XCTAssertEqual(result[0].second, 9 + DriveNoticeMachine.lostAfterSeconds, accuracy: 1)
        XCTAssertGreaterThanOrEqual(result[1].second, 40 + DriveNoticeMachine.restoredAfterSeconds)
    }

    func testAShortDropoutIsNotAnnounced() {
        var events: [(second: Double, good: Bool?, inside: Bool?)] = []
        for s in 0..<10 { events.append((Double(s), true, nil)) }
        for s in 10..<14 { events.append((Double(s), false, nil)) }
        for s in 14..<30 { events.append((Double(s), true, nil)) }
        XCTAssertTrue(runMachine(events).isEmpty)
    }

    func testNothingIsAnnouncedBeforeTheFirstGoodFix() {
        let events: [(second: Double, good: Bool?, inside: Bool?)] = (0..<60).map { (Double($0), false, nil) }
        XCTAssertTrue(runMachine(events).isEmpty)
    }

    func testARestoreThatFlapsDoesNotAnnounceRestored() {
        var events: [(second: Double, good: Bool?, inside: Bool?)] = []
        for s in 0..<5 { events.append((Double(s), true, nil)) }
        for s in 5..<20 { events.append((Double(s), false, nil)) }
        for s in 20..<40 { events.append((Double(s), s % 3 == 0 ? false : true, nil)) }
        XCTAssertEqual(runMachine(events).map(\.notice), [.gpsLost], "a signal that keeps dropping is not restored")
    }

    func testCoverageNoticesAreDebouncedAndAlternate() {
        var events: [(second: Double, good: Bool?, inside: Bool?)] = []
        for s in 0..<10 { events.append((Double(s), true, true)) }
        for s in 10..<13 { events.append((Double(s), true, false)) }
        for s in 13..<16 { events.append((Double(s), true, true)) }
        for s in 16..<40 { events.append((Double(s), true, false)) }
        for s in 40..<60 { events.append((Double(s), true, true)) }
        let result = runMachine(events)
        XCTAssertEqual(result.map(\.notice), [.leftCoverage, .enteredCoverage], "a border wobble is quiet")
        XCTAssertGreaterThanOrEqual(result[0].second, 16 + DriveNoticeMachine.coverageConfirmSeconds)
        XCTAssertGreaterThanOrEqual(result[1].second, 40 + DriveNoticeMachine.coverageConfirmSeconds)
    }

    func testCoverageReentryNeedsFreshConfirmationAfterGPSLoss() {
        let result = runMachine([
            (0, true, false), (2, true, false), (4, true, false), (6, true, false),
            (8, true, true), (14, nil, nil),
            // A single fix after the outage cannot announce that warnings are on.
            (20, true, true), (22, true, true), (24, true, true),
            (26, true, true), (28, true, true), (30, true, true),
        ])
        XCTAssertEqual(result.map(\.notice), [.leftCoverage, .gpsLost, .gpsRestored, .enteredCoverage])
        XCTAssertEqual(result.last?.second, 30)
    }

    func testUnknownCoverageNeverAnnouncesAnything() {
        let events: [(second: Double, good: Bool?, inside: Bool?)] = (0..<120).map { (Double($0), true, nil) }
        XCTAssertTrue(runMachine(events).isEmpty)
    }

    func testRandomSignalAndCoverageSequencesKeepTheNoticeRules() {
        var g = PRNG(state: 15_006)
        for trial in 0..<400 {
            var machine = DriveNoticeMachine()
            let origin = Date(timeIntervalSince1970: 1_800_000_000)
            var lastGood: Double?
            var goodRunStart: Double?
            var signalNotices: [(Double, DriveNotice)] = []
            var coverageNotices: [(Double, DriveNotice)] = []
            var flipStart: Double?
            var insideNow = true
            var wasLost = false
            var phaseGood = true
            var phaseInside = true
            for second in 0..<600 {
                let t = Double(second)
                if g.flip(0.02) { phaseGood.toggle() }
                if g.flip(0.015) { phaseInside.toggle() }
                let moment = origin.addingTimeInterval(t)
                let silent = !phaseGood && g.flip(0.5)
                var fired: [DriveNotice] = []
                if silent {
                    fired += machine.tick(at: moment)
                } else {
                    let good = phaseGood
                    fired += machine.noteFix(good: good, at: moment)
                    if good {
                        if let previous = lastGood, t - previous > DriveNoticeMachine.goodFixGapSeconds { goodRunStart = t }
                        lastGood = t
                        goodRunStart = goodRunStart ?? t
                    } else {
                        goodRunStart = nil
                    }
                }
                if phaseGood, !silent {
                    if phaseInside != insideNow { flipStart = flipStart ?? t } else { flipStart = nil }
                    fired += machine.noteCoverage(inside: phaseInside, at: moment)
                }
                for notice in fired {
                    switch notice {
                    case .gpsLost:
                        XCTAssertFalse(wasLost, "trial \(trial): lost twice in a row")
                        XCTAssertNotNil(lastGood, "trial \(trial): lost before any good fix")
                        XCTAssertGreaterThanOrEqual(t - (lastGood ?? t), DriveNoticeMachine.lostAfterSeconds, "trial \(trial)")
                        wasLost = true
                        signalNotices.append((t, notice))
                    case .gpsRestored:
                        XCTAssertTrue(wasLost, "trial \(trial): restored without a loss")
                        XCTAssertGreaterThanOrEqual(t - (goodRunStart ?? t), DriveNoticeMachine.restoredAfterSeconds, "trial \(trial)")
                        wasLost = false
                        signalNotices.append((t, notice))
                    case .leftCoverage, .enteredCoverage:
                        XCTAssertEqual(notice == .enteredCoverage, !insideNow, "trial \(trial): coverage notices alternate")
                        XCTAssertGreaterThanOrEqual(t - (flipStart ?? t), DriveNoticeMachine.coverageConfirmSeconds, "trial \(trial)")
                        insideNow = notice == .enteredCoverage
                        flipStart = nil
                        coverageNotices.append((t, notice))
                    }
                }
            }
            XCTAssertEqual(machine.availability() == .gpsLost, wasLost, "trial \(trial)")
        }
    }

    func testEveryNoticeHasAWordedScreenLineAndOnlyRestoredIsSilent() {
        for notice in [DriveNotice.gpsLost, .gpsRestored, .leftCoverage, .enteredCoverage] {
            XCTAssertFalse(notice.screenLine.isEmpty)
        }
        XCTAssertNil(DriveNotice.gpsRestored.spokenLine)
        XCTAssertEqual(DriveNotice.gpsLost.spokenLine, "GPS signal lost. Curve warnings are paused.")
        XCTAssertEqual(DriveNotice.leftCoverage.spokenLine, "Leaving road data coverage. Curve warnings are paused.")
        XCTAssertNotNil(DriveNotice.enteredCoverage.spokenLine)
    }

    func testTheTeenScreenStatusFollowsTheRealState() {
        XCTAssertEqual(warningStatusLine(paused: false, availability: .on), "Warnings are on.")
        XCTAssertEqual(warningStatusLine(paused: true, availability: .on), "Warnings paused.")
        XCTAssertEqual(warningStatusLine(paused: true, availability: .gpsLost), "Warnings paused.")
        XCTAssertEqual(warningStatusLine(paused: false, availability: .gpsLost), "GPS signal lost. Warnings paused.")
        XCTAssertEqual(warningStatusLine(paused: false, availability: .outsideCoverage), "Outside road data coverage. Warnings paused.")
    }

    // MARK: Engine-level notices

    private final class SpySpeech: PromptPlaying {
        var lines: [String] = []
        var taps = 0
        func speakWarning(_ line: String) throws { lines.append(line) }
        func playCurveTap() { taps += 1 }
    }

    private struct ListStore: CurveStore {
        var curves: [Curve]
        func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] { curves }
    }

    private func makeEngine(curves: [Curve] = [], mode: DriverMode = .adult, region: CoverageRegion? = nil) throws -> (TripEngine, SpySpeech, [DriveNotice]) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ws15-\(UUID().uuidString).sqlite")
        let speech = SpySpeech()
        let engine = TripEngine(store: ListStore(curves: curves), passLog: try PassLog(databaseURL: url), speech: speech)
        engine.coverageProvider = { region }
        engine.engineContextOverride = .standard
        try engine.beginTrip(driverMode: mode, at: dayMoment, startSensors: false)
        return (engine, speech, [])
    }

    func testTheEngineSpeaksGPSLossOnceAndOnlyBuzzesForRestored() throws {
        let (engine, speech, _) = try makeEngine()
        var heard: [DriveNotice] = []
        engine.onNotice = { heard.append($0) }
        var t = dayMoment
        func step(_ accuracy: Double, north: Double) {
            engine.handle(fix: fix(north: north, speed: 15, at: t, accuracy: accuracy), nearby: [], now: t)
            t = t.addingTimeInterval(1)
        }
        for second in 0..<6 { step(5, north: Double(second) * 15) }
        for second in 6..<20 { step(120, north: Double(second) * 15) }
        XCTAssertEqual(heard, [.gpsLost])
        XCTAssertEqual(speech.lines, ["GPS signal lost. Curve warnings are paused."])
        XCTAssertEqual(speech.taps, 1)
        XCTAssertEqual(engine.warningAvailability, .gpsLost)
        XCTAssertEqual(engine.noticeLine(at: t), DriveNotice.gpsLost.screenLine)
        for second in 20..<30 { step(5, north: Double(second) * 15) }
        XCTAssertEqual(heard, [.gpsLost, .gpsRestored])
        XCTAssertEqual(speech.lines.count, 1, "restored is haptic and visual only")
        XCTAssertEqual(speech.taps, 2)
        XCTAssertEqual(engine.warningAvailability, .on)
        XCTAssertEqual(engine.noticeLine(at: t), DriveNotice.gpsRestored.screenLine)
        XCTAssertNil(engine.noticeLine(at: t.addingTimeInterval(60)))
    }

    func testSilenceBetweenFixesIsCaughtByTheClockTick() throws {
        let (engine, speech, _) = try makeEngine()
        var t = dayMoment
        for second in 0..<5 {
            engine.handle(fix: fix(north: Double(second) * 15, speed: 15, at: t), nearby: [], now: t)
            t = t.addingTimeInterval(1)
        }
        engine.tickNotices(at: t.addingTimeInterval(3))
        XCTAssertTrue(speech.lines.isEmpty)
        engine.tickNotices(at: t.addingTimeInterval(8))
        engine.tickNotices(at: t.addingTimeInterval(9))
        XCTAssertEqual(speech.lines, ["GPS signal lost. Curve warnings are paused."])
    }

    func testAPausedTripSaysNothing() throws {
        let (engine, speech, _) = try makeEngine()
        var t = dayMoment
        for second in 0..<5 {
            engine.handle(fix: fix(north: Double(second) * 15, speed: 15, at: t), nearby: [], now: t)
            t = t.addingTimeInterval(1)
        }
        engine.pause()
        engine.tickNotices(at: t.addingTimeInterval(60))
        XCTAssertTrue(speech.lines.isEmpty)
    }

    func testLeavingAndEnteringCoverageIsSpokenOnceEach() throws {
        let ring = [
            mapPoint(north: -2_000, east: -2_000), mapPoint(north: 2_000, east: -2_000),
            mapPoint(north: 2_000, east: 2_000), mapPoint(north: -2_000, east: 2_000),
        ]
        let region = CoverageRegion(rings: [ring])
        let (engine, speech, _) = try makeEngine(region: region)
        var heard: [DriveNotice] = []
        engine.onNotice = { heard.append($0) }
        var t = dayMoment
        var north = 0.0
        for _ in 0..<5 {
            engine.handle(fix: fix(north: north, speed: 20, at: t), nearby: [], now: t)
            t = t.addingTimeInterval(1)
            north += 20
        }
        while north < 6_000 {
            engine.handle(fix: fix(north: north, speed: 20, at: t), nearby: [], now: t)
            t = t.addingTimeInterval(1)
            north += 20
        }
        XCTAssertEqual(heard, [.leftCoverage])
        XCTAssertEqual(engine.warningAvailability, .outsideCoverage)
        while north > 0 {
            engine.handle(fix: fix(north: north, speed: 20, course: 180, at: t), nearby: [], now: t)
            t = t.addingTimeInterval(1)
            north -= 20
        }
        XCTAssertEqual(heard, [.leftCoverage, .enteredCoverage])
        XCTAssertEqual(speech.lines, [
            "Leaving road data coverage. Curve warnings are paused.",
            "Road data is available again. Curve warnings are on.",
        ])
    }

    func testANoticeWaitsForTheNextFixWhenACurveWarningIsPlaying() throws {
        let curve = line(id: "bend", north: 300)
        let (engine, speech, _) = try makeEngine(curves: [curve])
        var t = dayMoment
        var spokenAt: [Int] = []
        for second in 0..<40 {
            let accuracy = second < 12 ? 5.0 : 5.0
            let update = engine.handle(fix: fix(north: -20 + Double(second) * 20, speed: 20, at: t, accuracy: accuracy), nearby: [curve], now: t)
            if update.prompt == .speak { spokenAt.append(second) }
            t = t.addingTimeInterval(1)
        }
        XCTAssertEqual(spokenAt.count, 1)
        XCTAssertTrue(speech.lines.allSatisfy { !$0.contains("GPS") })
    }

    // MARK: D2 sharp-turn caution

    private func hairpin(id: String = "hairpin", north: Double = 400, flags: String = SharpTurnCaution.hairpinFlag, radius: Double = 30,
                         deflection: Double = 140, roadClass: String = "County", closedLoop: Bool = false, east: Double = 0) -> Curve {
        line(id: id, north: north, east: east, length: 30, radius: radius, deflection: deflection, roadName: "Switchback Rd",
             roadClass: roadClass, flags: flags, closedLoop: closedLoop)
    }

    func testTheSharpTurnFlagDefaultsOnAndCanBeSwitchedOff() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "sharp-\(UUID().uuidString)"))
        XCTAssertTrue(SharpTurnFlag.defaultEnabled)
        XCTAssertTrue(SharpTurnFlag.isEnabled(defaults))
        defaults.set(false, forKey: SharpTurnFlag.defaultsKey)
        XCTAssertFalse(SharpTurnFlag.isEnabled(defaults))
    }

    func testOnlyAFileFlaggedHairpinQualifies() {
        XCTAssertTrue(SharpTurnCaution.qualifies(hairpin()))
        XCTAssertTrue(SharpTurnCaution.qualifies(hairpin(flags: "lt50ft_corner_or_hairpin;sparse_vertices_gt25m")))
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(flags: "")), "a flag-free bend under 50 ft has no reason to be there")
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(flags: "sparse_vertices_gt25m")))
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(flags: "closed_loop;lt50ft_corner_or_hairpin")))
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(flags: "ramp_circle_connector;lt50ft_corner_or_hairpin")))
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(closedLoop: true)))
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(roadClass: "Private")))
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(roadClass: "Ramp")))
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(deflection: 40)), "a gentle bend is not a hairpin")
        XCTAssertFalse(SharpTurnCaution.qualifies(hairpin(radius: 80)), "the numeric path owns radius 50 ft and up")
        XCTAssertFalse(canWarn(on: hairpin()), "canWarn is unchanged")
        XCTAssertFalse(canWarn(on: line(id: "tight", north: 100, radius: 30)))
        XCTAssertTrue(canWarn(on: line(id: "ok", north: 100)))
    }

    func testTheSharpTurnRoadScreensAgreeWithCanWarn() {
        var g = PRNG(state: 15_008)
        let classes = ["County", "State", "Private", "private road", "Ramp", "Municipal", "Federal", ""]
        let designs = ["Single Carriageway", "Dual Carriageway", "Frontage Road", "At-Grade Ramp", "Roundabout", "", "SC", "Slip Road"]
        for index in 0..<2_000 {
            var curve = line(id: "r\(index)", north: 100, radius: g.range(55, 400), roadClass: classes[g.int(classes.count)], closedLoop: g.flip(0.2))
            curve.roadDesign = designs[g.int(designs.count)]
            XCTAssertEqual(canWarn(on: curve), SharpTurnCaution.passesRoadScreens(curve), "case \(index) \(curve.roadClass) \(curve.roadDesign)")
        }
    }

    func testAHairpinGetsOneGenericCautionWithNoNumberInIt() {
        let updates = drive(curves: [hairpin()], speed: 15, sharp: true)
        let heard = spoken(updates)
        XCTAssertEqual(heard.count, 1)
        XCTAssertEqual(heard.first?.line, SharpTurnCaution.spokenLine)
        XCTAssertFalse(SharpTurnCaution.spokenLine.contains(where: \.isNumber))
        XCTAssertTrue(updates[heard[0].index].sharpTurnCaution)
        XCTAssertNil(updates[heard[0].index].screeningRange, "no advisory speed exists for it")
    }

    func testTheCautionComesEarlierThanTheNumericLead() {
        let updates = drive(curves: [hairpin(north: 600)], speed: 15, sharp: true, seconds: 50)
        let index = spoken(updates).first?.index ?? 0
        let metersToGo = 600 - (-20 + 15.0 * Double(index))
        XCTAssertGreaterThan(metersToGo, 100)
        XCTAssertLessThanOrEqual(metersToGo, min(450, 15 * SharpTurnCaution.leadSeconds) + 1)
    }

    func testTheCautionStaysQuietWhenFlaggedOffSlowOrNotAHairpin() {
        XCTAssertTrue(spoken(drive(curves: [hairpin()], speed: 15, sharp: false)).isEmpty)
        XCTAssertTrue(spoken(drive(curves: [hairpin()], speed: 5, sharp: true, seconds: 120)).isEmpty, "11 mph is slow enough already")
        XCTAssertTrue(spoken(drive(curves: [hairpin(flags: "")], speed: 15, sharp: true)).isEmpty)
        XCTAssertTrue(spoken(drive(curves: [hairpin(closedLoop: true)], speed: 15, sharp: true)).isEmpty)
        XCTAssertTrue(spoken(drive(curves: [hairpin(east: 300)], speed: 15, sharp: true)).isEmpty, "a hairpin on another road")
    }

    func testTheCautionNeverSpeaksLateAndNeverTwice() {
        let late = drive(curves: [hairpin(north: 60)], speed: 20, sharp: true, startNorth: 10, seconds: 20)
        XCTAssertTrue(spoken(late).isEmpty, "closer than the minimum warning: silent, not late")
        let again = drive(curves: [hairpin(north: 400)], speed: 15, sharp: true, seconds: 80)
        XCTAssertEqual(spoken(again).count, 1)
    }

    func testTheSharpTurnPathAddsNothingElseToTheNumericEngine() {
        var g = PRNG(state: 15_007)
        for trial in 0..<150 {
            var curves: [Curve] = []
            var north = g.range(150, 350)
            for item in 0..<(1 + g.int(3)) {
                curves.append(line(id: "c\(item)", north: north, east: g.range(-6, 6), radius: g.range(55, 800), roadName: "Rd \(g.int(2))"))
                north += g.range(60, 500)
            }
            if g.flip(0.6) {
                curves.append(hairpin(id: "h", north: g.range(300, 900), east: g.range(-8, 8)))
            }
            let speed = g.range(4, 30)
            let off = drive(curves: curves, speed: speed, sharp: false, seconds: 70)
            let on = drive(curves: curves, speed: speed, sharp: true, seconds: 70)
            for (index, pair) in zip(off, on).enumerated() {
                let note = "trial \(trial) fix \(index)"
                XCTAssertEqual(pair.0.matchedCurveID, pair.1.matchedCurveID, note)
                XCTAssertEqual(pair.0.screeningRange, pair.1.screeningRange, note)
                XCTAssertEqual(pair.0.advisoryNotice, pair.1.advisoryNotice, note)
                XCTAssertEqual(pair.0.lookAheadMeters, pair.1.lookAheadMeters, note)
                if pair.0.prompt != pair.1.prompt || pair.0.spokenLine != pair.1.spokenLine {
                    XCTAssertTrue(pair.1.sharpTurnCaution, "\(note): a difference must be the caution")
                    XCTAssertNil(pair.0.prompt, "\(note): the caution never replaces a numeric warning")
                    XCTAssertEqual(pair.1.spokenLine, SharpTurnCaution.spokenLine, note)
                } else {
                    XCTAssertFalse(pair.1.sharpTurnCaution, note)
                }
            }
        }
    }

    func testTheEngineSpeaksTheCautionThroughTheSameChannel() throws {
        let (engine, speech, _) = try makeEngine(curves: [hairpin()])
        var t = dayMoment
        for second in 0..<40 {
            engine.handle(fix: fix(north: -20 + 15 * Double(second), speed: 15, at: t), nearby: [hairpin()], now: t)
            t = t.addingTimeInterval(1)
        }
        XCTAssertEqual(speech.lines, [SharpTurnCaution.spokenLine])
        XCTAssertEqual(speech.taps, 1)
    }

    func testTheSharpTurnCautionHonorsTheTeenAndMutedGates() throws {
        let (teen, speech, _) = try makeEngine(curves: [hairpin()], mode: .under18)
        var t = dayMoment
        for second in 0..<40 {
            teen.handle(fix: fix(north: -20 + 15 * Double(second), speed: 15, at: t), nearby: [hairpin()], now: t)
            t = t.addingTimeInterval(1)
        }
        XCTAssertEqual(speech.lines, [SharpTurnCaution.spokenLine], "teen trips are audio-only and still hear it")
    }

    func testEveryEngineContextSentenceHasASpanishCatalogEntry() throws {
        let root = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RydAR/Localizable.xcstrings")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: root)) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])
        var sentences: [String] = []
        for profile in VehicleProfile.allCases { sentences += [profile.title, profile.detail, profile.footer] }
        for level in AlertLevel.allCases { sentences += [level.title, level.detail] }
        let notices: [DriveNotice] = [.gpsLost, .gpsRestored, .leftCoverage, .enteredCoverage]
        for notice in notices { sentences += [notice.screenLine] + (notice.spokenLine.map { [$0] } ?? []) }
        for paused in [true, false] {
            for availability in [WarningAvailability.waitingForLocation, .initialFixUnavailable, .on, .gpsLost, .outsideCoverage] {
                sentences.append(warningStatusLine(paused: paused, availability: availability))
            }
        }
        sentences.append(SharpTurnCaution.spokenLine)
        for sentence in sentences {
            let entry = try XCTUnwrap(strings[sentence], "no catalog entry for \(sentence)")
            let spanish = ((entry["localizations"] as? [String: Any])?["es"] as? [String: Any])?["stringUnit"] as? [String: Any]
            XCTAssertFalse((spanish?["value"] as? String ?? "").isEmpty, "no Spanish for \(sentence)")
        }
    }
}
