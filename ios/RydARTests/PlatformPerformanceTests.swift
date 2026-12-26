import XCTest
@testable import RydAR

/// Gap E5: CPU cost per location fix and per power-policy decision. The numbers print as RYDAR-PERF lines;
/// the CI workflow copies them out of the xcodebuild log. The limits are loose guards, not benchmarks.
final class PlatformPerformanceTests: XCTestCase {
    private func cpuMicroseconds(_ body: () -> Void) -> Double {
        let start = clock()
        body()
        return Double(clock() - start) / Double(CLOCKS_PER_SEC) * 1e6
    }

    func testCPUTimePerFixThroughTheEngine() throws {
        let (engine, _, _) = try makePlatformEngine()
        try engine.beginTrip(driverMode: .adult, startSensors: false)
        let curves = [
            PlatformFixtures.curve(id: "a", north: 300, radius: 120),
            PlatformFixtures.curve(id: "b", north: 900, radius: 180),
            PlatformFixtures.curve(id: "c", north: 1_500, radius: 90),
        ]
        let start = PlatformFixtures.date(hour: 14)
        let fixes = 2_000
        let micros = cpuMicroseconds {
            for index in 0..<fixes {
                let when = start.addingTimeInterval(Double(index))
                engine.handle(fix: PlatformFixtures.fix(north: Double(index % 1_800) * 1.0, speed: 20, at: when), nearby: curves, now: when)
            }
        }
        let perFix = micros / Double(fixes)
        print("RYDAR-PERF engine_handle_cpu_us_per_fix=\(String(format: "%.1f", perFix)) fixes=\(fixes)")
        XCTAssertLessThan(perFix, 5_000)
    }

    func testLongRouteForecastKeepsSeparatePairsOfBends() {
        let pairs = 1_000
        let bends = (0..<(2 * pairs)).map { i -> RouteBend in
            let entry = Double(i / 2 + 1) * 600 + Double(i % 2) * 100
            let curve = PlatformFixtures.curve(id: "b\(i)", north: entry, radius: i.isMultiple(of: 2) ? 200 : 150)
            return RouteBend(curve: curve, entryMeters: entry, exitMeters: entry + 40, forward: true)
        }
        let route = RouteTrack(
            name: "Pairs",
            points: (0...(pairs + 1)).map {
                RouteTrack.Point(
                    latitude: PlatformFixtures.baseLat + Double($0) * 600 / Geo.metersPerDegreeLatitude,
                    longitude: PlatformFixtures.baseLon)
            })
        var brief: CurveBrief?
        let micros = cpuMicroseconds {
            brief = BendAhead.forecast(
                bends, routeName: route.name, routeMeters: route.lengthMeters,
                settings: .init(), route: route)
        }
        print("RYDAR-PERF forecast_cpu_us=\(micros) bends=\(bends.count)")
        XCTAssertEqual(brief?.expectedCues, pairs)
        XCTAssertEqual(brief?.bends.last?.cue, .coveredBy(id: bends[bends.count - 2].id))
        XCTAssertLessThan(micros, 500_000)
    }

    func testCPUTimeOfThePowerPolicyPerFix() {
        var monitor = IdleTripMonitor()
        var throttle = HUDThrottle()
        let start = Date(timeIntervalSince1970: 1_000)
        let count = 200_000
        var published = 0
        let micros = cpuMicroseconds {
            for index in 0..<count {
                let when = start.addingTimeInterval(Double(index) * 0.5)
                _ = monitor.note(speedMps: index % 7 == 0 ? 3 : -1, stationary: true, latitude: 36, longitude: -94, at: when)
                if throttle.shouldPublish(now: when, minInterval: 2, key: "k\(index % 5)", urgent: false) { published += 1 }
            }
        }
        let perFix = micros / Double(count)
        print("RYDAR-PERF power_policy_cpu_us_per_fix=\(String(format: "%.3f", perFix)) published=\(published)/\(count)")
        XCTAssertLessThan(perFix, 50)
    }

    func testPowerPolicyMeasuredByXCTest() {
        var monitor = IdleTripMonitor()
        let start = Date(timeIntervalSince1970: 1_000)
        measure(metrics: [XCTCPUMetric()]) {
            for index in 0..<50_000 {
                _ = monitor.note(speedMps: -1, stationary: true, latitude: 36, longitude: -94, at: start.addingTimeInterval(Double(index)))
            }
        }
    }
}
