import XCTest
import Foundation
@testable import RydAR

/// App to CSV to analysis, end to end. Drives the real TripEngine (matcher, speech boundary, pass log, study
/// recorder, store, CSV export) along the repo's GPX fixtures with real bundled curves. The CSVs the second test
/// writes to build/study-e2e/ are the input of tools/study/check_e2e.py in CI.
final class StudyEndToEndTests: XCTestCase {
    private let t0 = 1_800_000_000.0

    // MARK: Old Wire Rd, one curve, warnings on versus muted

    func testReturningAfterAGapDoesNotInheritAnEarlierWarning() throws {
        let rig = try makeRig(mode: .alwaysOn)
        let route = try Route.load("old-wire-approach.gpx")
        try rig.engine.beginTrip(driverMode: .adult, startSensors: false)
        defer { rig.engine.endTrip() }
        var time = Date(timeIntervalSince1970: t0)
        var distance = 0.0
        func advance(speed: Double) {
            let place = route.place(at: distance)
            let fix = LocationFix(
                latitude: place.latitude, longitude: place.longitude, speedMps: speed, speedAccuracyMps: 0.3,
                courseDegrees: place.course, horizontalAccuracyMeters: 5, timestamp: time
            )
            rig.engine.handle(fix: fix, now: time)
            time.addTimeInterval(1)
            distance += speed
        }
        while rig.spy.spoken.isEmpty && distance < route.length { advance(speed: 10) }
        XCTAssertEqual(rig.spy.spoken.count, 1)
        time.addTimeInterval(StudyRules.staleApproachSeconds)
        while distance < route.length { advance(speed: 4) }
        let pass = try XCTUnwrap(rig.store.passes().first { $0.curveID == "007-2-3" })
        XCTAssertFalse(pass.warningTriggered)
    }

    func testFixtureDriveWithWarningsAndMutedLogsTheSameWarningPointAndExportsTheCSV() throws {
        let route = try Route.load("old-wire-approach.gpx")
        let expected = try XCTUnwrap(JSONSerialization.jsonObject(
            with: Data(contentsOf: Self.repoURL("fixtures/old-wire-approach.expect.json"))) as? [String: Any])
        let curveID = try XCTUnwrap(expected["curve_id"] as? String)
        let line = try XCTUnwrap(expected["spoken_line"] as? String)

        let rig = try makeRig(mode: .alwaysOn)
        let on = try drive(rig, route: route, trip: 0, baseSpeed: 10, reaction: 0)
        rig.settings.assignmentMode = .alwaysMuted
        let muted = try drive(rig, route: route, trip: 1, baseSpeed: 10, reaction: 0)

        XCTAssertEqual(on.spoken.first, line, "warnings on: the target curve gets the shared sentence first")
        XCTAssertGreaterThan(on.taps, 0)
        XCTAssertEqual(muted.spoken, [], "muted: nothing spoken")
        XCTAssertEqual(muted.taps, 0, "muted: no haptic")

        let file = try rig.store.exportCSV()
        defer { try? FileManager.default.removeItem(at: file) }
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(text, StudyCSV.make(try rig.store.passes()))
        let table = try parseCSV(text)
        XCTAssertEqual(table.header, StudyCSV.columns)
        let all = table.rows.map { Dictionary(uniqueKeysWithValues: zip(table.header, $0)) }
        XCTAssertEqual(all.count, 4, "the route also takes in the next bundled curve, so two passes per trip")
        XCTAssertEqual(all.map { $0["condition"] }, ["on", "on", "muted", "muted"])
        XCTAssertEqual(Set(all.map { $0["assignment_method"] }), ["manual"])
        XCTAssertEqual(Set(all.map { $0["driver_mode"] }), ["adult"])
        XCTAssertEqual(Set(all.map { $0["warning_triggered"] }), ["1"], "muted passes keep their counterfactual warning point")
        XCTAssertEqual(Set(all.map { $0["assignment_seed"] }), [""])
        XCTAssertEqual(Set(all.map { $0["trip_id"] }).count, 2)
        XCTAssertEqual(Set(all.map { $0["pass_id"] }).count, 4)

        let target = all.filter { $0["curve_id"] == curveID }
        XCTAssertEqual(target.map { $0["condition"] }, ["on", "muted"])
        let bundled = try XCTUnwrap(SQLiteCurveStore(databaseURL: Self.curvesURL()).curve(id: curveID))
        XCTAssertEqual(Set(target.map { $0["surface"] }), [bundled.surface.rawValue])
        XCTAssertEqual(Set(target.map { $0["radius_ft"] }), [String(format: "%.0f", bundled.radiusFeet)])
        XCTAssertEqual(Set(target.map { $0["advisory_mph"] }), ["11"])
        for row in all {
            XCTAssertTrue(try XCTUnwrap(row["hour_utc"]).hasSuffix(":00:00Z"), "time is rounded to the hour")
            for column in ["entry_speed_mph", "min_speed_mph", "warning_speed_mph"] {
                XCTAssertEqual(try XCTUnwrap(Double(try XCTUnwrap(row[column]))), 22.37, accuracy: 0.02, "\(column) at a steady 10 m/s")
            }
            XCTAssertGreaterThan(try XCTUnwrap(Double(try XCTUnwrap(row["warning_distance_m"]))), 30)
            XCTAssertEqual(try XCTUnwrap(Double(try XCTUnwrap(row["warning_gps_accuracy_m"]))), 5, accuracy: 0.01)
        }
        let onPoints = all.filter { $0["condition"] == "on" }.map { $0["warning_distance_m"] }
        let mutedPoints = all.filter { $0["condition"] == "muted" }.map { $0["warning_distance_m"] }
        XCTAssertEqual(onPoints, mutedPoints, "a muted trip logs the point where the warning would have played")

        let passLogRows = try rig.log.passes(forTrip: try XCTUnwrap(rig.lastTripID))
        XCTAssertEqual(passLogRows.count, 2, "the ordinary pass log still records the muted passes")
        XCTAssertTrue(passLogRows.allSatisfy { !$0.pass.spoke }, "muted: the pass log says no warning was spoken")
    }

    // MARK: Haden Rd, four curves, four drivers, randomized trips, a driver who slows when warned

    func testFourDriversRandomizedTripsExportCSVsForTheAnalysis() throws {
        let route = try Route.load("haden-rd.gpx")
        let outDir = Self.repoURL("build/study-e2e")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        for old in (try? FileManager.default.contentsOfDirectory(atPath: outDir.path)) ?? [] where old.hasSuffix(".csv") {
            try FileManager.default.removeItem(at: outDir.appendingPathComponent(old))
        }

        let reaction = 2.0
        var warnedSpeeds: [(muted: Bool, spoke: Int)] = []
        for (index, base) in [13.0, 14.5, 16.0, 17.5].enumerated() {
            let rig = try makeRig(mode: .randomized)
            for trip in 0..<8 {
                let result = try drive(rig, route: route, trip: index * 100 + trip, baseSpeed: base, reaction: reaction)
                warnedSpeeds.append((rig.lastCondition == .warningsMuted, result.spoken.count))
                if rig.lastCondition == .warningsMuted {
                    XCTAssertEqual(result.spoken, [], "driver \(index) trip \(trip): muted must stay silent")
                    XCTAssertEqual(result.taps, 0)
                } else {
                    XCTAssertGreaterThan(result.spoken.count, 0, "driver \(index) trip \(trip): warnings on must speak")
                }
            }
            let rows = try rig.store.passes()
            XCTAssertEqual(rows.count, 32, "four curves on each of eight trips")
            XCTAssertEqual(Set(rows.map(\.curveID)).count, 4)
            XCTAssertEqual(rows.filter { $0.condition == .warningsMuted }.count, 16, "blocks of two balance the arms")
            XCTAssertTrue(rows.allSatisfy { $0.warningTriggered }, "every pass has a warning point, played or muted")
            XCTAssertTrue(rows.allSatisfy { $0.method == .randomized && $0.seed != nil })
            let file = try rig.store.exportCSV()
            defer { try? FileManager.default.removeItem(at: file) }
            try FileManager.default.copyItem(at: file, to: outDir.appendingPathComponent(String(format: "driver_%02d.csv", index)))
        }
        XCTAssertEqual(warnedSpeeds.count, 32)
        let written = try FileManager.default.contentsOfDirectory(atPath: outDir.path).filter { $0.hasSuffix(".csv") }
        XCTAssertEqual(written.sorted(), ["driver_00.csv", "driver_01.csv", "driver_02.csv", "driver_03.csv"])
    }

    // MARK: Rig

    private final class Rig {
        let engine: TripEngine
        let spy: E2ESpyPrompt
        let store: StudyStore
        let log: PassLog
        let settings: StudySettings
        var lastTripID: String?
        var lastCondition: StudyCondition?
        init(engine: TripEngine, spy: E2ESpyPrompt, store: StudyStore, log: PassLog, settings: StudySettings) {
            self.engine = engine; self.spy = spy; self.store = store; self.log = log; self.settings = settings
        }
    }

    private func makeRig(mode: StudyAssignmentMode) throws -> Rig {
        let name = "study-e2e-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let settings = StudySettings(defaults: defaults, available: true)
        settings.agree()
        settings.assignmentMode = mode
        let tmp = FileManager.default.temporaryDirectory
        let studyURL = tmp.appendingPathComponent("e2e-study-\(UUID().uuidString).sqlite")
        let logURL = tmp.appendingPathComponent("e2e-log-\(UUID().uuidString).sqlite")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: studyURL)
            try? FileManager.default.removeItem(at: logURL)
        }
        let store = try StudyStore(databaseURL: studyURL)
        let log = try PassLog(databaseURL: logURL)
        let spy = E2ESpyPrompt()
        let curves = try SQLiteCurveStore(databaseURL: Self.curvesURL())
        let engine = TripEngine(store: curves, passLog: log, speech: spy, studyStore: store)
        engine.studySettings = settings
        return Rig(engine: engine, spy: spy, store: store, log: log, settings: settings)
    }

    /// One trip along the route. The simulated driver cruises at baseSpeed and eases off by 'reaction' m/s for
    /// eighteen seconds after a spoken warning. With reaction 0 the speed never changes.
    private func drive(_ rig: Rig, route: Route, trip: Int, baseSpeed: Double, reaction: Double) throws -> (spoken: [String], taps: Int) {
        let spokenBefore = rig.spy.spoken.count
        let tapsBefore = rig.spy.taps
        try rig.engine.beginTrip(driverMode: .adult, startSensors: false)
        rig.lastTripID = rig.engine.snapshot.tripID
        let jitter = Double(StudyAssignment.splitMix64(UInt64(trip) &+ 17) % 1000) / 1000 - 0.5
        let cruise = baseSpeed + (reaction > 0 ? jitter * 0.6 : 0)
        var speed = cruise
        var position = 0.0
        var slowUntil = -1.0
        var second = 0
        var heard = spokenBefore
        let start = Date(timeIntervalSince1970: t0 + Double(trip) * 1000)
        while position < route.length {
            let now = start.addingTimeInterval(Double(second))
            let place = route.place(at: position)
            let fix = LocationFix(
                latitude: place.latitude, longitude: place.longitude, speedMps: speed, speedAccuracyMps: 0.3,
                courseDegrees: place.course, horizontalAccuracyMeters: 5, timestamp: now
            )
            rig.engine.handle(fix: fix, now: now)
            if rig.spy.spoken.count > heard {
                heard = rig.spy.spoken.count
                slowUntil = Double(second) + 18
            }
            let target = Double(second) < slowUntil ? max(cruise - reaction, 4) : cruise
            speed += max(-2.5, min(2.5, target - speed))
            position += speed
            second += 1
        }
        let studyTrips = try rig.store.randomizedConditions()
        rig.lastCondition = rig.settings.assignmentMode == .randomized ? studyTrips.last : (rig.settings.assignmentMode == .alwaysMuted ? .warningsMuted : .warningsOn)
        rig.engine.endTrip()
        return (Array(rig.spy.spoken[spokenBefore...]), rig.spy.taps - tapsBefore)
    }

    // MARK: Fixtures

    /// The repo root: the nearest parent of this file that holds fixtures/. The Linux harness reaches the file
    /// through a symlink, so a fixed number of parents would land in the wrong place.
    static func repoURL(_ relative: String) -> URL {
        var directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while directory.path != "/", !FileManager.default.fileExists(atPath: directory.appendingPathComponent("fixtures").path) {
            directory.deleteLastPathComponent()
        }
        return directory.appendingPathComponent(relative)
    }

    static func curvesURL() throws -> URL {
        if let bundled = try? BundledCurves.curvesURL() { return bundled }
        return repoURL("ios/RydAR/curves.sqlite")
    }

    private struct Route {
        var points: [(latitude: Double, longitude: Double)]
        var cumulative: [Double]
        var length: Double { cumulative.last ?? 0 }

        /// Waypoints from a GPX file in fixtures/, plus a 200 m straight run-out so the last curve completes.
        static func load(_ name: String) throws -> Route {
            let text = try String(contentsOf: StudyEndToEndTests.repoURL("fixtures/\(name)"), encoding: .utf8)
            let pattern = try NSRegularExpression(pattern: "<wpt lat=\"([-0-9.]+)\" lon=\"([-0-9.]+)\"")
            let range = NSRange(text.startIndex..., in: text)
            var points: [(latitude: Double, longitude: Double)] = pattern.matches(in: text, range: range).compactMap { match in
                guard let lat = Range(match.range(at: 1), in: text).flatMap({ Double(text[$0]) }),
                      let lon = Range(match.range(at: 2), in: text).flatMap({ Double(text[$0]) }) else { return nil }
                return (lat, lon)
            }
            guard points.count > 10, let last = points.last, let before = points.dropLast().last else {
                throw NSError(domain: "StudyEndToEndTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "no waypoints in \(name)"])
            }
            let east = (last.longitude - before.longitude) * Geo.metersPerDegreeLongitude(last.latitude)
            let north = (last.latitude - before.latitude) * Geo.metersPerDegreeLatitude
            let norm = max(hypot(east, north), 1e-9)
            points.append((
                last.latitude + 200 * (north / norm) / Geo.metersPerDegreeLatitude,
                last.longitude + 200 * (east / norm) / Geo.metersPerDegreeLongitude(last.latitude)
            ))
            var cumulative = [0.0]
            for index in 1..<points.count {
                cumulative.append(cumulative[index - 1] + Geo.distanceMeters(
                    fromLat: points[index - 1].latitude, fromLon: points[index - 1].longitude,
                    toLat: points[index].latitude, toLon: points[index].longitude))
            }
            return Route(points: points, cumulative: cumulative)
        }

        func place(at distance: Double) -> (latitude: Double, longitude: Double, course: Double) {
            var index = 1
            while index < points.count - 1, cumulative[index] < distance { index += 1 }
            let a = points[index - 1], b = points[index]
            let span = max(cumulative[index] - cumulative[index - 1], 1e-9)
            let t = max(0, min(1, (distance - cumulative[index - 1]) / span))
            let east = (b.longitude - a.longitude) * Geo.metersPerDegreeLongitude(a.latitude)
            let north = (b.latitude - a.latitude) * Geo.metersPerDegreeLatitude
            var course = atan2(east, north) * 180 / .pi
            if course < 0 { course += 360 }
            return (a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t, course)
        }
    }

    private func parseCSV(_ text: String) throws -> (header: [String], rows: [[String]]) {
        var records: [[String]] = []
        var field = "", record: [String] = [], quoted = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" { quoted = true
            } else if c == "," { record.append(field); field = ""
            } else if c == "\n" { record.append(field); field = ""; records.append(record); record = []
            } else { field.append(c) }
            i += 1
        }
        let header = try XCTUnwrap(records.first)
        for row in records.dropFirst() { XCTAssertEqual(row.count, header.count) }
        return (header, Array(records.dropFirst()))
    }
}

private final class E2ESpyPrompt: PromptPlaying {
    var spoken: [String] = []
    var taps = 0
    func speakWarning(_ line: String) throws { spoken.append(line) }
    func playCurveTap() { taps += 1 }
}
