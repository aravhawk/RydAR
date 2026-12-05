import XCTest
import Foundation
@testable import RydAR

/// G3: matching accuracy on synthetic scenarios and on a replay of real Arkansas curves.
/// Set RYDAR_WS15_REPORT to a file path to write the measured tables as markdown.
final class MatchAccuracyTests: XCTestCase {
    typealias PRNG = PersonalizationTests.PRNG

    private let baseLat = 36.0
    private let baseLon = -94.0
    private let origin = Date(timeIntervalSince1970: 1_792_000_000)

    private func gaussian(_ g: inout PRNG) -> Double {
        let u = max(1e-12, g.unit())
        let v = g.unit()
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }

    private func point(north: Double, east: Double) -> MapPoint {
        MapPoint(
            longitude: baseLon + east / Geo.metersPerDegreeLongitude(baseLat),
            latitude: baseLat + north / Geo.metersPerDegreeLatitude
        )
    }

    private func curve(id: String, from start: (north: Double, east: Double), to end: (north: Double, east: Double), name: String) -> Curve {
        var points: [MapPoint] = []
        let length = hypot(end.north - start.north, end.east - start.east)
        let steps = max(1, Int((length / 10).rounded()))
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            points.append(point(north: start.north + (end.north - start.north) * t, east: start.east + (end.east - start.east) * t))
        }
        return Curve(
            id: id, county: "Benton", roadName: name, surface: .paved, radiusFeet: 120, deflectionDegrees: 45,
            qualityFlags: "", roadClass: "County", roadDesign: "Single Carriageway", closedLoop: false,
            latitude: points[0].latitude, longitude: points[0].longitude,
            minLatitude: points.map(\.latitude).min() ?? baseLat, maxLatitude: points.map(\.latitude).max() ?? baseLat,
            minLongitude: points.map(\.longitude).min() ?? baseLon, maxLongitude: points.map(\.longitude).max() ?? baseLon,
            coordinates: points
        )
    }

    // MARK: Synthetic scenarios

    /// True when any numeric warning played. The car drives straight north on its own road.
    private func warned(_ curves: [Curve], speed: Double, courseSigma: Double, guarded: Bool, seed: UInt64) -> Bool {
        var g = PRNG(state: seed)
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        matcher.crossingGuardEnabled = guarded
        for second in 0..<80 {
            let moment = origin.addingTimeInterval(Double(second))
            let north = -480 + speed * Double(second)
            if north > 700 { break }
            let course = (courseSigma * gaussian(&g)).truncatingRemainder(dividingBy: 360)
            let fix = LocationFix(
                latitude: baseLat + (north + 2.5 * gaussian(&g)) / Geo.metersPerDegreeLatitude,
                longitude: baseLon + (2.5 * gaussian(&g)) / Geo.metersPerDegreeLongitude(baseLat),
                speedMps: speed, speedAccuracyMps: 1,
                courseDegrees: course < 0 ? course + 360 : course,
                horizontalAccuracyMeters: 5, timestamp: moment
            )
            if matcher.ingest(fix: fix, nearby: curves, now: moment).prompt == .speak { return true }
        }
        return false
    }

    private func rate(_ cases: Int, courseSigma: Double, guarded: Bool, build: (inout PRNG) -> ([Curve], Double)) -> Double {
        var g = PRNG(state: 42)
        var hits = 0
        for index in 0..<cases {
            let (curves, speed) = build(&g)
            if warned(curves, speed: speed, courseSigma: courseSigma, guarded: guarded, seed: 42 &+ UInt64(index) &* 7919) { hits += 1 }
        }
        return Double(hits) / Double(cases)
    }

    private var onRoad: (inout PRNG) -> ([Curve], Double) {
        { g in ([self.curve(id: "own", from: (380, 0), to: (420, 0), name: "Own Rd")], g.range(14, 25)) }
    }

    private func parallel(_ low: Double, _ high: Double) -> (inout PRNG) -> ([Curve], Double) {
        { g in
            let offset = g.range(low, high) * (g.flip() ? 1 : -1)
            return ([self.curve(id: "side", from: (380, offset), to: (420, offset), name: "Frontage Rd")], g.range(14, 25))
        }
    }

    private func crossing(angle: Double) -> (inout PRNG) -> ([Curve], Double) {
        { g in
            let radians = angle * .pi / 180
            let dn = 30 * cos(radians)
            let de = 30 * sin(radians)
            return ([self.curve(id: "cross", from: (400 - dn, -de), to: (400 + dn, de), name: "Cross Rd")], g.range(14, 25))
        }
    }

    func testMeasuredSyntheticMatchingBeforeAndAfter() throws {
        let cases = 150
        var rows = [
            "| scenario | course noise (deg) | warns, guard off | warns, guard on |",
            "|---|---|---|---|",
        ]
        struct Scenario { var name: String; var build: (inout PRNG) -> ([Curve], Double); var shouldWarn: Bool }
        var scenarios = [Scenario(name: "own road, curve ahead (should warn)", build: onRoad, shouldWarn: true)]
        scenarios.append(Scenario(name: "parallel road 20-35 m away (should stay quiet)", build: parallel(20, 35), shouldWarn: false))
        scenarios.append(Scenario(name: "parallel road 35-60 m away (should stay quiet)", build: parallel(35, 60), shouldWarn: false))
        for angle in [5.0, 15.0, 25.0, 35.0, 45.0, 55.0, 65.0, 75.0, 85.0] {
            scenarios.append(Scenario(name: "crossing road or overpass at \(Int(angle)) deg (should stay quiet)", build: crossing(angle: angle), shouldWarn: false))
        }
        var trueOff: [Double: Double] = [:]
        var trueOn: [Double: Double] = [:]
        var falseOff: [String: Double] = [:]
        var falseOn: [String: Double] = [:]
        for scenario in scenarios {
            for sigma in [0.0, 6.0] {
                let off = rate(cases, courseSigma: sigma, guarded: false, build: scenario.build)
                let on = rate(cases, courseSigma: sigma, guarded: true, build: scenario.build)
                rows.append("| \(scenario.name) | \(Int(sigma)) | \(String(format: "%.1f%%", off * 100)) | \(String(format: "%.1f%%", on * 100)) |")
                if scenario.shouldWarn {
                    trueOff[sigma] = off
                    trueOn[sigma] = on
                } else {
                    falseOff["\(scenario.name)|\(sigma)"] = off
                    falseOn["\(scenario.name)|\(sigma)"] = on
                }
            }
        }
        let table = rows.joined(separator: "\n")
        print("MATCH-ACCURACY-SYNTHETIC\n" + table)
        Self.append(table, title: "Synthetic scenarios (150 seeded drives per cell)")
        XCTAssertEqual(trueOff[0], 1.0, "clean course: the true curve always warns")
        XCTAssertEqual(trueOn[0], 1.0)
        XCTAssertGreaterThanOrEqual(trueOn[6] ?? 0, trueOff[6] ?? 1, "the guard never loses a true warning on the synthetic road")
        for (key, value) in falseOn {
            XCTAssertLessThanOrEqual(value, falseOff[key] ?? 0, "the guard never adds a warning: \(key)")
        }
        for angle in [65.0, 75.0, 85.0] {
            let key = "crossing road or overpass at \(Int(angle)) deg (should stay quiet)|0.0"
            XCTAssertEqual(falseOn[key], 0, "a clean crossing at \(angle) degrees is not matched with the guard on")
        }
    }

    private static func append(_ text: String, title: String) {
        guard let path = ProcessInfo.processInfo.environment["RYDAR_WS15_REPORT"] else { return }
        let block = "### \(title)\n\n\(text)\n\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(block.utf8))
            try? handle.close()
        } else {
            try? block.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    // MARK: Real Arkansas curves

    private struct Path {
        var points: [(north: Double, east: Double)]
    }

    /// A straight run-up along the first line, the curve's own vertices, and a straight run-out.
    private func fixes(along curve: Curve, reversed: Bool, speed: Double) -> [LocationFix] {
        var coordinates = curve.coordinates
        if reversed { coordinates.reverse() }
        let lat0 = coordinates[0].latitude
        let lon0 = coordinates[0].longitude
        let scale = Geo.metersPerDegreeLongitude(lat0)
        var local = coordinates.map { (east: ($0.longitude - lon0) * scale, north: ($0.latitude - lat0) * Geo.metersPerDegreeLatitude) }
        func unit(_ a: (east: Double, north: Double), _ b: (east: Double, north: Double)) -> (east: Double, north: Double) {
            let length = max(1e-6, hypot(b.east - a.east, b.north - a.north))
            return ((b.east - a.east) / length, (b.north - a.north) / length)
        }
        let head = unit(local[0], local[1])
        let tail = unit(local[local.count - 2], local[local.count - 1])
        local.insert((-head.east * 450, -head.north * 450), at: 0)
        let end = local[local.count - 1]
        local.append((end.east + tail.east * 150, end.north + tail.north * 150))
        var distances = [0.0]
        for index in 1..<local.count {
            distances.append(distances[index - 1] + hypot(local[index].east - local[index - 1].east, local[index].north - local[index - 1].north))
        }
        var out: [LocationFix] = []
        var travelled = 0.0
        var second = 0
        while travelled < (distances.last ?? 0) {
            var segment = 1
            while segment < distances.count - 1, distances[segment] < travelled { segment += 1 }
            let a = local[segment - 1]
            let b = local[segment]
            let span = max(1e-6, distances[segment] - distances[segment - 1])
            let t = min(1, max(0, (travelled - distances[segment - 1]) / span))
            let east = a.east + (b.east - a.east) * t
            let north = a.north + (b.north - a.north) * t
            var course = atan2(b.east - a.east, b.north - a.north) * 180 / .pi
            if course < 0 { course += 360 }
            out.append(LocationFix(
                latitude: lat0 + north / Geo.metersPerDegreeLatitude, longitude: lon0 + east / scale,
                speedMps: speed, speedAccuracyMps: 1, courseDegrees: course, horizontalAccuracyMeters: 5,
                timestamp: origin.addingTimeInterval(Double(second))
            ))
            travelled += speed
            second += 1
        }
        return out
    }

    func testTheGuardNeverLosesATrueWarningOnRealArkansasCurves() throws {
        let url = try StudyEndToEndTests.curvesURL()
        let store = try XCTUnwrap(SQLiteCurveStore(databaseURL: url))
        let windows: [(Double, Double)] = [(36.2, -94.1), (35.3, -93.0), (34.7, -92.3), (33.6, -93.6), (35.8, -90.7), (34.2, -91.9)]
        var sample: [Curve] = []
        for (lat, lon) in windows {
            let found = store.curves(minLatitude: lat - 0.04, maxLatitude: lat + 0.04, minLongitude: lon - 0.04, maxLongitude: lon + 0.04, limit: 400, includeCoordinates: true)
            sample += found.filter { canWarn(on: $0) && $0.coordinates.count >= 4 }.prefix(60)
        }
        XCTAssertGreaterThan(sample.count, 200, "the replay needs real curves to run on")

        var runs = 0
        var truthLost = 0
        var truthWarnedOff = 0
        var warningsOff = 0
        var warningsOn = 0
        var extraOn = 0
        var drivesWithNewCurves = 0
        var tangentErrors: [Double] = []
        for curve in sample {
            for reversed in [false, true] {
                let path = fixes(along: curve, reversed: reversed, speed: 20)
                guard path.count > 5 else { continue }
                runs += 1
                var off = TripMatcher()
                off.begin(driverMode: .adult)
                var on = TripMatcher()
                on.begin(driverMode: .adult)
                on.crossingGuardEnabled = true
                var truthOff = false
                var truthOn = false
                var curvesOff: Set<String> = []
                var curvesOn: Set<String> = []
                for fix in path {
                    let nearby = store.curves(nearLatitude: fix.latitude, longitude: fix.longitude, radiusMeters: 450)
                        .filter { Geo.distanceToCurve(latitude: fix.latitude, longitude: fix.longitude, curve: $0) <= 450 }
                    let a = off.ingest(fix: fix, nearby: nearby, now: fix.timestamp)
                    let b = on.ingest(fix: fix, nearby: nearby, now: fix.timestamp)
                    if a.prompt == .speak {
                        warningsOff += 1
                        if a.warnedCurves.contains(where: { $0.curveID == curve.id }) { truthOff = true }
                        curvesOff.formUnion(a.warnedCurves.map(\.curveID))
                    }
                    if b.prompt == .speak {
                        warningsOn += 1
                        if b.warnedCurves.contains(where: { $0.curveID == curve.id }) { truthOn = true }
                        curvesOn.formUnion(b.warnedCurves.map(\.curveID))
                        if a.prompt != .speak { extraOn += 1 }
                    }
                    let sight = Geo.sight(latitude: fix.latitude, longitude: fix.longitude, courseDegrees: fix.courseDegrees, curve: curve)
                    if sight.distanceMeters >= DriveRules.onCurveMeters, sight.distanceMeters <= 450, sight.headingError <= 25 {
                        tangentErrors.append(sight.tangentError)
                    }
                }
                if truthOff { truthWarnedOff += 1 }
                if truthOff, !truthOn { truthLost += 1 }
                if !curvesOn.subtracting(curvesOff).isEmpty { drivesWithNewCurves += 1 }
            }
        }
        tangentErrors.sort()
        func percentile(_ p: Double) -> Double { tangentErrors.isEmpty ? 0 : tangentErrors[min(tangentErrors.count - 1, Int(Double(tangentErrors.count) * p))] }
        let summary = """
        | measure | value |
        |---|---|
        | real Arkansas curves driven | \(sample.count) (each both ways, 20 m/s, clean GPS) |
        | drives | \(runs) |
        | drives where the true curve warned, guard off | \(truthWarnedOff) |
        | drives where the guard lost the true curve's warning | \(truthLost) |
        | warnings spoken, guard off | \(warningsOff) |
        | warnings spoken, guard on | \(warningsOn) |
        | fixes where the guard speaks and the base does not (timing and grouping shifts) | \(extraOn) |
        | drives where the guard warns about a curve the base never warned about | \(drivesWithNewCurves) |
        | tangent error on true approaches, 30 to 450 m out: p50, p90, p99, max | \(String(format: "%.0f, %.0f, %.0f, %.0f", percentile(0.5), percentile(0.9), percentile(0.99), tangentErrors.last ?? 0)) degrees (\(tangentErrors.count) fixes) |
        """
        print("MATCH-ACCURACY-ARKANSAS\n" + summary)
        Self.append(summary, title: "Replay of real Arkansas curves")
        XCTAssertEqual(truthLost, 0, "the guard must not silence the warning of a curve the car is really on")
        XCTAssertLessThanOrEqual(drivesWithNewCurves, 5, "a lock freed from a crossing curve can let a real neighbour speak, but that stays rare")
        XCTAssertLessThan(warningsOn, warningsOff, "the guard removes the crossing-road warnings the base engine gives")
        XCTAssertLessThanOrEqual(percentile(0.99), CrossingGuard.maxTangentErrorDegrees)
    }

    // MARK: Guard properties

    func testTheGuardDecisionIsMonotoneInTangentError() {
        var g = PRNG(state: 15_103)
        for _ in 0..<5_000 {
            let distance = g.range(0, 450)
            let low = g.range(0, 180)
            let high = low + g.range(0, 180 - low)
            if CrossingGuard.keepsMatch(distanceMeters: distance, tangentError: high) {
                XCTAssertTrue(CrossingGuard.keepsMatch(distanceMeters: distance, tangentError: low))
            }
        }
        XCTAssertTrue(CrossingGuard.keepsMatch(distanceMeters: 10, tangentError: 90), "inside the on-curve distance the base rule decides")
        XCTAssertFalse(CrossingGuard.keepsMatch(distanceMeters: 200, tangentError: 90))
        XCTAssertTrue(CrossingGuard.keepsMatch(distanceMeters: 200, tangentError: 20))
    }

    func testTheGuardShipsOffAndSwitchesOn() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "crossing-\(UUID().uuidString)"))
        XCTAssertFalse(CrossingGuard.defaultEnabled)
        XCTAssertFalse(CrossingGuard.isEnabled(defaults))
        defaults.set(true, forKey: CrossingGuard.defaultsKey)
        XCTAssertTrue(CrossingGuard.isEnabled(defaults))
    }

    func testSightReportsTheTangentErrorEitherWayAlongTheLine() {
        let line = curve(id: "east-west", from: (100, -50), to: (100, 50), name: "Rd")
        let north = Geo.sight(latitude: baseLat, longitude: baseLon, courseDegrees: 0, curve: line)
        XCTAssertEqual(north.tangentError, 90, accuracy: 0.5)
        let east = Geo.sight(latitude: baseLat + 100 / Geo.metersPerDegreeLatitude, longitude: baseLon - 200 / Geo.metersPerDegreeLongitude(baseLat), courseDegrees: 90, curve: line)
        XCTAssertEqual(east.tangentError, 0, accuracy: 0.5)
        let west = Geo.sight(latitude: baseLat + 100 / Geo.metersPerDegreeLatitude, longitude: baseLon + 200 / Geo.metersPerDegreeLongitude(baseLat), courseDegrees: 270, curve: line)
        XCTAssertEqual(west.tangentError, 0, accuracy: 0.5)
    }
}
