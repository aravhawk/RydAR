import Foundation

// Curve Brief and Trip Recap on Linux. `brief` prints the BendAhead forecast for a GPX route from the
// same store the app ships. `recap` then drives that route through the real TripEngine (unchanged v2
// warnings) and compares what was forecast with what the engine actually cued. Neither feeds anything
// back into the engine: the recap reads the engine's completed passes and spoken updates afterwards.

/// The store the app opens: the Arkansas SQLite file inside the Arkansas outline, the national file
/// elsewhere. With only --old, the Arkansas file alone.
func shippedStore(_ options: [String: String]) throws -> any CurveStore {
    if let rydu = options["rydu"], let legacyPath = options["arkansas-legacy"], let outlinePath = options["arkansas-outline"] {
        let legacy = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: legacyPath))
        guard let outline = CoverageRegion.decode(try Data(contentsOf: URL(fileURLWithPath: outlinePath))) else {
            fatalError("Cannot decode Arkansas outline")
        }
        return OfflineNationalCurveStore(arkansas: legacy, national: try RydUStore(fileURL: URL(fileURLWithPath: rydu)),
                                         arkansasRegion: outline)
    }
    if let rydu = options["rydu"] { return try RydUStore(fileURL: URL(fileURLWithPath: rydu)) }
    guard let old = options["old"] else { fatalError("--old, or --rydu with --arkansas-legacy and --arkansas-outline") }
    return try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: old))
}

func briefSettings(_ options: [String: String]) -> BendAhead.Settings {
    var settings = BendAhead.Settings()
    if let cruise = options["cruise"].flatMap(Double.init) { settings.cruiseMPH = cruise }
    if let level = options["alert-level"].flatMap(AlertLevel.init(rawValue:)) { settings.context.alertLevel = level }
    return settings
}

func loadRoute(_ path: String) throws -> RouteTrack {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    return try GPXReader.read(data, fallbackName: (path as NSString).lastPathComponent)
}

func feetText(_ meters: Double) -> String {
    meters < 1609.344 * 0.2 ? "\(Int((meters * 3.28084 / 10).rounded()) * 10) ft" : String(format: "%.1f mi", meters / 1609.344)
}

/// Plain English for the terminal and the demo script. The app's wording lives in BriefCopy.swift.
func describe(_ row: BendForecast, in brief: CurveBrief) -> String {
    let lead: String
    switch row.leadIn {
    case .routeStart(let meters):
        lead = "First bend, \(feetText(meters)) from the start, so you could arrive near \(Int(row.arrivalMPH.rounded())) mph."
    case .openRoad(let meters):
        lead = "After \(feetText(meters)) of open road you could arrive near \(Int(row.arrivalMPH.rounded())) mph."
    case .afterBend(let meters, _, let previous):
        lead = "Only \(feetText(meters)) after a \(previous) mph bend, so you'll likely still be near \(Int(row.arrivalMPH.rounded())) mph."
    }
    let cue: String
    switch row.cue {
    case .own: cue = "Expect a cue: slow to \(row.adviceMPH) mph."
    case .leadsGroup(let count): cue = "Expect one grouped cue for \(count) bends, keep it under \(row.cueAdviceMPH ?? row.adviceMPH) mph."
    case .coveredBy(let id):
        let leadName = brief.forecast(id: id).map { "\(feetText($0.bend.entryMeters)) mark" } ?? id
        cue = "Covered by the grouped cue at the \(leadName)."
    case .quiet: cue = "Likely quiet: you should already be under \(Int(row.warnAboveMPH.rounded(.down))) mph."
    }
    return "\(lead) \(cue)"
}

func briefJSON(_ brief: CurveBrief) -> [String: Any] {
    [
        "route": brief.routeName,
        "route_m": brief.routeMeters,
        "cruise_mph": brief.settings.cruiseMPH,
        "bends": brief.bends.map { row -> [String: Any] in
            var cue = ""
            switch row.cue {
            case .own: cue = "own"
            case .leadsGroup(let n): cue = "group-\(n)"
            case .coveredBy(let id): cue = "covered-by:\(id)"
            case .quiet: cue = "quiet"
            }
            return ["id": row.id, "road": row.curve.roadName, "radius_ft": row.curve.radiusFeet,
                    "surface": row.curve.surface.rawValue, "entry_m": row.bend.entryMeters, "exit_m": row.bend.exitMeters,
                    "advice_mph": row.adviceMPH, "arrival_mph": row.arrivalMPH, "pace_change_mph": row.paceChangeMPH,
                    "cue": cue, "rank": row.rank, "priority": row.priority, "why": describe(row, in: brief)]
        },
    ]
}

func printBrief(_ brief: CurveBrief) {
    print("Curve Brief: \(brief.routeName), \(feetText(brief.routeMeters)), \(brief.bends.count) bends, \(brief.expectedCues) cues expected at \(Int(brief.settings.cruiseMPH)) mph cruise")
    print("Review first:")
    for row in brief.priority {
        print("  #\(row.rank) \(row.curve.roadName) at \(feetText(row.bend.entryMeters)) [\(row.id)] \(Int(row.curve.radiusFeet)) ft radius, \(row.adviceMPH) mph")
        print("     \(describe(row, in: brief))")
    }
    print("Where pace may change:")
    for row in brief.paceChanges {
        print("  \(feetText(row.bend.entryMeters)): ~\(Int(row.arrivalMPH.rounded())) -> \(row.adviceMPH) mph (\(row.curve.roadName))")
    }
    print("All bends in route order:")
    for row in brief.bends {
        print("  \(feetText(row.bend.entryMeters))  #\(row.rank)\(row.priority ? "*" : " ") \(row.id) r=\(Int(row.curve.radiusFeet)) advice=\(row.adviceMPH) arrive=\(Int(row.arrivalMPH.rounded())) change=\(Int(row.paceChangeMPH.rounded())) \(row.cue)")
    }
}

/// Resident and peak memory of this process in MB, from /proc (Linux only; 0 elsewhere).
func memoryMB() -> (rss: Double, peak: Double) {
    guard let text = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return (0, 0) }
    func field(_ name: String) -> Double {
        guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix(name) }) else { return 0 }
        return (Double(line.split(separator: " ").dropFirst().first { Double($0) != nil } ?? "0") ?? 0) / 1024
    }
    return (field("VmRSS:"), field("VmHWM:"))
}

func runBrief(options: [String: String], paths: [String]) throws {
    let store = try shippedStore(options)
    var all: [[String: Any]] = []
    let quiet = options["quiet"] != nil
    for path in paths {
        guard let route = try? loadRoute(path) else { print("skip \(path): not a usable route\n"); continue }
        let before = memoryMB()
        let started = Date()
        let brief = BendAhead.brief(route: route, store: store, settings: briefSettings(options))
        let ms = Date().timeIntervalSince(started) * 1000
        let after = memoryMB()
        if !quiet { printBrief(brief) }
        print(String(format: "  %@: %.1f km, %d points, %d bends, computed in %.1f ms, RSS %.1f -> %.1f MB (peak %.1f MB)\n",
                     brief.routeName, route.lengthMeters / 1000, route.points.count, brief.bends.count, ms, before.rss, after.rss, after.peak))
        var json = briefJSON(brief)
        json["compute_ms"] = ms
        json["rss_before_mb"] = before.rss
        json["rss_after_mb"] = after.rss
        json["peak_mb"] = after.peak
        json["points"] = route.points.count
        all.append(json)
    }
    if let out = options["out"] { try writeJSON(["briefs": all], to: out) }
}

// MARK: recap

/// One fix per second along the route. `forecast` follows the brief's own driver: cruise on open road,
/// brake at 2.5 m/s^2 to reach each bend's advice at the bend, hold it through the bend, then speed up at
/// the brief's acceleration. `constant` holds one speed everywhere, as `gpx` does.
/// What `simctl location start --speed=<v> --interval=1` plays for each leg of fixtures/brief-demo/legs.json:
/// one fix per second along the leg's points at the leg's speed, restarting at each leg.
func legsDrive(_ path: String) throws -> [DriveFix] {
    struct Leg: Decodable { var speed_mps: Double; var points: [[Double]] }
    struct Legs: Decodable { var legs: [Leg] }
    let legs = try JSONDecoder().decode(Legs.self, from: Data(contentsOf: URL(fileURLWithPath: path))).legs
    var fixes: [DriveFix] = []
    var t = 0.0
    for leg in legs {
        let points = leg.points.map { ($0[0], $0[1]) }
        guard points.count >= 2 else { continue }
        var legFixes = resample(points, speed: leg.speed_mps, name: "leg").fixes
        // simctl plays a leg to its last point; resample stops one step short of it.
        if let last = points.last, let previous = legFixes.last,
           Geo.distanceMeters(fromLat: previous.latitude, fromLon: previous.longitude, toLat: last.0, toLon: last.1) > 1 {
            legFixes.append(DriveFix(latitude: last.0, longitude: last.1, speed: leg.speed_mps, course: previous.course))
        }
        for fix in legFixes {
            var timed = fix
            timed.elapsed = t
            fixes.append(timed)
            t += 1
        }
    }
    return fixes
}

func recapDrive(route: RouteTrack, brief: CurveBrief, profile: String, speedMps: Double, lateralG: Double = 0.8) -> [DriveFix] {
    let cruise = brief.settings.cruiseMPH / 2.23694
    let acceleration = brief.settings.accelerationMps2
    let braking = 2.5
    func speed(at s: Double) -> Double {
        if profile == "grip" { return gripSpeed(at: s) }
        guard profile == "forecast" else { return speedMps }
        var v = cruise
        var lastExit = 0.0
        var exitSpeed = cruise
        for row in brief.bends {
            let advice = max(2, Double(row.adviceMPH) / 2.23694)
            if s >= row.bend.entryMeters && s <= row.bend.exitMeters {
                v = min(v, min(advice, (exitSpeed * exitSpeed + 2 * acceleration * max(0, row.bend.entryMeters - lastExit)).squareRoot()))
            }
            if s < row.bend.entryMeters {
                v = min(v, (advice * advice + 2 * braking * (row.bend.entryMeters - s)).squareRoot())
            }
            if s > row.bend.exitMeters {
                let arrive = min(cruise, (exitSpeed * exitSpeed + 2 * acceleration * max(0, row.bend.entryMeters - lastExit)).squareRoot())
                exitSpeed = min(arrive, advice)
                lastExit = max(lastExit, row.bend.exitMeters)
            }
        }
        if s > lastExit {
            v = min(v, (exitSpeed * exitSpeed + 2 * acceleration * (s - lastExit)).squareRoot())
        }
        return max(2, min(cruise, v))
    }
    // "grip": the fastest a car could plausibly go if it ignored every cue. Inside a bend, the speed that bend
    // allows at `lateralG`; before it, hard braking (4 m/s^2) down to that; after it, 2 m/s^2 back up to cruise.
    func gripSpeed(at s: Double) -> Double {
        var v = cruise
        for row in brief.bends {
            let limit = (lateralG * 9.81 * row.curve.radiusFeet * 0.3048).squareRoot()
            if s >= row.bend.entryMeters && s <= row.bend.exitMeters { v = min(v, limit) }
            if s < row.bend.entryMeters { v = min(v, (limit * limit + 2 * 4.0 * (row.bend.entryMeters - s)).squareRoot()) }
            if s > row.bend.exitMeters { v = min(v, (limit * limit + 2 * 2.0 * (s - row.bend.exitMeters)).squareRoot()) }
        }
        return max(2, v)
    }
    var fixes: [DriveFix] = []
    var s = 0.0
    var t = 0.0
    while s <= route.lengthMeters {
        let v = speed(at: s)
        let here = route.point(atMeters: s)
        let next = route.point(atMeters: min(route.lengthMeters, s + 5))
        let back = route.point(atMeters: max(0, s - 5))
        let course = s + 5 <= route.lengthMeters
            ? bearing(from: (here.latitude, here.longitude), to: (next.latitude, next.longitude))
            : bearing(from: (back.latitude, back.longitude), to: (here.latitude, here.longitude))
        fixes.append(DriveFix(latitude: here.latitude, longitude: here.longitude, speed: v, course: course, elapsed: t))
        s += v
        t += 1
    }
    return fixes
}

struct RecapRun {
    var recap: TripRecap
    var spoken: [(fix: Int, line: String, curves: [String])]
}

/// The real engine, as LiveTripSession runs it, with the recap collected the way the app collects it.
func driveForRecap(store: any CurveStore, fixes: [DriveFix], brief: CurveBrief, scratch: String) throws -> RecapRun {
    let url = URL(fileURLWithPath: "\(scratch)/recap-\(UUID().uuidString).sqlite")
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    let log = try PassLog(databaseURL: url)
    let engine = TripEngine(store: store, passLog: log, speech: RecordingSpeech())
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var cues = CueLog()
    var spoken: [(Int, String, [String])] = []
    engine.onHandled = { update, _ in
        cues.note(prompt: update.prompt, spokenLine: update.spokenLine, warned: update.warnedCurves.map(\.curveID),
                  played: !engine.snapshot.paused && engine.snapshot.driverMode != .passenger)
    }
    try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
    let tripID = engine.snapshot.tripID ?? ""
    for (index, fix) in fixes.enumerated() {
        let moment = start.addingTimeInterval(fix.elapsed ?? Double(index))
        let update = engine.handle(
            fix: LocationFix(latitude: fix.latitude, longitude: fix.longitude, speedMps: fix.speed, speedAccuracyMps: 1,
                             courseDegrees: fix.course, horizontalAccuracyMeters: 5, timestamp: moment),
            braking: false, now: moment)
        if ProcessInfo.processInfo.environment["RECAP_VERBOSE"] != nil {
            print(String(format: "    fix %d v=%.1f mph matched=%@ d=%.0f notice=%@", index, fix.speed * 2.23694,
                         update.matchedCurveID ?? "-", update.distanceMeters ?? -1, update.advisoryNotice ?? "-"))
        }
        if update.prompt == .speak, let line = update.spokenLine {
            spoken.append((index, line, update.warnedCurves.map(\.curveID)))
        }
    }
    let passes = try log.passes(forTrip: tripID).map {
        RecapPass(curveID: $0.pass.curveID, spoke: $0.pass.spoke, effectiveMPH: $0.pass.effectiveSpeedMPH, rangeLowMPH: $0.pass.vLoMPH)
    }
    engine.endTrip()
    return RecapRun(recap: TripRecap.make(brief: brief, passes: passes, cues: cues, passengerTrip: false), spoken: spoken)
}

func outcomeText(_ outcome: RecapOutcome) -> String {
    switch outcome {
    case .cuedAsForecast: return "cued, as forecast"
    case .quietAsForecast: return "quiet, as forecast"
    case .cuedNotForecast: return "cued, not forecast"
    case .quietBecauseSlower(let pass, let threshold):
        return String(format: "no cue: already under %.0f mph (%.0f mph), forecast said cue", threshold, pass)
    case .missed(let pass, let threshold, let previous):
        return String(format: "MISS: no cue, pass record up to %.0f mph, above %.0f mph", pass, threshold)
            + (previous.map { " (the bend before it, \($0), was cued)" } ?? "")
    case .notReached: return "not reached"
    }
}

func runRecap(options: [String: String], paths: [String], scratch: String) throws {
    let store = try shippedStore(options)
    let profile = options["profile"] ?? "forecast"
    let speed = Double(options["speed"] ?? "20") ?? 20
    var all: [[String: Any]] = []
    for path in paths {
        guard let route = try? loadRoute(path) else { print("skip \(path): not a usable route"); continue }
        let brief = BendAhead.brief(route: route, store: store, settings: briefSettings(options))
        let fixes = profile == "legs"
            ? try legsDrive(options["legs"] ?? "fixtures/brief-demo/legs.json")
            : recapDrive(route: route, brief: brief, profile: profile, speedMps: speed,
                         lateralG: Double(options["lateral-g"] ?? "0.8") ?? 0.8)
        let run = try driveForRecap(store: store, fixes: fixes, brief: brief, scratch: scratch)
        let recap = run.recap
        print("Trip Recap: \(recap.routeName) (\(profile)\(profile == "constant" ? " \(speed) m/s" : ""), \(fixes.count) fixes)")
        print("  Priority bends reached \(recap.priorityReached)/\(recap.priority.count), cued \(recap.priorityCued)/\(recap.priority.count)")
        print("  Forecast covered by a cue: \(recap.forecastCues); actually cued on route: \(recap.actualCuedOnRoute); spoken lines: \(recap.cueCount); off-route cues: \(recap.offRouteCues)")
        print("  Forecast held on \(recap.forecastHeldCount) of \(recap.reached.count) reached bends; misses: \(recap.misses.count)")
        for row in recap.bends {
            print("   \(row.forecast.priority ? "*" : " ") \(row.forecast.id) \(outcomeText(row.outcome))")
        }
        for cue in run.spoken { print("    fix \(cue.fix): \"\(cue.line)\" \(cue.curves)") }
        all.append([
            "route": recap.routeName, "profile": profile,
            "priority": recap.priority.count, "priority_reached": recap.priorityReached, "priority_cued": recap.priorityCued,
            "forecast_cues": recap.forecastCues, "cued_on_route": recap.actualCuedOnRoute, "spoken": recap.cueCount,
            "off_route": recap.offRouteCues, "held": recap.forecastHeldCount, "reached": recap.reached.count,
            "misses": recap.misses.map(\.id),
            "bends": recap.bends.map { ["id": $0.id, "outcome": outcomeText($0.outcome), "cued": $0.cued, "reached": $0.reached] },
            "lines": run.spoken.map { ["fix": $0.fix, "line": $0.line, "curves": $0.curves] },
        ])
    }
    if let out = options["out"] { try writeJSON(["recaps": all], to: out) }
}

// MARK: drive-path cost

/// Per-fix time of TripEngine.handle plus the app's onHandled work, with and without the recap's cue
/// collector, over the same fixes. Runs interleave so warm-up and cache effects fall on both sides.
func runDriveBench(options: [String: String], paths: [String], scratch: String) throws {
    let store = try shippedStore(options)
    let rounds = Int(options["rounds"] ?? "20") ?? 20
    var plain: [Double] = []
    var collected: [Double] = []
    var linesPlain: [String] = []
    var linesCollected: [String] = []
    for path in paths {
        guard let route = try? loadRoute(path) else { continue }
        let fixes = recapDrive(route: route, brief: BendAhead.brief(route: route, store: store, settings: BendAhead.Settings()),
                               profile: "constant", speedMps: 15)
        for round in 0..<rounds {
            for collect in (round % 2 == 0 ? [false, true] : [true, false]) {
                let url = URL(fileURLWithPath: "\(scratch)/bench-\(UUID().uuidString).sqlite")
                defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
                let engine = TripEngine(store: store, passLog: try PassLog(databaseURL: url), speech: RecordingSpeech())
                var cues = CueLog()
                if collect {
                    engine.onHandled = { update, _ in
                        cues.note(prompt: update.prompt, spokenLine: update.spokenLine, warned: update.warnedCurves.map(\.curveID),
                                  played: !engine.snapshot.paused && engine.snapshot.driverMode != .passenger)
                    }
                } else {
                    engine.onHandled = { _, _ in }
                }
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
                for (index, fix) in fixes.enumerated() {
                    let moment = start.addingTimeInterval(Double(index))
                    let t0 = DispatchTime.now().uptimeNanoseconds
                    let update = engine.handle(
                        fix: LocationFix(latitude: fix.latitude, longitude: fix.longitude, speedMps: fix.speed, speedAccuracyMps: 1,
                                         courseDegrees: fix.course, horizontalAccuracyMeters: 5, timestamp: moment),
                        braking: false, now: moment)
                    let us = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1000
                    if collect { collected.append(us) } else { plain.append(us) }
                    if round == 0, update.prompt == .speak, let line = update.spokenLine {
                        if collect { linesCollected.append("\(path) \(index) \(line)") } else { linesPlain.append("\(path) \(index) \(line)") }
                    }
                }
                engine.endTrip()
            }
        }
    }
    func pct(_ values: [Double], _ p: Double) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p))]
    }
    print(String(format: "without collector: n=%d p50 %.1f us p95 %.1f us p99 %.1f us", plain.count, pct(plain, 0.5), pct(plain, 0.95), pct(plain, 0.99)))
    print(String(format: "with collector:    n=%d p50 %.1f us p95 %.1f us p99 %.1f us", collected.count, pct(collected, 0.5), pct(collected, 0.95), pct(collected, 0.99)))
    print("spoken lines identical: \(linesPlain.map { $0 } == linesCollected) (\(linesPlain.count) lines)")
    let m = memoryMB()
    print(String(format: "process RSS %.1f MB, peak %.1f MB", m.rss, m.peak))
}
