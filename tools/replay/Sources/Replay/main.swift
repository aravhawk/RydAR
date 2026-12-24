import Foundation

// Replay and benchmark harness. It links the app's own TripEngine, Screening, PassLog,
// SQLiteCurveStore and CompactCurveStore sources (symlinked from ios/RydAR) and drives them
// with GPX fixtures or seeded synthetic drives, once per road file, then compares the results.

struct SplitMix64 {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double {
        let u = max(unit(), 1e-12)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * unit())
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}

final class RecordingSpeech: PromptPlaying {
    func speakWarning(_ line: String) throws {}
}

struct DriveFix {
    var latitude: Double
    var longitude: Double
    var speed: Double
    var course: Double
    var elapsed: Double? = nil
    var age: Double = 0
    var speedAccuracy: Double = 1
}

struct Drive {
    var name: String
    var speed: Double
    var fixes: [DriveFix]
}

struct FixRecord {
    var matched: String?
    var distance: Double?
    var notice: String?
    var spoke: String?
    var lookAhead: Double?
    var warned: [StudyWarnedCurve]
}

struct RunResult {
    var fixes: [FixRecord]
    var passes: [String]
}

// MARK: geometry helpers

let mPerDegLat = Geo.metersPerDegreeLatitude

func bearing(from a: (Double, Double), to b: (Double, Double)) -> Double {
    let east = (b.1 - a.1) * Geo.metersPerDegreeLongitude(a.0)
    let north = (b.0 - a.0) * mPerDegLat
    var degrees = atan2(east, north) * 180 / .pi
    if degrees < 0 { degrees += 360 }
    return degrees
}

func offset(_ p: (Double, Double), meters: Double, bearingDegrees: Double) -> (Double, Double) {
    let r = bearingDegrees * .pi / 180
    return (p.0 + meters * cos(r) / mPerDegLat, p.1 + meters * sin(r) / Geo.metersPerDegreeLongitude(p.0))
}

/// One fix per second along the waypoints at a constant speed, like simctl location start.
func resample(_ waypoints: [(Double, Double)], speed: Double, name: String) -> Drive {
    var cumulative = [0.0]
    for index in 1..<waypoints.count {
        let a = waypoints[index - 1]
        let b = waypoints[index]
        cumulative.append(cumulative[index - 1] + Geo.distanceMeters(fromLat: a.0, fromLon: a.1, toLat: b.0, toLon: b.1))
    }
    let total = cumulative.last ?? 0
    var fixes: [DriveFix] = []
    var segment = 0
    var s = 0.0
    while s <= total {
        while segment < waypoints.count - 2, cumulative[segment + 1] < s { segment += 1 }
        let a = waypoints[segment]
        let b = waypoints[segment + 1]
        let span = cumulative[segment + 1] - cumulative[segment]
        let t = span > 1e-9 ? (s - cumulative[segment]) / span : 0
        fixes.append(DriveFix(
            latitude: a.0 + (b.0 - a.0) * t,
            longitude: a.1 + (b.1 - a.1) * t,
            speed: speed,
            course: bearing(from: a, to: b)
        ))
        s += speed
    }
    return Drive(name: name, speed: speed, fixes: fixes)
}

func parseGPX(_ path: String) throws -> [(Double, Double)] {
    let text = try String(contentsOfFile: path, encoding: .utf8)
    let regex = try NSRegularExpression(pattern: "<wpt lat=\"([-0-9.]+)\" lon=\"([-0-9.]+)\"")
    let range = NSRange(text.startIndex..., in: text)
    return regex.matches(in: text, range: range).compactMap { match in
        guard let lat = Range(match.range(at: 1), in: text), let lon = Range(match.range(at: 2), in: text),
              let la = Double(text[lat]), let lo = Double(text[lon]) else { return nil }
        return (la, lo)
    }
}

// MARK: running the app's engine

var runCounter = 0

func run(store: any CurveStore, drive: Drive, scratch: String, jitter: Double, seed: UInt64,
         start: Date = Date(timeIntervalSince1970: 1_800_000_000)) throws -> RunResult {
    runCounter += 1
    let url = URL(fileURLWithPath: "\(scratch)/run-\(runCounter).sqlite")
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    let log = try PassLog(databaseURL: url)
    let engine = TripEngine(store: store, passLog: log, speech: RecordingSpeech())
    try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
    var noise = SplitMix64(state: seed)
    var records: [FixRecord] = []
    var passes: [String] = []
    for (index, fix) in drive.fixes.enumerated() {
        var lat = fix.latitude
        var lon = fix.longitude
        if jitter > 0 {
            lat += noise.gauss() * jitter / mPerDegLat
            lon += noise.gauss() * jitter / Geo.metersPerDegreeLongitude(lat)
        }
        let moment = start.addingTimeInterval(fix.elapsed ?? Double(index))
        let update = engine.handle(
            fix: LocationFix(
                latitude: lat, longitude: lon, speedMps: fix.speed, speedAccuracyMps: fix.speedAccuracy,
                courseDegrees: fix.course, horizontalAccuracyMeters: 5, timestamp: moment.addingTimeInterval(-fix.age)
            ),
            braking: false,
            now: moment
        )
        records.append(FixRecord(
            matched: update.matchedCurveID,
            distance: update.distanceMeters,
            notice: update.advisoryNotice,
            spoke: update.prompt == .speak ? update.spokenLine : nil,
            lookAhead: update.lookAheadMeters,
            warned: update.warnedCurves
        ))
        passes.append(contentsOf: update.completed.map(\.curveID))
    }
    engine.endTrip()
    return RunResult(fixes: records, passes: passes)
}

/// With --warnings <path>, every spoken warning of every run is appended as one JSON line, so two builds can be diffed.
var warningDump: FileHandle?

func dumpWarnings(_ result: RunResult, drive: Drive, store: String) {
    guard let warningDump else { return }
    for (index, fix) in result.fixes.enumerated() {
        guard let line = fix.spoke else { continue }
        let row: [String: Any] = ["drive": drive.name, "store": store, "fix": index, "line": line,
                                  "curves": fix.warned.map(\.curveID)]
        guard let data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) else { continue }
        warningDump.write(data + Data("\n".utf8))
    }
}

// MARK: comparison

struct Totals {
    var drives = 0
    var identicalWarnings = 0
    var timingShiftOnly = 0
    var differentWarnings = 0
    var fixes = 0
    var fixSameFocus = 0
    var fixSameNotice = 0
    var identicalPasses = 0
    var warningsOld = 0
    var warningsNew = 0
    var warningsMatchedExactly = 0
    var spokenStringMismatch = 0
    var distanceDeltas: [Double] = []
    var fixShifts: [Int] = []
    var differences: [[String: Any]] = []
    var passListsDiffer = 0
    var passListsDifferOnlyInOrder = 0
    var passExamples: [[String: Any]] = []
}

func compare(name: String, speed: Double, old: RunResult, new: RunResult, totals: inout Totals) {
    totals.drives += 1
    var oldSpokes: [(Int, String, String)] = []
    var newSpokes: [(Int, String, String)] = []
    for index in old.fixes.indices {
        let a = old.fixes[index]
        let b = new.fixes[index]
        totals.fixes += 1
        if a.matched == b.matched { totals.fixSameFocus += 1 }
        if a.notice == b.notice { totals.fixSameNotice += 1 }
        if let da = a.distance, let db = b.distance, a.matched == b.matched { totals.distanceDeltas.append(abs(da - db)) }
        if let line = a.spoke { oldSpokes.append((index, line, a.matched ?? "")) }
        if let line = b.spoke { newSpokes.append((index, line, b.matched ?? "")) }
    }
    totals.warningsOld += oldSpokes.count
    totals.warningsNew += newSpokes.count
    if old.passes == new.passes {
        totals.identicalPasses += 1
    } else {
        totals.passListsDiffer += 1
        let onlyOrder = old.passes.sorted() == new.passes.sorted()
        if onlyOrder { totals.passListsDifferOnlyInOrder += 1 }
        if totals.passExamples.count < 30 {
            totals.passExamples.append(["drive": name, "only_order_differs": onlyOrder, "old": old.passes, "new": new.passes])
        }
    }
    let same = oldSpokes.count == newSpokes.count && zip(oldSpokes, newSpokes).allSatisfy { $0 == $1 }
    if same {
        totals.identicalWarnings += 1
        totals.warningsMatchedExactly += oldSpokes.count
        return
    }
    let sameButShifted = oldSpokes.count == newSpokes.count && zip(oldSpokes, newSpokes).allSatisfy {
        $0.1 == $1.1 && $0.2 == $1.2 && abs($0.0 - $1.0) <= 1
    }
    var entry: [String: Any] = [
        "drive": name, "speed_mps": speed,
        "old": oldSpokes.map { ["fix": $0.0, "line": $0.1, "curve": $0.2] },
        "new": newSpokes.map { ["fix": $0.0, "line": $0.1, "curve": $0.2] },
    ]
    if sameButShifted {
        totals.timingShiftOnly += 1
        totals.warningsMatchedExactly += oldSpokes.count
        for (a, b) in zip(oldSpokes, newSpokes) { totals.fixShifts.append(b.0 - a.0) }
        entry["kind"] = "same warnings, speaks one fix earlier or later"
        let shifted = zip(oldSpokes, newSpokes).first { $0.0.0 != $0.1.0 }
        if let (a, b) = shifted {
            entry["old_distance_at_speak_m"] = old.fixes[a.0].distance as Any
            entry["new_distance_at_speak_m"] = new.fixes[b.0].distance as Any
            entry["old_lookahead_m"] = old.fixes[a.0].lookAhead as Any
            entry["new_lookahead_m"] = new.fixes[b.0].lookAhead as Any
        }
    } else {
        totals.differentWarnings += 1
        let oldKeys = Set(oldSpokes.map { $0.2 + "|" + $0.1 })
        let newKeys = Set(newSpokes.map { $0.2 + "|" + $0.1 })
        totals.spokenStringMismatch += Set(oldSpokes.map(\.2)) == Set(newSpokes.map(\.2)) && oldKeys != newKeys ? 1 : 0
        entry["kind"] = "different warnings"
    }
    totals.differences.append(entry)
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p))]
}

func totalsJSON(_ t: Totals) -> [String: Any] {
    let drives = Double(max(1, t.drives))
    return [
        "drives": t.drives,
        "identical_warning_sequence": t.identicalWarnings,
        "identical_warning_sequence_pct": 100 * Double(t.identicalWarnings) / drives,
        "same_warnings_one_fix_timing_shift": t.timingShiftOnly,
        "different_warnings": t.differentWarnings,
        "warnings_old": t.warningsOld,
        "warnings_new": t.warningsNew,
        "warnings_matching_exactly_incl_fix_index": t.warningsMatchedExactly,
        "same_curves_warned_pct": 100 * Double(t.identicalWarnings + t.timingShiftOnly) / drives,
        "fixes_compared": t.fixes,
        "fix_same_focus_curve_pct": 100 * Double(t.fixSameFocus) / Double(max(1, t.fixes)),
        "fix_same_advisory_notice_pct": 100 * Double(t.fixSameNotice) / Double(max(1, t.fixes)),
        "drives_with_identical_completed_passes_pct": 100 * Double(t.identicalPasses) / drives,
        "focus_distance_delta_m": [
            "samples": t.distanceDeltas.count,
            "mean": t.distanceDeltas.isEmpty ? 0 : t.distanceDeltas.reduce(0, +) / Double(t.distanceDeltas.count),
            "p95": percentile(t.distanceDeltas, 0.95),
            "max": t.distanceDeltas.max() ?? 0,
        ],
        "completed_pass_lists_differing": t.passListsDiffer,
        "completed_pass_lists_differing_only_in_order": t.passListsDifferOnlyInOrder,
        "completed_pass_examples": t.passExamples,
        "differences": Array(t.differences.prefix(300)),
        "differences_total": t.differences.count,
    ]
}

// MARK: commands

func arguments() -> (command: String, options: [String: String], positional: [String]) {
    var args = Array(CommandLine.arguments.dropFirst())
    let command = args.isEmpty ? "" : args.removeFirst()
    var options: [String: String] = [:]
    var positional: [String] = []
    var index = 0
    while index < args.count {
        if args[index].hasPrefix("--"), index + 1 < args.count {
            options[String(args[index].dropFirst(2))] = args[index + 1]
            index += 2
        } else {
            positional.append(args[index])
            index += 1
        }
    }
    return (command, options, positional)
}

func writeJSON(_ object: [String: Any], to path: String?) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    if let path { try data.write(to: URL(fileURLWithPath: path)) } else { print(String(decoding: data, as: UTF8.self)) }
}

func residentKB() -> Int {
    guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return 0 }
    for line in status.split(separator: "\n") where line.hasPrefix("VmRSS:") {
        return Int(line.split(separator: " ").dropFirst().first ?? "0") ?? 0
    }
    return 0
}

func now() -> Double {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    return Double(ts.tv_sec) * 1000 + Double(ts.tv_nsec) / 1e6
}

func loadSamples(_ path: String) throws -> [(id: String, lat: Double, lon: Double)] {
    try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").compactMap { line in
        let f = line.split(separator: "\t")
        guard f.count == 3, let lat = Double(f[1]), let lon = Double(f[2]) else { return nil }
        return (String(f[0]), lat, lon)
    }
}

/// Every discrete output the app derives from a radius: the five advisory speeds, the band and the two labels.
func radiusSignature(_ r: Double) -> String {
    let speeds = [0.15, 0.12, 0.10, 0.08, 0.07].map { Int(floor(sqrt(15 * r * ($0 - 0.02)))) }
    return "\(speeds)|\(radiusBand(feet: r))|\(String(format: "%.0f", r))|\(String(format: "%.0f", r / 3.28084))"
}

func timed(_ times: inout [Double], _ body: () -> Void) {
    let start = now()
    body()
    times.append((now() - start) * 1000)
}

func summary(_ times: [Double]) -> [String: Any] {
    ["n": times.count, "p50_us": percentile(times, 0.5), "p95_us": percentile(times, 0.95),
     "max_us": times.max() ?? 0, "mean_us": times.isEmpty ? 0 : times.reduce(0, +) / Double(times.count)]
}

func openStores(_ options: [String: String]) throws -> (old: any CurveStore, new: any CurveStore) {
    guard let oldPath = options["old"] else { fatalError("--old and --compact or --rydu required") }
    let old = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: oldPath))
    if let path = options["rydu"] {
        let national = try RydUStore(fileURL: URL(fileURLWithPath: path))
        if let legacyPath = options["arkansas-legacy"], let outlinePath = options["arkansas-outline"] {
            let legacy = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: legacyPath))
            guard let outline = CoverageRegion.decode(try Data(contentsOf: URL(fileURLWithPath: outlinePath))) else {
                fatalError("Cannot decode Arkansas outline")
            }
            return (OfflineNationalCurveStore(arkansas: legacy, national: old, arkansasRegion: outline),
                    OfflineNationalCurveStore(arkansas: legacy, national: national, arkansasRegion: outline))
        }
        return (old, national)
    }
    guard let newPath = options["compact"] else { fatalError("--old and --compact or --rydu required") }
    return (old, try CompactCurveStore(fileURL: URL(fileURLWithPath: newPath)))
}

let cli = arguments()
let scratch = options(cli.options["scratch"]) 
func options(_ v: String?) -> String {
    let dir = v ?? NSTemporaryDirectory() + "rydar-replay"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

if let path = cli.options["warnings"] {
    FileManager.default.createFile(atPath: path, contents: nil)
    warningDump = FileHandle(forWritingAtPath: path)
}

switch cli.command {
case "sample":
    // Seeded list of warnable curves from the old file: id, marker lat, marker lon.
    guard let oldPath = cli.options["old"], let out = cli.options["out"] else { fatalError("--old --out") }
    let seed = UInt64(cli.options["seed"] ?? "1") ?? 1
    let count = Int(cli.options["count"] ?? "1000") ?? 1000
    let connection = try SQLiteConnection(url: URL(fileURLWithPath: oldPath), readonly: true)
    var rows: [(String, Double, Double)] = []
    try connection.query("SELECT id, lat, lon FROM curves WHERE quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50 AND (rd_class IS NULL OR (lower(rd_class) NOT LIKE '%private%' AND lower(rd_class) NOT LIKE '%ramp%')) ORDER BY id") { statement in
        rows.append((connection.text(statement, 0), connection.double(statement, 1), connection.double(statement, 2)))
    }
    var rng = SplitMix64(state: seed)
    for index in stride(from: rows.count - 1, to: 0, by: -1) { rows.swapAt(index, rng.below(index + 1)) }
    let text = rows.prefix(count).map { "\($0.0)\t\($0.1)\t\($0.2)" }.joined(separator: "\n") + "\n"
    try text.write(toFile: out, atomically: true, encoding: .utf8)
    print("wrote \(min(count, rows.count)) of \(rows.count) warnable-by-SQL curves to \(out)")

case "personalize":
    try runPersonalizationEval(options: cli.options, gpxPaths: cli.positional)

case "trace":
    try runTrace(options: cli.options, routePath: cli.positional.first, scratch: scratch)

case "corpus":
    try runCorpus(options: cli.options, scratch: scratch)

case "brief":
    try runBrief(options: cli.options, paths: cli.positional)

case "drivebench":
    try runDriveBench(options: cli.options, paths: cli.positional, scratch: scratch)

case "recap":
    try runRecap(options: cli.options, paths: cli.positional, scratch: scratch)

case "gpx":
    let stores = try openStores(cli.options)
    let speeds = (cli.options["speeds"] ?? "6,10,15,20,25").split(separator: ",").compactMap { Double($0) }
    var totals = Totals()
    var checks: [[String: Any]] = []
    for path in cli.positional {
        let waypoints = try parseGPX(path)
        let name = (path as NSString).lastPathComponent
        for speed in speeds {
            let drive = resample(waypoints, speed: speed, name: "\(name)@\(speed)")
            let old = try run(store: stores.old, drive: drive, scratch: scratch, jitter: 0, seed: 0)
            let new = try run(store: stores.new, drive: drive, scratch: scratch, jitter: 0, seed: 0)
            dumpWarnings(old, drive: drive, store: "old")
            dumpWarnings(new, drive: drive, store: "new")
            compare(name: drive.name, speed: speed, old: old, new: new, totals: &totals)
            checks.append([
                "drive": drive.name, "fixes": drive.fixes.count,
                "old_spoken": old.fixes.compactMap(\.spoke), "new_spoken": new.fixes.compactMap(\.spoke),
                "old_passes": old.passes, "new_passes": new.passes,
            ])
        }
    }
    var result = totalsJSON(totals)
    result["drives_detail"] = checks
    try writeJSON(result, to: cli.options["out"])

case "synth":
    let stores = try openStores(cli.options)
    guard let samplePath = cli.options["samples"] else { fatalError("--samples") }
    let samples = try loadSamples(samplePath)
    let speeds = (cli.options["speeds"] ?? "8,13,18,24").split(separator: ",").compactMap { Double($0) }
    let jitter = Double(cli.options["jitter"] ?? "0") ?? 0
    let seed = UInt64(cli.options["seed"] ?? "1") ?? 1
    let count = min(Int(cli.options["count"] ?? "1000") ?? 1000, samples.count)
    var rng = SplitMix64(state: seed &+ 77)
    var totals = Totals()
    var perSpeed: [Double: Totals] = [:]
    var skipped = 0
    var selected = 0
    var traces: [[String: Any]] = []
    let started = now()
    for sample in samples.prefix(count) {
        guard let curve = stores.old.curve(id: sample.id), curve.coordinates.count >= 2 else { skipped += 1; continue }
        var path = curve.coordinates.map { ($0.latitude, $0.longitude) }
        if rng.below(2) == 1 { path.reverse() }
        let head = bearing(from: path[0], to: path[1])
        let tail = bearing(from: path[path.count - 2], to: path[path.count - 1])
        var waypoints: [(Double, Double)] = []
        let runUp = 450.0 + rng.unit() * 30
        if let id = cli.options["only-id"], id != sample.id { continue }
        selected += 1
        for back in stride(from: runUp, to: 0.0, by: -10.0) {
            waypoints.append(offset(path[0], meters: -back, bearingDegrees: head))
        }
        waypoints.append(contentsOf: path)
        for ahead in stride(from: 10.0, through: 150.0, by: 10.0) {
            waypoints.append(offset(path[path.count - 1], meters: ahead, bearingDegrees: tail))
        }
        for speed in speeds {
            let drive = resample(waypoints, speed: speed, name: "\(sample.id)@\(speed)")
            let noiseSeed = seed &* 1_000_003 &+ sample.id.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
            let old = try run(store: stores.old, drive: drive, scratch: scratch, jitter: jitter, seed: noiseSeed)
            let new = try run(store: stores.new, drive: drive, scratch: scratch, jitter: jitter, seed: noiseSeed)
            dumpWarnings(old, drive: drive, store: "old")
            dumpWarnings(new, drive: drive, store: "new")
            if cli.options["only-id"] != nil {
                for (i, fix) in drive.fixes.enumerated() {
                    let a = old.fixes[i], b = new.fixes[i]
                    let radius = DriveRules.searchRadiusMeters + 100
                    let left = stores.old.curves(nearLatitude: fix.latitude, longitude: fix.longitude, radiusMeters: radius).filter { canWarn(on: $0) }
                    let right = stores.new.curves(nearLatitude: fix.latitude, longitude: fix.longitude, radiusMeters: radius).filter { canWarn(on: $0) }
                    traces.append(["fix": i, "speed": speed, "lat": fix.latitude, "lon": fix.longitude,
                                   "old_match": a.matched ?? "", "new_match": b.matched ?? "",
                                   "old_line": a.spoke ?? "", "new_line": b.spoke ?? "",
                                   "old_nearby": left.map(\.id), "new_nearby": right.map(\.id)])
                }
            }
            compare(name: drive.name, speed: speed, old: old, new: new, totals: &totals)
            var bucket = perSpeed[speed] ?? Totals()
            compare(name: drive.name, speed: speed, old: old, new: new, totals: &bucket)
            perSpeed[speed] = bucket
        }
    }
    var result = totalsJSON(totals)
    result["curves_sampled"] = selected
    result["curves_skipped"] = skipped
    result["seed"] = seed
    result["speeds_mps"] = speeds
    result["gps_jitter_sigma_m"] = jitter
    result["by_speed"] = Dictionary(uniqueKeysWithValues: perSpeed.map { (String($0.key), totalsJSON($0.value).filter { $0.key != "differences" }) })
    result["wall_seconds"] = (now() - started) / 1000
    if !traces.isEmpty { result["trace"] = traces }
    try writeJSON(result, to: cli.options["out"])

case "bench":
    guard let which = cli.options["store"], let path = cli.options["path"], let samplePath = cli.options["samples"] else {
        fatalError("--store old|compact|rydu --path --samples")
    }
    let samples = try loadSamples(samplePath)
    let rssBefore = residentKB()
    var openTimes: [Double] = []
    var store: (any CurveStore)!
    timed(&openTimes) {
        if which == "old" {
            store = try! SQLiteCurveStore(databaseURL: URL(fileURLWithPath: path))
        } else if which == "rydu" {
            store = try! RydUStore(fileURL: URL(fileURLWithPath: path))
        } else {
            store = try! CompactCurveStore(fileURL: URL(fileURLWithPath: path))
        }
    }
    let rssOpen = residentKB()
    var result: [String: Any] = ["store": which, "open_ms": openTimes[0] / 1000]
    var nearCold: [Double] = []
    var nearWarm: [Double] = []
    var counts = 0
    for sample in samples.prefix(2000) {
        timed(&nearCold) { _ = store.curves(nearLatitude: sample.lat, longitude: sample.lon, radiusMeters: 550) }
    }
    for sample in samples.prefix(2000) {
        var found: [Curve] = []
        timed(&nearWarm) { found = store.curves(nearLatitude: sample.lat, longitude: sample.lon, radiusMeters: 550) }
        counts += found.count
    }
    func us(_ t: [Double]) -> [Double] { t }
    result["near_550m_first_pass"] = summary(us(nearCold))
    result["near_550m_second_pass"] = summary(us(nearWarm))
    result["near_550m_mean_curves_returned"] = Double(counts) / Double(min(2000, samples.count))
    var viewport: [Double] = []
    var viewportCounts = 0
    for sample in samples.prefix(500) {
        let half = 0.025
        timed(&viewport) {
            viewportCounts += store.curves(minLatitude: sample.lat - half, maxLatitude: sample.lat + half,
                                           minLongitude: sample.lon - half, maxLongitude: sample.lon + half,
                                           limit: 400, includeCoordinates: true).count
        }
    }
    result["viewport_0.05deg_limit400_with_coordinates"] = summary(us(viewport))
    result["viewport_mean_curves_returned"] = Double(viewportCounts) / Double(max(1, min(500, samples.count)))
    var wide: [Double] = []
    for sample in samples.prefix(100) {
        let half = 0.15
        timed(&wide) {
            _ = store.curves(minLatitude: sample.lat - half, maxLatitude: sample.lat + half,
                             minLongitude: sample.lon - half, maxLongitude: sample.lon + half,
                             limit: 800, includeCoordinates: false)
        }
    }
    result["viewport_0.3deg_limit800_points_only"] = summary(us(wide))
    var byID: [Double] = []
    var firstByID: [Double] = []
    timed(&firstByID) { _ = store.curve(id: samples[0].id) }
    result["curve_by_id_first_call_ms"] = firstByID[0] / 1000
    for sample in samples.prefix(100) {
        timed(&byID) { _ = store.curve(id: sample.id) }
    }
    result["curve_by_id"] = summary(us(byID))
    var seenByID: [Double] = []
    for sample in samples.prefix(100) {
        _ = store.curves(nearLatitude: sample.lat, longitude: sample.lon, radiusMeters: 550)
        timed(&seenByID) { _ = store.curve(id: sample.id) }
    }
    result["curve_by_id_after_the_curve_was_seen"] = summary(us(seenByID))
    var warm: [Double] = []
    timed(&warm) { store.warmSearchIndex() }
    result["id_and_search_index_build_ms"] = warm[0] / 1000
    var search: [Double] = []
    for query in ["old wire", "haden", "hwy 94", "county road", "main st", "pine", "n 1"] {
        for _ in 0..<20 { timed(&search) { _ = store.searchRoads(query, limit: 8) } }
    }
    result["search_roads_limit8"] = summary(us(search))
    var counties: [Double] = []
    timed(&counties) { _ = store.counties() }
    result["counties_ms"] = counties[0] / 1000
    result["rss_kb_before_open"] = rssBefore
    result["rss_kb_after_open"] = rssOpen
    result["rss_kb_after_queries"] = residentKB()
    result["rss_kb_peak_hwm"] = {
        guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return 0 }
        for line in status.split(separator: "\n") where line.hasPrefix("VmHWM:") {
            return Int(line.split(separator: " ").dropFirst().first ?? "0") ?? 0
        }
        return 0
    }()
    try writeJSON(result, to: cli.options["out"])

case "continuity":
    try runContinuity(options: cli.options, scratch: scratch)

case "dump":
    // Decoded curves as JSON lines, for cross-checking the Swift reader against tools/compact/rydc.py.
    guard let path = cli.options["compact"] else { fatalError("--compact") }
    let store = try CompactCurveStore(fileURL: URL(fileURLWithPath: path))
    let ids = try String(contentsOfFile: cli.options["ids"] ?? "", encoding: .utf8).split(separator: "\n").map(String.init)
    var lines: [String] = []
    for id in ids {
        guard let c = store.curve(id: id) else { lines.append("{\"id\":\"\(id)\",\"missing\":true}"); continue }
        let coords = c.coordinates.map { "[\($0.longitude),\($0.latitude)]" }.joined(separator: ",")
        lines.append("{\"id\":\"\(c.id)\",\"county\":\"\(c.county)\",\"road\":\"\(c.roadName)\",\"paved\":\(c.surface == .paved),\"radius\":\(c.radiusFeet),\"deflection\":\(c.deflectionDegrees),\"lat\":\(c.latitude),\"lon\":\(c.longitude),\"coordinates\":[\(coords)]}")
    }
    try lines.joined(separator: "\n").write(toFile: cli.options["out"] ?? "/dev/stdout", atomically: false, encoding: .utf8)

case "export-lines":
    // Every curve in a RYDU file as BendAhead road-sequence input (ml/bendahead/road_sequences.py --export-lines),
    // read through the app's own RydUStore. Columns follow tools/rydu/export_records.py; the fields BendAhead does not
    // use (chain, radius_code, marker) are 0. Coordinates are the stored 1e-5 degree lattice, written exactly.
    guard let path = cli.options["rydu"] else { fatalError("--rydu") }
    let store = try RydUStore(fileURL: URL(fileURLWithPath: path))
    let out = FileHandle.standardOutput
    out.write("RYDU-EXPORT 1\n".data(using: .utf8)!)
    var seen = Set<String>()
    var buffer = ""
    let step = 0.5
    var lat = -90.0
    while lat < 90 {
        var lon = -180.0
        while lon < 180 {
            for c in store.curves(minLatitude: lat, maxLatitude: lat + step, minLongitude: lon, maxLongitude: lon + step, limit: 10_000_000, includeCoordinates: true) {
                guard seen.insert(c.id).inserted else { continue }
                let parts = c.id.split(separator: "-", omittingEmptySubsequences: false)
                guard parts.count == 3 else { continue }
                let xy = c.coordinates.map { "\(Int(($0.longitude * 1e5).rounded()))\t\(Int(($0.latitude * 1e5).rounded()))" }.joined(separator: "\t")
                let name = c.roadName.replacingOccurrences(of: "\t", with: " ")
                buffer += "\(parts[0])\t\(parts[1])\t\(parts[2])\t0\t\(c.county)\t\(name)\t\(c.surface == .paved ? 1 : 0)\t0\t\(Int(c.deflectionDegrees.rounded()))\t0\t\(c.radiusFeet)\t\(xy)\n"
                if buffer.utf8.count > 1 << 20 { out.write(buffer.data(using: .utf8)!); buffer = "" }
            }
            lon += step
        }
        lat += step
    }
    out.write(buffer.data(using: .utf8)!)
    FileHandle.standardError.write("exported \(seen.count) curves (file says \(store.curveCount))\n".data(using: .utf8)!)

case "equal":
    // Every curve the old store returns for a box, against the same id in the new store, field by field.
    // The geometry comparison is bitwise: the RYDU line must be the stored polyline exactly.
    let stores = try openStores(cli.options)
    let box = (cli.options["box"] ?? "-90,90,-180,180").split(separator: ",").compactMap { Double($0) }
    guard box.count == 4 else { fatalError("--box minLat,maxLat,minLon,maxLon") }
    func everything(_ store: any CurveStore) -> [String: Curve] {
        var all: [String: Curve] = [:]
        let rows = 0.5
        var lat = box[0]
        while lat < box[1] {
            var lon = box[2]
            while lon < box[3] {
                for c in store.curves(minLatitude: lat, maxLatitude: min(box[1], lat + rows), minLongitude: lon, maxLongitude: min(box[3], lon + rows), limit: 10_000_000, includeCoordinates: true) where canWarn(on: c) {
                    all[c.id] = c
                }
                lon += rows
            }
            lat += rows
        }
        return all
    }
    let oldAll = everything(stores.old)
    let newAll = everything(stores.new)
    var mismatch: [String: Int] = [:]
    var examples: [String] = []
    var maxRadiusDelta = 0.0
    var radiusBitDifferences = 0
    var maxMarkerMeters = 0.0
    var maxBoxDeltaDegrees = 0.0
    var markerOver1m = 0
    func bump(_ key: String, _ id: String) { mismatch[key, default: 0] += 1; if examples.count < 10 { examples.append("\(key) \(id)") } }
    for (id, a) in oldAll {
        guard let b = newAll[id] else { bump("missing_in_new", id); continue }
        if a.coordinates.count != b.coordinates.count || zip(a.coordinates, b.coordinates).contains(where: { $0.latitude.bitPattern != $1.latitude.bitPattern || $0.longitude.bitPattern != $1.longitude.bitPattern }) { bump("coordinates_not_bitwise_equal", id) }
        if a.roadName != b.roadName { bump("road_name", id) }
        if a.county != b.county { bump("county", id) }
        if a.surface != b.surface { bump("surface_bit", id) }
        if radiusSignature(a.radiusFeet) != radiusSignature(b.radiusFeet) { bump("radius_signature", id) }
        maxRadiusDelta = max(maxRadiusDelta, abs(a.radiusFeet - b.radiusFeet))
        if a.radiusFeet.bitPattern != b.radiusFeet.bitPattern { radiusBitDifferences += 1 }
        let markerMeters = Geo.distanceMeters(fromLat: a.latitude, fromLon: a.longitude, toLat: b.latitude, toLon: b.longitude)
        maxMarkerMeters = max(maxMarkerMeters, markerMeters)
        if markerMeters > 1 { markerOver1m += 1 }
        maxBoxDeltaDegrees = max(maxBoxDeltaDegrees, abs(a.minLatitude - b.minLatitude), abs(a.maxLatitude - b.maxLatitude), abs(a.minLongitude - b.minLongitude), abs(a.maxLongitude - b.maxLongitude))
        if String(format: "%.0f", a.deflectionDegrees) != String(format: "%.0f", b.deflectionDegrees) { bump("deflection_label", id) }
    }
    for id in newAll.keys where oldAll[id] == nil { bump("extra_in_new", id) }
    var result: [String: Any] = ["old_curves": oldAll.count, "new_curves": newAll.count, "mismatches": mismatch,
                                 "max_radius_delta_ft": maxRadiusDelta, "radius_bit_differences": radiusBitDifferences, "max_marker_displacement_m": maxMarkerMeters, "markers_over_1m": markerOver1m, "max_bbox_delta_degrees": maxBoxDeltaDegrees, "examples": examples]
    result["all_identical"] = mismatch.isEmpty
    try writeJSON(result, to: cli.options["out"])

default:
    print("usage: replay sample|gpx|trace|corpus|synth|bench|continuity|dump|equal (see tools/replay/README.md)")
}
