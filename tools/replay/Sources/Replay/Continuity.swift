import Foundation

// Arkansas continuity: for every warnable curve of the shipped file, drive the curve (both directions, several speeds) through the app's
// engine on the shipped file and on the union file, and check that the warning the shipped file speaks for that curve is still spoken
// at the same place in the union. The two runs see the same fixes, so "same place" is "same fix index" (one fix per second).
//
//   replay continuity --old shipped.sqlite --new union.sqlite --remap remap.tsv --out out.json [--shard 0 --shards 4] [--speeds 8,13,18,24] [--limit N]
//
// Verdict per drive (the old run spoke a warning for the curve at fix f with line L):
//   identical          the union speaks the same line at fix f
//   shift_1_fix        the same line at fix f-1 or f+1
//   speed_1_mph        a line whose first number differs by 1 mph, at f-1...f+1 (a radius that moved by under a percent)
//   speed_changed      a line whose first number differs by more than 1 mph, at f-1...f+1
//   timing_changed     a warning within 12 fixes of f but more than one fix away
//   silent             no warning within 12 fixes

struct ContinuityRow {
    var oldID: String
    var kind: String
    var primary: String
    var newIDs: [String]
}

func hashUnit(_ text: String) -> Double {
    let h = text.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
    var rng = SplitMix64(state: h)
    return rng.unit()
}

func firstNumber(_ line: String) -> Int? {
    var digits = ""
    for ch in line {
        if ch.isNumber { digits.append(ch) } else if !digits.isEmpty { break }
    }
    return Int(digits)
}

func continuityPath(_ curve: Curve, reversed: Bool) -> [(Double, Double)] {
    var path = curve.coordinates.map { ($0.latitude, $0.longitude) }
    if reversed { path.reverse() }
    let head = bearing(from: path[0], to: path[1])
    let tail = bearing(from: path[path.count - 2], to: path[path.count - 1])
    var waypoints: [(Double, Double)] = []
    let runUp = 450.0 + hashUnit(curve.id) * 30
    for back in stride(from: runUp, to: 0.0, by: -10.0) {
        waypoints.append(offset(path[0], meters: -back, bearingDegrees: head))
    }
    waypoints.append(contentsOf: path)
    for ahead in stride(from: 10.0, through: 150.0, by: 10.0) {
        waypoints.append(offset(path[path.count - 1], meters: ahead, bearingDegrees: tail))
    }
    return waypoints
}

func runContinuity(options: [String: String], scratch: String) throws {
    guard let oldPath = options["old"], let newPath = options["new"], let remapPath = options["remap"], let out = options["out"] else {
        fatalError("--old --new --remap --out")
    }
    let shard = Int(options["shard"] ?? "0") ?? 0
    let shards = Int(options["shards"] ?? "1") ?? 1
    let limit = Int(options["limit"] ?? "0") ?? 0
    let speeds = (options["speeds"] ?? "8,13,18,24").split(separator: ",").compactMap { Double($0) }
    let old = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: oldPath))
    let new = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: newPath))

    var rows: [ContinuityRow] = []
    var position = 0
    for line in try String(contentsOfFile: remapPath, encoding: .utf8).split(separator: "\n").dropFirst() {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard f.count >= 8, f[1] == "1" else { continue }
        defer { position += 1 }
        guard position % shards == shard else { continue }
        rows.append(ContinuityRow(oldID: f[0], kind: f[2], primary: f[3], newIDs: f[4].isEmpty ? [] : f[4].split(separator: ";").map(String.init)))
        if limit > 0, rows.count >= limit { break }
    }

    let order = ["identical", "shift_1_fix", "speed_1_mph", "speed_changed", "timing_changed", "silent"]
    var driveCounts: [String: Int] = [:]
    var curveCounts: [String: Int] = [:]
    var byKind: [String: [String: Int]] = [:]
    var details: [[String: Any]] = []
    var notExercised: [String] = []
    var curveRecords: [String] = []
    var carriers: [String: [String: Int]] = [:]
    var oldWarningDrives = 0
    let started = now()
    for (n, row) in rows.enumerated() {
        guard let curve = old.curve(id: row.oldID), curve.coordinates.count >= 2 else { notExercised.append(row.oldID); continue }
        let primary = new.curve(id: row.primary)
        var worst = -1
        var exercised = 0
        for reversed in [false, true] {
            let waypoints = continuityPath(curve, reversed: reversed)
            for speed in speeds {
                let drive = resample(waypoints, speed: speed, name: "\(row.oldID)@\(speed)\(reversed ? "r" : "f")")
                let a = try run(store: old, drive: drive, scratch: scratch, jitter: 0, seed: 0)
                guard let oldHit = a.fixes.enumerated().first(where: { $0.element.spoke != nil && $0.element.matched == row.oldID }) else { continue }
                exercised += 1
                oldWarningDrives += 1
                let b = try run(store: new, drive: drive, scratch: scratch, jitter: 0, seed: 0)
                let oldLine = oldHit.element.spoke ?? ""
                let spokenNear = b.fixes.enumerated().filter { $0.element.spoke != nil && abs($0.offset - oldHit.offset) <= 12 }
                let best = spokenNear.min { lhs, rhs in
                    let l = (abs(lhs.offset - oldHit.offset), lhs.element.spoke == oldLine ? 0 : 1)
                    let r = (abs(rhs.offset - oldHit.offset), rhs.element.spoke == oldLine ? 0 : 1)
                    return l.0 != r.0 ? l.0 < r.0 : l.1 < r.1
                }
                var verdict = "silent"
                if let best {
                    let delta = best.offset - oldHit.offset
                    let line = best.element.spoke ?? ""
                    if abs(delta) > 1 {
                        verdict = "timing_changed"
                    } else if line == oldLine {
                        verdict = delta == 0 ? "identical" : "shift_1_fix"
                    } else if let x = firstNumber(oldLine), let y = firstNumber(line), abs(x - y) <= 1 {
                        verdict = "speed_1_mph"
                    } else {
                        verdict = "speed_changed"
                    }
                    if let id = best.element.matched { carriers[row.oldID, default: [:]][id, default: 0] += 1 }
                }
                driveCounts[verdict, default: 0] += 1
                byKind[row.kind, default: [:]][verdict, default: 0] += 1
                worst = max(worst, order.firstIndex(of: verdict)!)
                if verdict != "identical", verdict != "shift_1_fix", details.count < 4000 {
                    func trace(_ result: RunResult) -> [String] {
                        var out: [String] = []
                        for (i, f) in result.fixes.enumerated() where f.matched != nil || f.spoke != nil {
                            let item = "\(i):\(f.matched ?? "-")\(f.spoke != nil ? "!" : "")"
                            if out.last?.split(separator: ":").dropFirst().first != item.split(separator: ":").dropFirst().first || f.spoke != nil { out.append(item) }
                        }
                        return Array(out.prefix(40))
                    }
                    var entry: [String: Any] = [
                        "old_id": row.oldID, "drive": drive.name, "verdict": verdict, "match_kind": row.kind, "new_ids": row.newIDs,
                        "old_line": oldLine, "old_fix": oldHit.offset, "old_radius_ft": curve.radiusFeet,
                        "old_surface": "\(curve.surface)", "old_class": curve.roadClass,
                    ]
                    if details.count < 600 { entry["old_trace"] = trace(a); entry["new_trace"] = trace(b) }
                    if let best { entry["new_line"] = best.element.spoke ?? ""; entry["new_fix"] = best.offset; entry["new_carrier"] = best.element.matched ?? "" }
                    if let primary {
                        entry["primary_new_radius_ft"] = primary.radiusFeet; entry["primary_new_surface"] = "\(primary.surface)"
                        entry["primary_new_class"] = primary.roadClass; entry["primary_new_flags"] = primary.qualityFlags
                    }
                    details.append(entry)
                }
            }
        }
        let curveVerdict = exercised == 0 ? "not_exercised" : order[worst]
        curveCounts[curveVerdict, default: 0] += 1
        if exercised == 0 { notExercised.append(row.oldID) }
        let carrierText = (carriers[row.oldID] ?? [:]).sorted { $0.value > $1.value }.map { "\($0.key):\($0.value)" }.joined(separator: ";")
        curveRecords.append("\(row.oldID)\t\(row.kind)\t\(curveVerdict)\t\(exercised)\t\(carrierText)")
        carriers[row.oldID] = nil
        if (n + 1) % 2000 == 0 {
            print("shard \(shard): \(n + 1) of \(rows.count) curves, \(Int((now() - started) / 1000)) s")
            fflush(stdout)
        }
    }
    let result: [String: Any] = [
        "shard": shard, "shards": shards, "curves": rows.count, "speeds_mps": speeds,
        "old_warning_drives": oldWarningDrives, "drive_verdicts": driveCounts, "curve_verdicts": curveCounts,
        "verdict_by_match_kind": byKind, "not_exercised_curves": notExercised.count, "not_exercised_examples": Array(notExercised.prefix(200)),
        "details": details, "wall_seconds": (now() - started) / 1000,
    ]
    try writeJSON(result, to: out)
    try curveRecords.joined(separator: "\n").write(toFile: out + ".curves.tsv", atomically: true, encoding: .utf8)
}
