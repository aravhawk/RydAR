import Foundation

// Validation Lab harness. Compiled together with the app's own engine sources (TripEngine, Screening,
// PassLog, SQLiteCurveStore, CompactCurveStore, RydUStore ...) symlinked from one source tree's ios/RydAR,
// exactly the file set that tree's tools/replay compiles. It adds nothing to the logic under test:
// it reads pre-generated fixes (JSON lines) and writes what the engine said at every fix.
//
//   lab-harness --store ship|sqlite|compact --sqlite P [--rydu P --outline P] [--compact P]
//               --episodes E.jsonl --out O.jsonl [--shard K/N] [--scratch DIR] [--inject none|drop-first|delayK|wrong-id]
//
// --inject mutates the harness's copy of the engine output after the engine ran (test-only, for the
// positive defect-detection gate). It never changes the engine.

final class SilentSpeech: PromptPlaying {
    func speakWarning(_ line: String) throws {}
}

func parseArgs() -> [String: String] {
    var out: [String: String] = [:]
    var it = CommandLine.arguments.dropFirst().makeIterator()
    while let a = it.next() {
        guard a.hasPrefix("--") else { continue }
        out[String(a.dropFirst(2))] = it.next() ?? ""
    }
    return out
}

let opts = parseArgs()
func need(_ k: String) -> String {
    guard let v = opts[k] else { FileHandle.standardError.write("missing --\(k)\n".data(using: .utf8)!); exit(2) }
    return v
}

func openStore() throws -> any CurveStore {
    let kind = opts["store"] ?? "sqlite"
    switch kind {
    case "sqlite":
        return try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: need("sqlite")))
    case "compact":
        return try CompactCurveStore(fileURL: URL(fileURLWithPath: need("compact")))
    case "ship":
        let legacy = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: need("sqlite")))
        let national = try RydUStore(fileURL: URL(fileURLWithPath: need("rydu")))
        guard let outline = CoverageRegion.decode(try Data(contentsOf: URL(fileURLWithPath: need("outline")))) else {
            fatalError("cannot decode outline")
        }
        return OfflineNationalCurveStore(arkansas: legacy, national: national, arkansasRegion: outline)
    default:
        fatalError("unknown --store \(kind)")
    }
}

func fmt(_ v: Double?) -> Any { v.map { (($0 * 100).rounded() / 100) } ?? NSNull() }

let store = try openStore()   // opened once per worker, read-only, reused by every episode
let inject = opts["inject"] ?? "none"
let scratch = opts["scratch"] ?? NSTemporaryDirectory()
try FileManager.default.createDirectory(atPath: scratch, withIntermediateDirectories: true)
var shardK = 0, shardN = 1
if let s = opts["shard"] {
    let p = s.split(separator: "/").compactMap { Int($0) }
    shardK = p[0]; shardN = p[1]
}
let input = try String(contentsOfFile: need("episodes"), encoding: .utf8)
FileManager.default.createFile(atPath: need("out"), contents: nil)
let outHandle = FileHandle(forWritingAtPath: need("out"))!
let start = Date(timeIntervalSince1970: 1_800_000_000)
var done = 0, fixesDone = 0
let progressEvery = Int(opts["progress"] ?? "1000") ?? 1000

for (lineNo, raw) in input.split(separator: "\n").enumerated() {
    guard lineNo % shardN == shardK else { continue }
    guard let ep = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
          let id = ep["id"] as? String, let fixes = ep["fixes"] as? [[Double]] else { continue }
    // Fresh PassLog (approach memory) per episode: trip state never leaks between episodes or workers.
    let dbPath = "\(scratch)/ep-\(shardK)-\(lineNo).sqlite"
    let log = try PassLog(databaseURL: URL(fileURLWithPath: dbPath))
    let engine = TripEngine(store: store, passLog: log, speech: SilentSpeech())
    try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
    var rows: [[Any]] = []
    var cues: [[String: Any]] = []
    var passes: [String] = []
    for (i, f) in fixes.enumerated() {
        // f = [lat, lon, speed m/s, course deg, t seconds]
        let moment = start.addingTimeInterval(f[4])
        let u = engine.handle(
            fix: LocationFix(latitude: f[0], longitude: f[1], speedMps: f[2], speedAccuracyMps: 1,
                             courseDegrees: f[3], horizontalAccuracyMeters: 5, timestamp: moment),
            braking: false, now: moment)
        let spoke: String? = u.prompt == .speak ? u.spokenLine : nil
        rows.append([u.matchedCurveID ?? NSNull(), fmt(u.distanceMeters), u.advisoryNotice ?? NSNull(), spoke ?? NSNull()])
        if let spoke {
            cues.append(["fix": i, "t": f[4], "line": spoke, "curves": u.warnedCurves.map(\.curveID)])
        }
        passes.append(contentsOf: u.completed.map(\.curveID))
    }
    engine.endTrip()
    for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbPath + suffix) }
    switch inject {
    case "drop-first": if !cues.isEmpty { let c = cues.removeFirst(); rows[c["fix"] as! Int][3] = NSNull() }
    case let m where m.hasPrefix("delay"):
        let k = Int(m.dropFirst(5)) ?? 2
        cues = cues.map { c in
            var c = c; let i = min((c["fix"] as! Int) + k, fixes.count - 1)
            rows[c["fix"] as! Int][3] = NSNull(); rows[i][3] = c["line"]!; c["fix"] = i; c["t"] = fixes[i][4]; return c }
    case "wrong-id": cues = cues.map { c in var c = c; c["curves"] = (c["curves"] as! [String]).map { $0 + "-x" }; return c }
    default: break
    }
    let rec: [String: Any] = ["id": id, "n": fixes.count, "cues": cues, "passes": passes, "fixes": rows]
    outHandle.write(try JSONSerialization.data(withJSONObject: rec, options: [.sortedKeys]) + Data("\n".utf8))
    done += 1; fixesDone += fixes.count
    if done % progressEvery == 0 {
        FileHandle.standardError.write("progress shard \(shardK)/\(shardN): \(done) episodes, \(fixesDone) fixes\n".data(using: .utf8)!)
    }
}
try outHandle.close()
FileHandle.standardError.write("done shard \(shardK)/\(shardN): \(done) episodes, \(fixesDone) fixes\n".data(using: .utf8)!)
