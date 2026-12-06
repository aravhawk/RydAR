import Foundation

private struct CorpusInput: Decodable {
    struct Fix: Decodable {
        let lat: Double
        let lon: Double
        let t: Double
        let speed: Double
        let course: Double
        let hacc: Double
        let sacc: Double
        let age: Double
    }

    let id: String
    let fixes: [Fix]
}

private enum CorpusError: Error {
    case missingOption(String)
    case malformedOutline
    case invalidFix(String)
    case missingWarnedCurve(String)
    case inconsistentLaunchFlags
}

func runCorpus(options: [String: String], scratch: String) throws {
    func require(_ name: String) throws -> String {
        guard let value = options[name] else { throw CorpusError.missingOption(name) }
        return value
    }
    let arm = try require("arm")
    let source = URL(fileURLWithPath: try require("input"))
    let destination = try require("out")
    let defaults = UserDefaults.standard
    defaults.setVolatileDomain([
        UnitSystem.key: UnitSystem.imperial.rawValue,
        UnitSystem.distanceKey: UnitSystem.imperial.rawValue,
        MultiStateFlag.defaultsKey: false,
        OfflineUSFlag.defaultsKey: false,
        VehicleProfile.key: VehicleProfile.car.rawValue,
        AlertLevel.key: AlertLevel.standard.rawValue,
        PersonalizationFlag.defaultsKey: PersonalizationFlag.defaultEnabled,
        SharpTurnFlag.defaultsKey: SharpTurnFlag.defaultEnabled,
        CrossingGuard.defaultsKey: CrossingGuard.defaultEnabled
    ], forName: UserDefaults.argumentDomain)
    guard !MultiStateFlag.isEnabled(defaults), !OfflineUSFlag.isEnabled(defaults) else {
        throw CorpusError.inconsistentLaunchFlags
    }

    let store: any CurveStore
    let coverage: CoverageRegion?
    switch arm {
    case "old", "new":
        let comparison = try openStores(options)
        store = arm == "old" ? comparison.old : comparison.new
        coverage = nil
    case "launch":
        store = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: try require("arkansas-legacy")))
        let data = try Data(contentsOf: URL(fileURLWithPath: try require("arkansas-outline")))
        guard let outline = CoverageRegion.decode(data) else { throw CorpusError.malformedOutline }
        coverage = outline
    default:
        throw CorpusError.missingOption("arm (old, new or launch)")
    }
    _ = FileManager.default.createFile(atPath: destination, contents: nil)
    let out = try FileHandle(forWritingTo: URL(fileURLWithPath: destination))
    defer { try? out.close() }
    let decoder = JSONDecoder()
    let input = try Data(contentsOf: source, options: .mappedIfSafe)
    for (index, row) in input.split(separator: 10).enumerated() {
        let drive = try decoder.decode(CorpusInput.self, from: Data(row))
        let before = now()
        let records = try observeCorpus(drive, store: store, coverage: coverage, scratch: scratch, index: index)
        let result: [String: Any] = [
            "id": drive.id, "fixes": records, "ms": now() - before, "rss_kib": residentKB(),
            "peak_rss_kib": corpusPeakRSS() as Any? ?? NSNull()
        ]
        try out.write(contentsOf: JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) + Data([10]))
    }
}

private func corpusPeakRSS() -> Int? {
    guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8),
          let line = status.split(separator: "\n").first(where: { $0.hasPrefix("VmHWM:") }),
          let size = line.split(whereSeparator: \.isWhitespace).dropFirst().first else { return nil }
    return Int(size)
}

private func observeCorpus(
    _ drive: CorpusInput, store: any CurveStore, coverage: CoverageRegion?, scratch: String, index: Int
) throws -> [[String: Any]] {
    let url = URL(fileURLWithPath: "\(scratch)/corpus-\(index).sqlite")
    defer {
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
    }
    let passLog = try PassLog(databaseURL: url)
    let engine = TripEngine(store: store, passLog: passLog, speech: RecordingSpeech())
    engine.coverageProvider = { coverage }
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
    defer { engine.endTrip() }
    var notices: [String] = []
    engine.onNotice = { notices.append(String(describing: $0)) }
    var tick = 1.0
    var geometry: [String: Curve] = [:]
    return try drive.fixes.map { fix in
        guard abs(fix.lat) <= 90, abs(fix.lon) <= 180, abs(fix.t) <= 86_400 else {
            throw CorpusError.invalidFix(drive.id)
        }
        while tick < fix.t {
            engine.tickNotices(at: start.addingTimeInterval(tick))
            tick += 1
        }
        if tick == fix.t { tick += 1 }
        let moment = start.addingTimeInterval(fix.t)
        let update = engine.handle(fix: LocationFix(
            latitude: fix.lat, longitude: fix.lon, speedMps: fix.speed, speedAccuracyMps: fix.sacc,
            courseDegrees: fix.course, horizontalAccuracyMeters: fix.hacc,
            timestamp: moment.addingTimeInterval(-fix.age)
        ), braking: false, now: moment)
        let warned: [[String: Any]] = try update.warnedCurves.map { member in
            guard let curve = geometry[member.curveID] ?? store.curve(id: member.curveID) else {
                throw CorpusError.missingWarnedCurve(member.curveID)
            }
            geometry[member.curveID] = curve
            let surface = fuseSurface(fileLabel: curve.surface, camera: nil, threshold: DriveRules.materialConfidence).0
            let range = screeningRange(radiusFeet: curve.radiusFeet, surface: surface, tread: engine.tread)
            return ["id": member.curveID, "distance_m": member.distanceMeters,
                    "reach_m": Geo.farthestMeters(latitude: fix.lat, longitude: fix.lon, curve: curve),
                    "advisory_mph": advisorySpeedMPH(range), "warn_above_mph": range.low]
        }
        let record: [String: Any] = [
            "t": fix.t, "matched": update.matchedCurveID as Any? ?? NSNull(),
            "notice": update.advisoryNotice as Any? ?? NSNull(),
            "spoken": (update.prompt == .speak ? update.spokenLine : nil) as Any? ?? NSNull(),
            "warned": warned, "completed": update.completed.map(\.curveID),
            "gps_good": update.gpsGood, "gps_status": update.gpsStatus,
            "availability": String(describing: engine.warningAvailability), "notices": notices,
            "outline_inside": coverage?.covers(latitude: fix.lat, longitude: fix.lon) as Any? ?? NSNull(),
            "outline_inside_margin": coverage?.covers(latitude: fix.lat, longitude: fix.lon,
                                                       marginMeters: CoverageRegion.outsideMarginMeters) as Any? ?? NSNull()
        ]
        notices.removeAll(keepingCapacity: true)
        return record
    }
}
