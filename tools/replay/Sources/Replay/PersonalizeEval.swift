import Foundation

// WS12 evaluation: simulated drivers on the GPX fixtures, run through the app's real TripEngine,
// once with personalization off (base engine, including its existing timing memory) and once on.
// The drivers are models, not people. See docs/PERSONALIZATION.md for what that does and does not show.

struct SimProfile {
    var name: String
    var mode: DriverMode
    var cruise: Double
    var reaction: Double
    var seeDistance: Double
    var decel: Double
    var complianceWarned: Double
    var complianceSelf: Double
    var night: Bool
    var darkReactionExtra: Double = 0
    var darkSeeFactor: Double = 1
}

let simProfiles: [SimProfile] = [
    SimProfile(name: "typical", mode: .adult, cruise: 17, reaction: 1.5, seeDistance: 180, decel: 2.2, complianceWarned: 1.0, complianceSelf: 1.15, night: false),
    SimProfile(name: "cautious", mode: .adult, cruise: 15, reaction: 1.0, seeDistance: 220, decel: 1.6, complianceWarned: 0.95, complianceSelf: 1.0, night: false),
    SimProfile(name: "fast-late-braker", mode: .adult, cruise: 22, reaction: 3.0, seeDistance: 70, decel: 4.0, complianceWarned: 1.1, complianceSelf: 1.35, night: false),
    SimProfile(name: "harsh-braker", mode: .adult, cruise: 19, reaction: 2.0, seeDistance: 100, decel: 5.0, complianceWarned: 1.0, complianceSelf: 1.2, night: false),
    SimProfile(name: "night-driver", mode: .adult, cruise: 18, reaction: 1.5, seeDistance: 200, decel: 2.5, complianceWarned: 1.0, complianceSelf: 1.15, night: true, darkReactionExtra: 2.0, darkSeeFactor: 0.45),
    SimProfile(name: "teen", mode: .under18, cruise: 20, reaction: 2.5, seeDistance: 100, decel: 3.0, complianceWarned: 1.15, complianceSelf: 1.3, night: false),
]

func fnv(_ text: String) -> UInt64 {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
    return hash
}

struct SimPassMetric {
    var curveID: String
    var warned: Bool
    var warnDistance: Double?
    var warnSeconds: Double?
    var entryOverMPH: Double?
    var peakDecel: Double
    var onsetDistance: Double?
    var late: Bool
}

struct SimTrip {
    var passes: [SimPassMetric]
    var spokenCount: Int
    var fixes: [LocationFix]
}

struct SimRoute {
    var name: String
    var waypoints: [(Double, Double)]
    var cumulative: [Double]
    var length: Double { cumulative.last ?? 0 }

    init(name: String, waypoints raw: [(Double, Double)]) {
        var points = raw
        if let last = points.last, let before = points.dropLast().last {
            points.append(offset(last, meters: 250, bearingDegrees: bearing(from: before, to: last)))
        }
        self.name = name
        waypoints = points
        var total = [0.0]
        for index in 1..<points.count {
            total.append(total[index - 1] + Geo.distanceMeters(
                fromLat: points[index - 1].0, fromLon: points[index - 1].1,
                toLat: points[index].0, toLon: points[index].1))
        }
        cumulative = total
    }

    func place(at distance: Double) -> (lat: Double, lon: Double, course: Double) {
        var index = 1
        while index < waypoints.count - 1, cumulative[index] < distance { index += 1 }
        let a = waypoints[index - 1], b = waypoints[index]
        let span = max(cumulative[index] - cumulative[index - 1], 1e-9)
        let t = max(0, min(1, (distance - cumulative[index - 1]) / span))
        return (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, bearing(from: a, to: b))
    }
}

func localDate(hour: Int, day: Int) -> Date {
    var components = DateComponents()
    components.year = 2026; components.month = 12; components.day = 1 + day % 20
    components.hour = hour; components.minute = 10
    return Calendar.current.date(from: components) ?? Date(timeIntervalSince1970: 1_800_000_000)
}

func gaussian(_ seed: UInt64) -> Double {
    var g = SplitMix64(state: seed)
    return g.gauss()
}

/// One trip. The driver cruises, sees each curve at its own look distance, hears the engine's real
/// warning, reacts after a reaction time, brakes at a constant deceleration to a target speed and
/// then picks the cruise speed back up.
func simulate(engine: TripEngine, store: any CurveStore, route: SimRoute, profile: SimProfile, trip: Int) throws -> SimTrip {
    let start = localDate(hour: profile.night ? 22 : 14, day: trip)
    try engine.beginTrip(driverMode: profile.mode, at: start, startSensors: false)
    defer { engine.endTrip() }
    struct CurveState {
        var warnedAt: Int?
        var heardAdvisory: Double?
        var braking = false
        var target = 0.0
        var seeDistance = 0.0
        var reaction = 0.0
        var decel = 0.0
        var minDistance = Double.greatestFiniteMagnitude
        var entry: Double?
        var peakDecel = 0.0
        var baseAdvisory = 0.0
        var warnDistance: Double?
        var warnSpeed: Double?
        var passed = false
    }
    var states: [String: CurveState] = [:]
    let tripSeed = fnv("\(profile.name)|\(route.name)|\(trip)")
    var cruise = max(5, profile.cruise * (1 + 0.06 * gaussian(tripSeed)))
    cruise = min(32, cruise)
    var position = 0.0
    var speed = cruise
    var second = 0
    var lastDecel = 0.0
    var spoken = 0
    var fixes: [LocationFix] = []
    var results: [SimPassMetric] = []
    while position < route.length + 20 {
        let place = route.place(at: position)
        let now = start.addingTimeInterval(Double(second))
        let fix = LocationFix(
            latitude: place.lat, longitude: place.lon, speedMps: speed, speedAccuracyMps: 0.5,
            courseDegrees: place.course, horizontalAccuracyMeters: 5, timestamp: now
        )
        fixes.append(fix)
        let update = engine.handle(fix: fix, braking: lastDecel >= 0.5, brakeDecel: lastDecel, now: now)
        if update.prompt == .speak {
            spoken += 1
            for warned in update.warnedCurves {
                var state = states[warned.curveID] ?? CurveState()
                if state.warnedAt == nil {
                    state.warnedAt = second
                    state.warnDistance = warned.distanceMeters
                    state.warnSpeed = speed
                    state.heardAdvisory = Double(advisorySpeedMPH(update.screeningRange ?? ScreeningRange(low: 0, high: 0)))
                }
                states[warned.curveID] = state
            }
        }
        for pass in update.completed {
            let state = states[pass.curveID]
            let base = baseLookAheadMeters(speedMps: speed)
            results.append(SimPassMetric(
                curveID: pass.curveID,
                warned: state?.warnedAt != nil,
                warnDistance: state?.warnDistance,
                warnSeconds: state.flatMap { s in s.warnDistance.map { $0 / max(1, s.warnSpeed ?? 1) } },
                entryOverMPH: state?.entry.map { $0 * 2.23694 - (state?.baseAdvisory ?? 0) },
                peakDecel: state?.peakDecel ?? 0,
                onsetDistance: pass.brakingDistanceMeters,
                late: pass.late && base > 0
            ))
        }
        if let id = update.matchedCurveID, let distance = update.distanceMeters, !(states[id]?.passed ?? false) {
            var state = states[id] ?? CurveState()
            if state.baseAdvisory == 0, let curve = store.curve(id: id) {
                let range = screeningRange(radiusFeet: curve.radiusFeet, surface: curve.surface, tread: .unsure)
                state.baseAdvisory = Double(advisorySpeedMPH(range))
                var draw = SplitMix64(state: fnv("\(tripSeed)|\(id)"))
                let dark = profile.night
                state.seeDistance = profile.seeDistance * (dark ? profile.darkSeeFactor : 1) * max(0.5, 1 + 0.2 * draw.gauss())
                state.reaction = max(0.3, profile.reaction + (dark ? profile.darkReactionExtra : 0) + 0.5 * draw.gauss())
                state.decel = max(0.8, profile.decel * (1 + 0.15 * draw.gauss()))
            }
            if distance > state.minDistance + DriveRules.passClearMeters { state.passed = true; state.braking = false }
            state.minDistance = min(state.minDistance, distance)
            if state.entry == nil, distance <= 25 { state.entry = speed }
            if !state.braking, !state.passed {
                let heard = state.warnedAt.map { Double(second - $0) >= state.reaction } ?? false
                if heard || distance <= state.seeDistance {
                    state.braking = true
                    state.target = (state.heardAdvisory.map { $0 * profile.complianceWarned } ?? state.baseAdvisory * profile.complianceSelf) / 2.23694
                }
            }
            states[id] = state
        }
        let active = states.values.filter { $0.braking && !$0.passed }
        var desired = cruise
        var brakeRate = 1.2
        if let tightest = active.min(by: { $0.target < $1.target }) {
            desired = min(cruise, tightest.target)
            brakeRate = tightest.decel
        }
        let next = speed + max(-brakeRate, min(1.2, desired - speed))
        lastDecel = max(0, speed - next)
        if lastDecel > 0 {
            for (key, state) in states where state.braking && !state.passed {
                var updated = state
                updated.peakDecel = max(state.peakDecel, lastDecel)
                states[key] = updated
            }
        }
        position += (speed + next) / 2
        speed = max(1, next)
        second += 1
    }
    return SimTrip(passes: results, spokenCount: spoken, fixes: fixes)
}

func mean(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }

func replayDecisions(
    fixes: [LocationFix], store: any CurveStore, log: PassLog, mode: DriverMode, profile: DriverProfile?
) throws -> (spokeAt: [Int], lookAhead: [Int: Double], low: [Int: Double], focus: [Int: String], advisory: [Int: Int]) {
    var matcher = TripMatcher()
    matcher.begin(driverMode: mode)
    var spoke: [Int] = []
    var look: [Int: Double] = [:], low: [Int: Double] = [:], focus: [Int: String] = [:], advisory: [Int: Int] = [:]
    let net = (try? log.onsetNet()) ?? OnsetNet.initial
    for (index, fix) in fixes.enumerated() {
        let nearby = store.curves(nearLatitude: fix.latitude, longitude: fix.longitude, radiusMeters: DriveRules.searchRadiusMeters)
        let update = matcher.ingest(
            fix: fix, nearby: nearby,
            memoryForContext: { (try? log.memory(for: $0)) ?? ApproachMemory(latePasses: 0, earlyPasses: 0) },
            curveMemory: { (try? log.curveMemory(for: $0)) ?? ApproachMemory(latePasses: 0, earlyPasses: 0) },
            contextOnset: { (try? log.onset(forContext: $0)) ?? .empty },
            curveOnset: { (try? log.onset(forCurve: $0)) ?? .empty },
            onsetNet: { net },
            personalization: profile.map { PersonalizationInput(profile: $0) },
            now: fix.timestamp
        )
        if update.prompt == .speak { spoke.append(index) }
        if let value = update.lookAheadMeters { look[index] = value }
        if let range = update.screeningRange { low[index] = range.low }
        if let id = update.matchedCurveID { focus[index] = id }
        if let notice = update.advisoryNotice, let mph = notice.split(whereSeparator: { !$0.isNumber }).last.flatMap({ Int($0) }) { advisory[index] = mph }
    }
    return (spoke, look, low, focus, advisory)
}

func runPersonalizationEval(options: [String: String], gpxPaths: [String]) throws {
    guard let oldPath = options["old"], let out = options["out"] else { fatalError("--old --out and GPX files") }
    let trips = Int(options["trips"] ?? "30") ?? 30
    let store = try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: oldPath))
    var routes: [SimRoute] = []
    for path in gpxPaths {
        let waypoints = try parseGPX(path)
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        routes.append(SimRoute(name: name, waypoints: waypoints))
        routes.append(SimRoute(name: name + "-reverse", waypoints: Array(waypoints.reversed())))
    }
    let scratchDir = options["scratch"] ?? NSTemporaryDirectory() + "rydar-ws12"
    try? FileManager.default.createDirectory(atPath: scratchDir, withIntermediateDirectories: true)
    var profileResults: [[String: Any]] = []
    var totalViolations = 0
    var violationKinds: [String: Int] = [:]
    var totalShadowFixes = 0
    var totalShadowWarnings = 0
    for profile in simProfiles {
        var seriesBase: [[Double]] = []
        var seriesPers: [[Double]] = []
        var perTrip: [[String: Any]] = []
        var lastPersPasses: [SimPassMetric] = []
        var lastBasePasses: [SimPassMetric] = []
        var profileSnapshots: [[Double]] = []
        var spokenBase: [Double] = [], spokenPers: [Double] = []
        var passesPerTrip = 0
        var tripLead: [[(base: Double, pers: Double)]] = []
        for route in routes {
            var logs: [PassLog] = []
            var engines: [TripEngine] = []
            for arm in 0..<2 {
                let url = URL(fileURLWithPath: "\(scratchDir)/\(profile.name)-\(route.name)-\(arm).sqlite")
                for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
                let log = try PassLog(databaseURL: url)
                let engine = TripEngine(store: store, passLog: log, speech: RecordingSpeech())
                engine.personalizationOverride = arm == 1
                engine.dashEnabled = false
                logs.append(log)
                engines.append(engine)
            }
            var base: [SimTrip] = []
            var pers: [SimTrip] = []
            for trip in 0..<trips {
                base.append(try simulate(engine: engines[0], store: store, route: route, profile: profile, trip: trip))
                pers.append(try simulate(engine: engines[1], store: store, route: route, profile: profile, trip: trip))
                let s = (try? logs[1].profile()) ?? .empty
                if route.name == routes[0].name {
                    profileSnapshots.append([Double(s.passes), s.brakeLateSeconds.value, s.entryRatio.value, s.peakDecel.value])
                }
            }
            var leads: [(base: Double, pers: Double)] = []
            for trip in 0..<trips {
                leads.append((mean(base[trip].passes.compactMap(\.warnSeconds)), mean(pers[trip].passes.compactMap(\.warnSeconds))))
            }
            tripLead.append(leads)
            let tail = max(0, trips - 10)..<trips
            lastBasePasses += tail.flatMap { base[$0].passes }
            lastPersPasses += tail.flatMap { pers[$0].passes }
            spokenBase += tail.map { Double(base[$0].spokenCount) }
            spokenPers += tail.map { Double(pers[$0].spokenCount) }
            passesPerTrip = max(passesPerTrip, pers[0].passes.count)
            for trip in 0..<trips {
                seriesBase.append([Double(trip), mean(base[trip].passes.compactMap(\.warnDistance)), mean(base[trip].passes.compactMap(\.warnSeconds))])
                seriesPers.append([Double(trip), mean(pers[trip].passes.compactMap(\.warnDistance)), mean(pers[trip].passes.compactMap(\.warnSeconds))])
            }

            // Shadow check: the last personalized trip's own fixes, decided twice by the same engine state.
            if let fixes = pers.last?.fixes {
                let learned = try logs[1].profile()
                let off = try replayDecisions(fixes: fixes, store: store, log: logs[1], mode: profile.mode, profile: nil)
                let on = try replayDecisions(fixes: fixes, store: store, log: logs[1], mode: profile.mode, profile: learned)
                totalShadowFixes += fixes.count
                totalShadowWarnings += off.spokeAt.count
                func violation(_ kind: String) {
                    totalViolations += 1
                    violationKinds[kind, default: 0] += 1
                }
                if let first = off.spokeAt.first {
                    if on.spokeAt.first.map({ $0 > first }) ?? true { violation("first_warning_later_or_missing") }
                }
                if on.spokeAt.count < min(1, off.spokeAt.count) { violation("fewer_warnings") }
                for (fix, look) in off.lookAhead where on.focus[fix] == off.focus[fix] {
                    if let other = on.lookAhead[fix], other < look - 1e-9 { violation("shorter_lookahead") }
                    if let a = off.low[fix], let b = on.low[fix], b > a + 1e-9 { violation("higher_suggested_speed") }
                    if let a = off.advisory[fix], let b = on.advisory[fix], b > a { violation("higher_advisory_number") }
                }
            }
            _ = tripLead
            perTrip.append([
                "route": route.name,
                "base_warn_distance_m": seriesBase.suffix(trips).map { $0[1] },
                "personalized_warn_distance_m": seriesPers.suffix(trips).map { $0[1] },
            ])
        }

        func stats(_ passes: [SimPassMetric]) -> [String: Double] {
            let warned = passes.filter { $0.warned }
            return [
                "passes": Double(passes.count),
                "warned_share": passes.isEmpty ? 0 : Double(warned.count) / Double(passes.count),
                "warn_distance_m": mean(warned.compactMap(\.warnDistance)),
                "warn_seconds": mean(warned.compactMap(\.warnSeconds)),
                "entry_over_advisory_mph": mean(passes.compactMap(\.entryOverMPH)),
                "peak_decel_mps2": mean(passes.filter { $0.peakDecel > 0 }.map(\.peakDecel)),
                "harsh_brake_share": passes.isEmpty ? 0 : Double(passes.filter { $0.peakDecel >= 3.0 }.count) / Double(passes.count),
                "late_share": passes.isEmpty ? 0 : Double(passes.filter(\.late).count) / Double(passes.count),
            ]
        }
        let baseStats = stats(lastBasePasses)
        let persStats = stats(lastPersPasses)

        // Learning curve: per trip, mean warn seconds across routes; converged once it stays within 10 percent
        // (or 0.5 s) of the mean of the last five trips.
        var perTripSeconds: [Double] = []
        for trip in 0..<trips {
            perTripSeconds.append(mean(tripLead.map { $0[trip].pers }.filter { $0 > 0 }))
        }
        let finalLevel = mean(Array(perTripSeconds.suffix(5)))
        var converged = trips
        for trip in 0..<trips {
            let ok = perTripSeconds[trip...].allSatisfy { abs($0 - finalLevel) <= max(0.5, 0.1 * finalLevel) }
            if ok { converged = trip; break }
        }
        var baseSeconds: [Double] = []
        for trip in 0..<trips { baseSeconds.append(mean(tripLead.map { $0[trip].base }.filter { $0 > 0 })) }
        var curvePassesAtConvergence = 0
        if converged < profileSnapshots.count { curvePassesAtConvergence = Int(profileSnapshots[converged][0]) }

        profileResults.append([
            "profile": profile.name,
            "mode": profile.mode.rawValue,
            "base": baseStats,
            "personalized": persStats,
            "warn_distance_gain_m": (persStats["warn_distance_m"] ?? 0) - (baseStats["warn_distance_m"] ?? 0),
            "warn_seconds_gain": (persStats["warn_seconds"] ?? 0) - (baseStats["warn_seconds"] ?? 0),
            "warnings_per_trip_base": mean(spokenBase),
            "warnings_per_trip_personalized": mean(spokenPers),
            "convergence_trip_index": converged,
            "convergence_curve_passes": curvePassesAtConvergence,
            "warn_seconds_by_trip_base": baseSeconds,
            "warn_seconds_by_trip_personalized": perTripSeconds,
            "learned_profile_by_trip_route0": profileSnapshots,
        ])
        _ = perTrip
        _ = passesPerTrip
    }
    let result: [String: Any] = [
        "routes": routes.map(\.name),
        "trips_per_route": trips,
        "profiles": profileResults,
        "shadow_invariants": [
            "fixes_checked": totalShadowFixes,
            "base_warnings_in_checked_drives": totalShadowWarnings,
            "violations": totalViolations,
            "violation_kinds": violationKinds,
        ],
    ]
    try writeJSON(result, to: out)
    print("wrote \(out); shadow violations: \(totalViolations) over \(totalShadowFixes) fixes")
}
