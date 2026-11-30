import Foundation
import XCTest
@testable import RydAR

/// WS21. A grouped cue ("Curves ahead for the next N feet, keep it under X") marks every bend in the group as
/// warned, so none of them speaks again. The distance the driver hears must therefore reach the far end of
/// every bend in the group. Haden Rd in the simulator said "400 feet" for a 17 mph bend that ran from about
/// 429 to 526 feet ahead. This file also runs on Linux in tools/replay.
final class GroupedCoverageTests: XCTestCase {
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
