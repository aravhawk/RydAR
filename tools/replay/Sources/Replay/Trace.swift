import Foundation

private struct RecordedFix: Decodable {
    var fix: Int
    var t: Double
    var lat: Double
    var lon: Double
    var rawCourse: Double
    var rawSpeedAccuracy: Double
    var gps: String
}

func runTrace(options: [String: String], routePath: String?, scratch: String) throws {
    guard (options["old"] == nil) != (options["compact"] == nil),
          let speed = Double(options["speed"] ?? "15"), speed.isFinite, speed > 0,
          let noise = Double(options["course-noise"] ?? "0"), (0...180).contains(noise),
          let jitter = Double(options["time-jitter"] ?? "0"), (0..<0.5).contains(jitter),
          let epoch = Double(options["epoch"] ?? "1800000000"), epoch.isFinite,
          let seed = UInt64(options["seed"] ?? "1") else {
        fatalError("trace requires exactly one of --old or --compact, positive --speed, --course-noise of 0...180 and --time-jitter of 0..<0.5")
    }
    var fixes: [DriveFix]
    let labels: [Int]
    if let capture = options["capture"] {
        let contents = try String(contentsOfFile: capture, encoding: .utf8)
        let decoder = JSONDecoder()
        let rows = try contents.split(separator: "\n").map {
            try decoder.decode(RecordedFix.self, from: Data($0.utf8))
        }.sorted { $0.fix < $1.fix }
        fixes = rows.enumerated().map { index, row in
            let previous = index > 0 ? rows[index - 1] : row
            let course = (0...360).contains(row.rawCourse) ? row.rawCourse :
                bearing(from: (previous.lat, previous.lon), to: (row.lat, row.lon))
            return DriveFix(latitude: row.lat, longitude: row.lon, speed: speed, course: course,
                            elapsed: row.t, age: row.gps == "GPS ready" ? 0 : DriveRules.gpsMaxAgeSeconds + 1,
                            speedAccuracy: row.rawSpeedAccuracy >= 0 ? row.rawSpeedAccuracy : 1)
        }
        labels = rows.map(\.fix)
    } else {
        guard let routePath else { fatalError("trace requires a GPX path or --capture <fix-only JSONL>") }
        let points = try parseGPX(routePath)
        guard points.count >= 2 else { fatalError("trace requires at least two GPX waypoints") }
        if let spacingText = options["spacing"], spacingText != "original" {
            guard let spacing = Double(spacingText), spacing.isFinite, spacing > 0 else {
                fatalError("--spacing must be a positive number of metres or original")
            }
            fixes = resample(points, speed: spacing, name: routePath).fixes
        } else {
            fixes = points.enumerated().map { index, point in
                let start = min(index, points.count - 2)
                return DriveFix(latitude: point.0, longitude: point.1, speed: speed,
                                course: bearing(from: points[start], to: points[start + 1]))
            }
        }
        var courseRNG = SplitMix64(state: seed)
        var timeRNG = SplitMix64(state: seed &+ 1)
        for index in fixes.indices {
            fixes[index].speed = speed
            let offset = (2 * courseRNG.unit() - 1) * noise
            fixes[index].course = (fixes[index].course + offset + 360).truncatingRemainder(dividingBy: 360)
            fixes[index].elapsed = Double(index) + (2 * timeRNG.unit() - 1) * jitter
        }
        labels = Array(fixes.indices)
    }
    let store: any CurveStore
    if let compact = options["compact"] {
        store = try CompactCurveStore(fileURL: URL(fileURLWithPath: compact))
    } else {
        store = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: options["old"]!))
    }
    let result = try run(store: store, drive: Drive(name: routePath ?? "capture", speed: speed, fixes: fixes),
                         scratch: scratch, jitter: 0, seed: seed, start: Date(timeIntervalSince1970: epoch))
    let warnings: [[String: Any]] = result.fixes.enumerated().compactMap { index, fix in
        guard let line = fix.spoke else { return nil }
        return ["fix": labels[index], "line": line, "matched": fix.matched as Any? ?? NSNull(),
                "curves": fix.warned.map { ["id": $0.curveID, "distance_m": $0.distanceMeters] }]
    }
    try writeJSON(["fixes": fixes.count, "warnings": warnings], to: options["out"])
}
