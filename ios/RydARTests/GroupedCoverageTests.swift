import Foundation
import XCTest
@testable import RydAR

/// WS21. A grouped cue ("Curves ahead for the next N feet, keep it under X") marks every bend in the group as
/// warned, so none of them speaks again. The distance the driver hears must therefore reach the far end of
/// every bend in the group. Haden Rd in the simulator said "400 feet" for a 17 mph bend that ran from about
/// 429 to 526 feet ahead. This file also runs on Linux in tools/replay.
final class GroupedCoverageTests: XCTestCase {
    func testBlueRidgeExtendsOnlyMeasuredSpeechOnTheConfirmedApproach() {
        let stretch = [
            CurveApproach(id: "37021-17-232286", distanceMeters: 124, advisoryMPH: 12, reachMeters: 141),
            CurveApproach(id: "37021-17-232285", distanceMeters: 151, advisoryMPH: 8, reachMeters: 167),
        ]
        let fix = LocationFix(
            latitude: 35.45851477, longitude: -82.65810655, speedMps: 8, speedAccuracyMps: 1,
            courseDegrees: 277, horizontalAccuracyMeters: 5, timestamp: PlatformFixtures.date(hour: 14)
        )
        var copy = SpokenCopy(language: .english, speedUnits: .imperial, distanceUnits: .imperial,
                              locale: Locale(identifier: "en-US"))
        let baseline = CurveAlerts.warning(stretch: stretch, copy: copy)
        XCTAssertEqual(baseline.line, "Curves ahead for the next 550 feet, keep it under 8 mph.")
        let extended = CurveAlerts.warning(stretch: stretch, at: fix, copy: copy)
        XCTAssertEqual(extended.line, baseline.line.replacingOccurrences(of: "550 feet", with: "800 feet"))
        XCTAssertEqual(extended.endMeters, baseline.endMeters)
        var invalid = fix
        invalid.courseDegrees = 97
        XCTAssertEqual(CurveAlerts.warning(stretch: stretch, at: invalid, copy: copy).line, baseline.line)
        invalid = fix
        invalid.longitude += 0.001
        XCTAssertEqual(CurveAlerts.warning(stretch: stretch, at: invalid, copy: copy).line, baseline.line)
        invalid = fix
        invalid.horizontalAccuracyMeters = 20
        XCTAssertEqual(CurveAlerts.warning(stretch: stretch, at: invalid, copy: copy).line, baseline.line)
        XCTAssertEqual(CurveAlerts.warning(stretch: stretch, counted: true, at: fix, copy: copy).line,
                       CurveAlerts.warning(stretch: stretch, counted: true, copy: copy).line)
        copy.language = .spanish
        let spanish = CurveAlerts.warning(stretch: stretch, at: fix, copy: copy)
        XCTAssertEqual(spanish.line, "Curvas adelante durante 800 pies. Mantenga menos de 8 millas por hora.")
        XCTAssertEqual(spanish.endMeters, baseline.endMeters)
        copy.speedUnits = .metric
        XCTAssertEqual(CurveAlerts.warning(stretch: stretch, at: fix, copy: copy).line,
                       CurveAlerts.warning(stretch: stretch, copy: copy).line)
    }

    private func heardMeters(_ line: String) -> Double? {
        if line.contains("quarter mile") { return 402.336 }
        if line.contains("half mile") { return 804.672 }
        let words = line.split(separator: " ")
        guard let index = words.firstIndex(where: { $0.hasPrefix("feet") }), index > 0, let feet = Double(words[index - 1]) else { return nil }
        return feet * 0.3048
    }

    private func farthest(_ curve: Curve, from fix: LocationFix) -> Double {
        curve.coordinates.map {
            Geo.distanceMeters(fromLat: fix.latitude, fromLon: fix.longitude, toLat: $0.latitude, toLon: $0.longitude)
        }.max() ?? 0
    }

    func testAGroupedCueReachesTheFarEndOfEveryBendItMarksWarned() throws {
        let sharp = PlatformFixtures.curve(id: "sharp", north: 300, length: 40, radius: 60)
        let gentle = PlatformFixtures.curve(id: "gentle", north: 360, length: 60, radius: 160)
        let curves = [sharp, gentle]
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = PlatformFixtures.date(hour: 14)
        var grouped = 0
        var warned = Set<String>()
        var north = 0.0
        var second = 0.0
        while north < 300 {
            let fix = PlatformFixtures.fix(north: north, speed: 15, at: start.addingTimeInterval(second))
            let update = matcher.ingest(fix: fix, nearby: curves, now: fix.timestamp)
            if update.prompt == .speak, let line = update.spokenLine {
                warned.formUnion(update.warnedCurves.map(\.curveID))
                if update.warnedCurves.count >= 2 {
                    grouped += 1
                    let heard = try XCTUnwrap(heardMeters(line), line)
                    for member in update.warnedCurves {
                        let curve = try XCTUnwrap(curves.first { $0.id == member.curveID })
                        XCTAssertGreaterThanOrEqual(heard, farthest(curve, from: fix),
                                                    "\(line) stops short of the end of \(member.curveID) at \(north) m")
                    }
                }
            }
            north += 15
            second += 1
        }
        XCTAssertEqual(grouped, 1, "the two bends share one cue")
        XCTAssertEqual(warned, ["sharp", "gentle"])
    }

    func testSwitchbackMemberGetsItsOwnWarningBeforeEntry() throws {
        let first = PlatformFixtures.curve(id: "first", north: 100, length: 30, radius: 60)
        let later = PlatformFixtures.curve(id: "later", north: 300, length: 40, radius: 60)
        let curves = [first, later]
        let route = stride(from: 0, through: 150, by: 15).map { ($0, 0, 0) }
            + stride(from: 15, through: 75, by: 15).map { (150, $0, 90) }
            + stride(from: 165, through: 210, by: 15).map { ($0, 75, 0) }
            + stride(from: 60, through: 0, by: -15).map { (210, $0, 270) }
            + stride(from: 225, through: 300, by: 15).map { ($0, 0, 0) }
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = PlatformFixtures.date(hour: 14)
        var cues: [(station: Double, fix: LocationFix, line: String, ids: [String])] = []
        for (index, (north, east, course)) in route.enumerated() {
            var fix = PlatformFixtures.fix(north: Double(north), speed: 14, at: start.addingTimeInterval(Double(index) * 15 / 14))
            fix.longitude += Double(east) / Geo.metersPerDegreeLongitude(PlatformFixtures.baseLat)
            fix.courseDegrees = Double(course)
            let update = matcher.ingest(fix: fix, nearby: curves, now: fix.timestamp)
            if let line = update.spokenLine {
                let ids = update.warnedCurves.map(\.curveID)
                let words = line.split(separator: " ")
                let mph = try XCTUnwrap(words.firstIndex(where: { $0.hasPrefix("mph") }))
                let speed = try XCTUnwrap(Int(words[mph - 1]))
                for curve in curves where ids.contains(curve.id) {
                    let advisory = advisorySpeedMPH(screeningRange(radiusFeet: curve.radiusFeet, surface: curve.surface, tread: .unsure))
                    XCTAssertLessThanOrEqual(speed, advisory)
                }
                cues.append((Double(index * 15), fix, line, ids))
            }
        }
        let group = try XCTUnwrap(cues.first)
        XCTAssertEqual(group.ids, [first.id, later.id])
        XCTAssertEqual(group.line, "Curves ahead for the next quarter mile, keep it under 10 mph.")
        let entryStation = Double((route.count - 1) * 15)
        let heard = try XCTUnwrap(heardMeters(group.line))
        XCTAssertLessThan(heard, entryStation - group.station)
        XCTAssertEqual(cues.dropFirst().map(\.ids), [[later.id]])
        if let followUp = cues.dropFirst().first {
            XCTAssertEqual(followUp.line, "Slow to 10 mph for the curve ahead.")
            XCTAssertLessThan(followUp.station, entryStation)
            let remaining = Geo.distanceToCurve(latitude: followUp.fix.latitude, longitude: followUp.fix.longitude, curve: later)
            XCTAssertGreaterThan(followUp.station - group.station + remaining, heard)
        }
    }

    func testFasterGroupedMemberWaitsUntilTheSlowerBendIsPassed() throws {
        let slower = PlatformFixtures.curve(id: "slower", north: 120, length: 120, radius: 60)
        let faster = PlatformFixtures.curve(id: "faster", north: 345, length: 30, radius: 160)
        let start = PlatformFixtures.date(hour: 14)
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        var groupSpoke = false
        var slowerCompleted = false
        var fasterSpoke = false
        for (index, north) in stride(from: 0.0, through: 310.0, by: 10).enumerated() {
            let fix = PlatformFixtures.fix(north: north, speed: 20, at: start.addingTimeInterval(Double(index)))
            let update = matcher.ingest(fix: fix, nearby: [slower, faster], now: fix.timestamp)
            slowerCompleted = slowerCompleted || update.completed.contains { $0.curveID == slower.id }
            let ids = update.warnedCurves.map(\.curveID)
            if ids == [slower.id, faster.id] {
                XCTAssertEqual(update.spokenLine, "Curves ahead for the next quarter mile, keep it under 10 mph.")
                groupSpoke = true
            }
            if ids == [faster.id] {
                XCTAssertTrue(slowerCompleted, "A faster cue fired at \(north) m while the slower member was pending")
                XCTAssertEqual(update.spokenLine, "Slow to \(advisorySpeedMPH(screeningRange(radiusFeet: faster.radiusFeet, surface: faster.surface))) mph for the curve ahead.")
                fasterSpoke = true
            }
        }
        XCTAssertTrue(groupSpoke)
        XCTAssertTrue(slowerCompleted)
        XCTAssertTrue(fasterSpoke)
    }

    func testNewGroupKeepsTheSlowerAdvisoryOfAnUnreachedGroup() throws {
        let earlier = PlatformFixtures.curve(id: "earlier", north: 110, length: 30, radius: 60)
        let pending = PlatformFixtures.curve(id: "pending", north: 240, length: 30, radius: 60)
        let later = PlatformFixtures.curve(id: "later", north: 130, length: 30, radius: 220)
        let last = PlatformFixtures.curve(id: "last", north: 170, length: 30, radius: 220)
        let start = PlatformFixtures.date(hour: 14)
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        var cues: [(Int, TripUpdate)] = []
        for index in 0..<5 {
            let fix = PlatformFixtures.fix(north: Double(index) * 15, speed: 20, at: start.addingTimeInterval(Double(index)))
            let nearby = index < 3 ? [earlier, pending] : [earlier, pending, later, last]
            let update = matcher.ingest(fix: fix, nearby: nearby, now: fix.timestamp)
            if update.prompt == .speak { cues.append((index, update)) }
        }
        XCTAssertEqual(cues.map(\.0), [2, 3])
        XCTAssertEqual(cues.map { $0.1.warnedCurves.map(\.curveID) }, [[earlier.id, pending.id], [later.id, last.id]])
        XCTAssertTrue(try XCTUnwrap(cues.last?.1.spokenLine).hasSuffix("keep it under 10 mph."))
    }

    func testGroupCoverageUsesTheDistanceNamedByTheFormatter() {
        let imperial = SpokenCopy(language: .english, speedUnits: .imperial, distanceUnits: .imperial, locale: Locale(identifier: "en_US"))
        let metric = SpokenCopy(language: .spanish, speedUnits: .imperial, distanceUnits: .metric, locale: Locale(identifier: "es_US"))
        for (input, expected) in [(20.0, 30.48), (160.35, 167.64), (310, 402.336), (420, 804.672),
                                   (900, 965.6064), (1500, 1609.344)] {
            XCTAssertEqual(imperial.groupedWarningDetails(limitMPH: 10, endMeters: input).endMeters, expected, accuracy: 0.0001)
        }
        for (input, expected) in [(20.0, 100.0), (510, 550), (900, 900), (950, 1000), (1010, 1100)] {
            XCTAssertEqual(metric.groupedWarningDetails(limitMPH: 10, endMeters: input).endMeters, expected, accuracy: 0.0001)
        }
    }

    func testTheHeardRangeIsNeverShorterThanTheReachItWasGiven() {
        let copy = SpokenCopy(language: .english, speedUnits: .imperial, distanceUnits: .imperial, locale: Locale(identifier: "en_US"))
        let metric = SpokenCopy(language: .english, speedUnits: .metric, distanceUnits: .metric, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(copy.groupedWarning(limitMPH: 10, endMeters: 160.35),
                       "Curves ahead for the next 550 feet, keep it under 10 mph.")
        XCTAssertEqual(copy.groupedWarning(limitMPH: 10, endMeters: 120.5),
                       "Curves ahead for the next 400 feet, keep it under 10 mph.")
        XCTAssertEqual(copy.groupedWarning(limitMPH: 20, endMeters: 800),
                       "Curves ahead for the next half mile, keep it under 20 mph.")
        XCTAssertEqual(copy.groupedWarning(limitMPH: 20, endMeters: 900),
                       "Curves ahead for the next 0.6 miles, keep it under 20 mph.")
        XCTAssertEqual(copy.groupedWarning(limitMPH: 20, endMeters: 420),
                       "Curves ahead for the next half mile, keep it under 20 mph.")
        XCTAssertEqual(metric.groupedWarning(limitMPH: 20, endMeters: 510).contains("550 meters"), true)
        XCTAssertEqual(metric.groupedWarning(limitMPH: 20, endMeters: 1010).contains("1.1 kilometers"), true)
    }
}
