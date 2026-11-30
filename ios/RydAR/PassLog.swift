import Foundation

struct CompletedPass: Equatable {
    var curveID: String
    var direction: String
    var effectiveSpeedMPH: Double
    var vLoMPH: Double
    var vHiMPH: Double
    var spoke: Bool
    var hourBucket: Int
    var late: Bool
    var surfaceUsed: RoadSurface
    var radiusBand: String
    var lookAheadMeters: Double
    var contextKey: String
    var brakingDistanceMeters: Double? = nil
    /// Not stored. record() reads these while it trains the onset network.
    var onsetSpeedMps: Double? = nil
    var onsetRadiusFeet: Double? = nil
    /// Not stored either. They feed the personalization profile and nothing else.
    var dark = false
    var wet = false
    var peakDecelMps2: Double? = nil
    /// Distance to the curve when its warning was given, so reaction time is measured from the warning.
    var warnDistanceMeters: Double? = nil
}

struct StoredPass: Equatable {
    var id: String
    var tripID: String
    var pass: CompletedPass
}

struct TripRecord: Equatable {
    var id: String
    var startedAt: String
    var driverMode: DriverMode
    var notes: String?
}

struct ContextCount: Equatable {
    var key: String
    var latePasses: Int
    var earlyPasses: Int
}

/// Braking onset inside the base look-ahead, or speed still above vLo inside 40 m.
/// The onset test is strict: braking exactly at the look-ahead distance is the start
/// of the window, not inside it.
func passWasLate(
    brakingOnsetDistanceMeters: Double?,
    baseLookAheadMeters: Double,
    fastAboveRangeInsideFortyMeters: Bool
) -> Bool {
    if let onset = brakingOnsetDistanceMeters, onset < baseLookAheadMeters {
        return true
    }
    return fastAboveRangeInsideFortyMeters
}

/// Uses lookAheadMeters at 20 m/s, where the 1.4 factor stays under the 450 m cap.
func contextSaysLate(_ memory: ApproachMemory) -> Bool {
    let quiet = VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false)
    let speed = 20.0
    return lookAheadMeters(speedMps: speed, memory: memory, vision: quiet)
        > baseLookAheadMeters(speedMps: speed) + 0.001
}

final class PassLog {
    /// Stored in the file's `user_version`. Raise it with a migration step in `init` when a table changes.
    static let schemaVersion = 1

    private let connection: SQLiteConnection
    private let lock = NSLock()
    private let dates = ISO8601DateFormatter()

    init(databaseURL: URL) throws {
        connection = try SQLiteConnection(url: databaseURL, readonly: false)
        try connection.execute("PRAGMA foreign_keys = ON;")
        try connection.execute("PRAGMA journal_mode=WAL;")
        try connection.execute(
            """
            CREATE TABLE IF NOT EXISTS trips (
              id TEXT PRIMARY KEY,
              started_at TEXT NOT NULL,
              driver_mode TEXT NOT NULL,
              notes TEXT
            );
            CREATE TABLE IF NOT EXISTS trip_passes (
              id TEXT PRIMARY KEY,
              trip_id TEXT NOT NULL,
              curve_id TEXT NOT NULL,
              direction TEXT,
              v_eff_mph REAL,
              v_lo_mph REAL,
              v_hi_mph REAL,
              spoke INTEGER NOT NULL DEFAULT 0,
              hour_bucket INTEGER,
              late INTEGER NOT NULL DEFAULT 0,
              surface_used TEXT,
              radius_band TEXT,
              look_ahead_m REAL,
              braking_m REAL,
              FOREIGN KEY (trip_id) REFERENCES trips (id)
            );
            CREATE TABLE IF NOT EXISTS approach_memory (
              context_key TEXT PRIMARY KEY,
              late_passes INTEGER NOT NULL DEFAULT 0,
              early_passes INTEGER NOT NULL DEFAULT 0,
              onset_count INTEGER NOT NULL DEFAULT 0,
              onset_sum_m REAL NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS driver_profile (
              id INTEGER PRIMARY KEY CHECK (id = 1),
              profile TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS curve_memory (
              curve_id TEXT PRIMARY KEY,
              late_passes INTEGER NOT NULL DEFAULT 0,
              early_passes INTEGER NOT NULL DEFAULT 0,
              onset_count INTEGER NOT NULL DEFAULT 0,
              onset_sum_m REAL NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS curve_id_remaps (
              version TEXT PRIMARY KEY,
              applied_at TEXT NOT NULL,
              curves_moved INTEGER NOT NULL
            );
            """
        )
        try connection.execute("CREATE INDEX IF NOT EXISTS trip_passes_curve ON trip_passes (curve_id);")
        try connection.execute("DROP TABLE IF EXISTS approach_model;")
        try ensureBrakingColumn()
        try ensureOnsetColumns()
        try ensureOnsetNet()
        try migratePassengerTrips()
        try connection.execute("PRAGMA user_version = \(Self.schemaVersion);")
    }

    /// Passenger mode is gone. Those trips are Driver trips.
    private func migratePassengerTrips() throws {
        try connection.execute("UPDATE trips SET driver_mode = 'adult' WHERE driver_mode = 'passenger';")
    }

    /// Copies made before braking distance was stored still open.
    private func ensureBrakingColumn() throws {
        var names: [String] = []
        try connection.query("PRAGMA table_info(trip_passes)") { statement in
            names.append(self.connection.text(statement, 1))
        }
        if !names.contains("braking_m") {
            try connection.execute("ALTER TABLE trip_passes ADD COLUMN braking_m REAL;")
        }
    }

    private func ensureOnsetColumns() throws {
        for table in ["approach_memory", "curve_memory"] {
            var names: [String] = []
            try connection.query("PRAGMA table_info(\(table))") { statement in
                names.append(self.connection.text(statement, 1))
            }
            if !names.contains("onset_count") {
                try connection.execute("ALTER TABLE \(table) ADD COLUMN onset_count INTEGER NOT NULL DEFAULT 0;")
            }
            if !names.contains("onset_sum_m") {
                try connection.execute("ALTER TABLE \(table) ADD COLUMN onset_sum_m REAL NOT NULL DEFAULT 0;")
            }
        }
    }

    /// One row of onset-network weights. Old databases get the table at open.
    private func ensureOnsetNet() throws {
        try connection.execute(
            """
            CREATE TABLE IF NOT EXISTS onset_net (
              id INTEGER PRIMARY KEY CHECK (id = 1),
              sample_count INTEGER NOT NULL,
              weights TEXT NOT NULL,
              bias TEXT NOT NULL
            );
            """
        )
    }

    func startTrip(mode: DriverMode, at date: Date = Date(), notes: String? = nil) throws -> String {
        let id = UUID().uuidString
        let started = dates.string(from: date)
        lock.lock()
        defer { lock.unlock() }
        try connection.run(
            "INSERT INTO trips (id, started_at, driver_mode, notes) VALUES (?, ?, ?, ?)"
        ) { statement in
            connection.bind(statement, 1, id)
            connection.bind(statement, 2, started)
            connection.bind(statement, 3, mode.rawValue)
            if let notes {
                connection.bind(statement, 4, notes)
            } else {
                connection.bindNull(statement, 4)
            }
        }
        return id
    }

    func trip(id: String) throws -> TripRecord? {
        lock.lock()
        defer { lock.unlock() }
        var found: TripRecord?
        try connection.query(
            "SELECT id, started_at, driver_mode, notes FROM trips WHERE id = ?",
            { statement in
                guard let mode = DriverMode.fromStored(self.connection.text(statement, 2)) else { return }
                let notes = self.connection.isNull(statement, 3) ? nil : self.connection.text(statement, 3)
                found = TripRecord(
                    id: self.connection.text(statement, 0),
                    startedAt: self.connection.text(statement, 1),
                    driverMode: mode,
                    notes: notes
                )
            },
            bind: { statement in
                self.connection.bind(statement, 1, id)
            }
        )
        return found
    }

    /// The pass row is always kept. `learn: false` leaves the timing memory, the onset network and
    /// the personalization profile as they were, so a trip that must not teach the app (a study trip
    /// with warnings muted) cannot change a later warning. `personalize` is the Settings switch: the
    /// profile is only written while it is on.
    func record(_ pass: CompletedPass, tripID: String, learn: Bool = true, personalize: Bool = false) throws {
        let id = UUID().uuidString
        lock.lock()
        defer { lock.unlock() }
        try connection.execute("BEGIN IMMEDIATE")
        do {
            let onsetCount = pass.brakingDistanceMeters == nil ? 0 : 1
            let onsetSum = pass.brakingDistanceMeters ?? 0
            try connection.run(
                """
                INSERT INTO trip_passes (
                  id, trip_id, curve_id, direction, v_eff_mph, v_lo_mph, v_hi_mph,
                  spoke, hour_bucket, late, surface_used, radius_band, look_ahead_m, braking_m
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            ) { statement in
                connection.bind(statement, 1, id)
                connection.bind(statement, 2, tripID)
                connection.bind(statement, 3, pass.curveID)
                connection.bind(statement, 4, pass.direction)
                connection.bind(statement, 5, pass.effectiveSpeedMPH)
                connection.bind(statement, 6, pass.vLoMPH)
                connection.bind(statement, 7, pass.vHiMPH)
                connection.bind(statement, 8, pass.spoke ? 1 : 0)
                connection.bind(statement, 9, pass.hourBucket)
                connection.bind(statement, 10, pass.late ? 1 : 0)
                connection.bind(statement, 11, pass.surfaceUsed.rawValue)
                connection.bind(statement, 12, pass.radiusBand)
                connection.bind(statement, 13, pass.lookAheadMeters)
                if let braking = pass.brakingDistanceMeters {
                    connection.bind(statement, 14, braking)
                } else {
                    connection.bindNull(statement, 14)
                }
            }
            if !learn {
                try connection.execute("COMMIT")
                return
            }
            try connection.run(
                """
                INSERT INTO approach_memory (
                  context_key, late_passes, early_passes, onset_count, onset_sum_m
                ) VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(context_key) DO UPDATE SET
                  late_passes = late_passes + excluded.late_passes,
                  early_passes = early_passes + excluded.early_passes,
                  onset_count = onset_count + excluded.onset_count,
                  onset_sum_m = onset_sum_m + excluded.onset_sum_m
                """
            ) { statement in
                connection.bind(statement, 1, pass.contextKey)
                connection.bind(statement, 2, pass.late ? 1 : 0)
                connection.bind(statement, 3, pass.late ? 0 : 1)
                connection.bind(statement, 4, onsetCount)
                connection.bind(statement, 5, onsetSum)
            }
            try connection.run(
                """
                INSERT INTO curve_memory (
                  curve_id, late_passes, early_passes, onset_count, onset_sum_m
                ) VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(curve_id) DO UPDATE SET
                  late_passes = late_passes + excluded.late_passes,
                  early_passes = early_passes + excluded.early_passes,
                  onset_count = onset_count + excluded.onset_count,
                  onset_sum_m = onset_sum_m + excluded.onset_sum_m
                """
            ) { statement in
                connection.bind(statement, 1, pass.curveID)
                connection.bind(statement, 2, pass.late ? 1 : 0)
                connection.bind(statement, 3, pass.late ? 0 : 1)
                connection.bind(statement, 4, onsetCount)
                connection.bind(statement, 5, onsetSum)
            }
            try learnOnsetLocked(pass)
            if personalize {
                var profile = try profileLocked()
                profile.learn(from: pass)
                try saveProfileLocked(profile)
            }
            try connection.execute("COMMIT")
        } catch {
            try? connection.execute("ROLLBACK")
            throw error
        }
    }

    /// Re-keys everything learned per curve (trip_passes and curve_memory) after the road file got new curve ids.
    /// Several old ids may map to one new id: their counts add. approach_memory is keyed by driving context, not by curve, so it needs
    /// no change. A version applies once: running the same version again returns 0 and changes nothing. Entries whose new id is itself
    /// a key of the map are skipped, so a map never chains. Returns the number of old ids that had history and moved.
    @discardableResult
    func applyCurveIDRemap(_ remap: [String: String], version: String) throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        var applied = false
        try connection.query("SELECT 1 FROM curve_id_remaps WHERE version = ?", { _ in applied = true }, bind: { self.connection.bind($0, 1, version) })
        if applied { return 0 }
        try connection.execute("BEGIN IMMEDIATE")
        do {
            var moved = 0
            for (old, new) in remap where old != new && remap[new] == nil {
                var changes = 0
                try connection.run("UPDATE trip_passes SET curve_id = ? WHERE curve_id = ?") { statement in
                    connection.bind(statement, 1, new)
                    connection.bind(statement, 2, old)
                }
                changes += Int(connection.changes)
                try connection.run(
                    """
                    INSERT INTO curve_memory (curve_id, late_passes, early_passes, onset_count, onset_sum_m)
                    SELECT ?, late_passes, early_passes, onset_count, onset_sum_m FROM curve_memory WHERE curve_id = ?
                    ON CONFLICT(curve_id) DO UPDATE SET
                      late_passes = late_passes + excluded.late_passes,
                      early_passes = early_passes + excluded.early_passes,
                      onset_count = onset_count + excluded.onset_count,
                      onset_sum_m = onset_sum_m + excluded.onset_sum_m
                    """
                ) { statement in
                    connection.bind(statement, 1, new)
                    connection.bind(statement, 2, old)
                }
                changes += Int(connection.changes)
                try connection.run("DELETE FROM curve_memory WHERE curve_id = ?") { statement in connection.bind(statement, 1, old) }
                if changes > 0 { moved += 1 }
            }
            try connection.run("INSERT INTO curve_id_remaps (version, applied_at, curves_moved) VALUES (?, ?, ?)") { statement in
                connection.bind(statement, 1, version)
                connection.bind(statement, 2, dates.string(from: Date()))
                connection.bind(statement, 3, moved)
            }
            try connection.execute("COMMIT")
            return moved
        } catch {
            try? connection.execute("ROLLBACK")
            throw error
        }
    }

    /// Parses the remap file shipped with the road data: a header line, then "old id TAB new id" per line.
    static func parseCurveIDRemap(_ text: String) -> [String: String] {
        var map: [String: String] = [:]
        for line in text.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            if fields.count >= 2, !fields[0].isEmpty, !fields[1].isEmpty { map[String(fields[0])] = String(fields[1]) }
        }
        return map
    }

    func memory(for contextKey: String) throws -> ApproachMemory {
        lock.lock()
        defer { lock.unlock() }
        return try memoryLocked(contextKey)
    }

    func curveMemory(for curveID: String) throws -> ApproachMemory {
        lock.lock()
        defer { lock.unlock() }
        return try curveMemoryLocked(curveID)
    }

    func onset(forContext contextKey: String) throws -> OnsetMemory {
        lock.lock()
        defer { lock.unlock() }
        return try onsetLocked(table: "approach_memory", column: "context_key", key: contextKey)
    }

    func onset(forCurve curveID: String) throws -> OnsetMemory {
        lock.lock()
        defer { lock.unlock() }
        return try onsetLocked(table: "curve_memory", column: "curve_id", key: curveID)
    }

    func curvesWithEarlierPrompt() throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        let reference = baseLookAheadMeters(speedMps: 20)
        var count = 0
        try connection.query(
            "SELECT late_passes, early_passes, onset_count, onset_sum_m FROM curve_memory"
        ) { statement in
            let counts = ApproachMemory(
                latePasses: self.connection.int(statement, 0),
                earlyPasses: self.connection.int(statement, 1)
            )
            let onset = OnsetMemory(
                count: self.connection.int(statement, 2),
                sumMeters: self.connection.double(statement, 3)
            )
            let placed = placedLookAheadMeters(
                baseMeters: reference, context: ApproachMemory(latePasses: 0, earlyPasses: 0),
                curve: counts, curveOnset: onset
            )
            if placed > reference + 0.5 { count += 1 }
        }
        return count
    }

    private func memoryLocked(_ contextKey: String) throws -> ApproachMemory {
        var memory = ApproachMemory(latePasses: 0, earlyPasses: 0)
        try connection.query(
            "SELECT late_passes, early_passes FROM approach_memory WHERE context_key = ?",
            { statement in
                memory = ApproachMemory(
                    latePasses: self.connection.int(statement, 0),
                    earlyPasses: self.connection.int(statement, 1)
                )
            },
            bind: { statement in
                self.connection.bind(statement, 1, contextKey)
            }
        )
        return memory
    }

    private func curveMemoryLocked(_ curveID: String) throws -> ApproachMemory {
        var memory = ApproachMemory(latePasses: 0, earlyPasses: 0)
        try connection.query(
            "SELECT late_passes, early_passes FROM curve_memory WHERE curve_id = ?",
            { statement in
                memory = ApproachMemory(
                    latePasses: self.connection.int(statement, 0),
                    earlyPasses: self.connection.int(statement, 1)
                )
            },
            bind: { statement in
                self.connection.bind(statement, 1, curveID)
            }
        )
        return memory
    }

    private func onsetLocked(table: String, column: String, key: String) throws -> OnsetMemory {
        var onset = OnsetMemory.empty
        try connection.query(
            "SELECT onset_count, onset_sum_m FROM \(table) WHERE \(column) = ?",
            { statement in
                onset = OnsetMemory(
                    count: self.connection.int(statement, 0),
                    sumMeters: self.connection.double(statement, 1)
                )
            },
            bind: { statement in
                self.connection.bind(statement, 1, key)
            }
        )
        return onset
    }

    func passes(forTrip tripID: String) throws -> [StoredPass] {
        lock.lock()
        defer { lock.unlock() }
        var rows: [StoredPass] = []
        try connection.query(
            """
            SELECT id, trip_id, curve_id, direction, v_eff_mph, v_lo_mph, v_hi_mph,
                   spoke, hour_bucket, late, surface_used, radius_band, look_ahead_m, braking_m
            FROM trip_passes WHERE trip_id = ? ORDER BY rowid
            """,
            { statement in
                rows.append(self.storedPass(from: statement))
            },
            bind: { statement in
                self.connection.bind(statement, 1, tripID)
            }
        )
        return rows
    }

    /// Counts for teen-mode trips started in the seven days before `now`. Reads no place or time.
    func teenWeek(now: Date = Date()) throws -> TeenWeekSummary {
        let from = now.addingTimeInterval(-7 * 24 * 3600)
        let since = dates.string(from: from)
        var trips = 0
        var passes = 0
        var over = 0
        lock.lock()
        defer { lock.unlock() }
        try connection.query(
            "SELECT COUNT(DISTINCT t.id), COUNT(p.id), COALESCE(SUM(CASE WHEN p.v_eff_mph > p.v_lo_mph THEN 1 ELSE 0 END), 0) FROM trips t LEFT JOIN trip_passes p ON p.trip_id = t.id WHERE t.driver_mode = 'under18' AND t.started_at >= ?",
            { statement in
                trips = self.connection.int(statement, 0)
                passes = self.connection.int(statement, 1)
                over = self.connection.int(statement, 2)
            },
            bind: { statement in
                self.connection.bind(statement, 1, since)
            }
        )
        return TeenWeekSummary(from: from, to: now, trips: trips, curvesPassed: passes, overSuggestedSpeed: over)
    }

    func overRangePasses(forTrip tripID: String) throws -> [StoredPass] {
        try passes(forTrip: tripID)
            .filter { $0.pass.effectiveSpeedMPH > $0.pass.vLoMPH }
            .sorted { lhs, rhs in
                let leftGap = lhs.pass.effectiveSpeedMPH - lhs.pass.vLoMPH
                let rightGap = rhs.pass.effectiveSpeedMPH - rhs.pass.vLoMPH
                if leftGap == rightGap { return lhs.pass.curveID < rhs.pass.curveID }
                return leftGap > rightGap
            }
    }

    func contexts() throws -> [ContextCount] {
        lock.lock()
        defer { lock.unlock() }
        var rows: [ContextCount] = []
        try connection.query(
            "SELECT context_key, late_passes, early_passes FROM approach_memory ORDER BY context_key",
            { statement in
                rows.append(
                    ContextCount(
                        key: self.connection.text(statement, 0),
                        latePasses: self.connection.int(statement, 1),
                        earlyPasses: self.connection.int(statement, 2)
                    )
                )
            }
        )
        return rows
    }

    func lateContexts() throws -> [ContextCount] {
        try contexts()
            .filter {
                contextSaysLate(ApproachMemory(latePasses: $0.latePasses, earlyPasses: $0.earlyPasses))
            }
            .sorted { $0.latePasses > $1.latePasses }
    }

    func onsetNet() throws -> OnsetNet {
        lock.lock()
        defer { lock.unlock() }
        return try onsetNetLocked()
    }

    func profile() throws -> DriverProfile {
        lock.lock()
        defer { lock.unlock() }
        return try profileLocked()
    }

    /// Forgets what personalization learned. Trips and the timing memory stay.
    func resetProfile() throws {
        lock.lock()
        defer { lock.unlock() }
        try connection.execute("DELETE FROM driver_profile;")
    }

    /// Clears trips, timing memory, and onset weights. The curve table stays.
    func deleteAll() throws {
        lock.lock()
        defer { lock.unlock() }
        try connection.execute("BEGIN IMMEDIATE")
        do {
            try connection.execute("DELETE FROM trip_passes;")
            try connection.execute("DELETE FROM approach_memory;")
            try connection.execute("DELETE FROM curve_memory;")
            try connection.execute("DELETE FROM trips;")
            try connection.execute("DELETE FROM onset_net;")
            try connection.execute("DELETE FROM driver_profile;")
            try connection.execute("COMMIT")
        } catch {
            try? connection.execute("ROLLBACK")
            throw error
        }
    }

    /// Caller holds the lock, inside record()'s transaction. Do not lock again.
    private func learnOnsetLocked(_ pass: CompletedPass) throws {
        guard let measured = pass.brakingDistanceMeters, measured.isFinite else { return }
        let speed: Double
        if let onset = pass.onsetSpeedMps, onset.isFinite {
            speed = max(0, onset)
        } else {
            speed = max(0, pass.effectiveSpeedMPH / 2.23694)
        }
        let radius: Double
        if let feet = pass.onsetRadiusFeet, feet.isFinite, feet > 0 {
            radius = feet
        } else {
            radius = radiusBandCenterFeet(pass.radiusBand)
        }
        var net = try onsetNetLocked()
        net.learn(
            speedMps: speed,
            radiusFeet: radius,
            paved: pass.surfaceUsed == .paved,
            night: isNightHour(pass.hourBucket),
            measuredMeters: measured
        )
        try saveOnsetNetLocked(net)
    }

    private func profileLocked() throws -> DriverProfile {
        var profile = DriverProfile.empty
        try connection.query("SELECT profile FROM driver_profile WHERE id = 1") { statement in
            if let decoded = try? JSONDecoder().decode(DriverProfile.self, from: Data(self.connection.text(statement, 0).utf8)) {
                profile = decoded
            }
        }
        return profile
    }

    private func saveProfileLocked(_ profile: DriverProfile) throws {
        let encoded = try JSONEncoder().encode(profile)
        try connection.run(
            """
            INSERT INTO driver_profile (id, profile) VALUES (1, ?)
            ON CONFLICT(id) DO UPDATE SET profile = excluded.profile
            """
        ) { statement in
            connection.bind(statement, 1, String(decoding: encoded, as: UTF8.self))
        }
    }

    private func onsetNetLocked() throws -> OnsetNet {
        var net = OnsetNet.initial
        try connection.query(
            "SELECT sample_count, weights, bias FROM onset_net WHERE id = 1"
        ) { statement in
            let count = self.connection.int(statement, 0)
            let weights = self.connection.text(statement, 1)
            let bias = self.connection.text(statement, 2)
            if let restored = OnsetNet.restored(sampleCount: count, weights: weights, bias: bias) {
                net = restored
            }
        }
        return net
    }

    private func saveOnsetNetLocked(_ net: OnsetNet) throws {
        let record = net.weightRecord()
        try connection.run(
            """
            INSERT INTO onset_net (id, sample_count, weights, bias)
            VALUES (1, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              sample_count = excluded.sample_count,
              weights = excluded.weights,
              bias = excluded.bias
            """
        ) { statement in
            connection.bind(statement, 1, net.sampleCount)
            connection.bind(statement, 2, record.weights)
            connection.bind(statement, 3, record.bias)
        }
    }

    private func storedPass(from statement: OpaquePointer) -> StoredPass {
        let surface = RoadSurface(rawValue: connection.text(statement, 10)) ?? .unpaved
        let band = connection.text(statement, 11)
        let hour = connection.int(statement, 8)
        let key = approachContextKey(surface: surface, radiusFeet: feet(forBand: band), hour: hour)
        let pass = CompletedPass(
            curveID: connection.text(statement, 2),
            direction: connection.text(statement, 3),
            effectiveSpeedMPH: connection.double(statement, 4),
            vLoMPH: connection.double(statement, 5),
            vHiMPH: connection.double(statement, 6),
            spoke: connection.int(statement, 7) != 0,
            hourBucket: hour,
            late: connection.int(statement, 9) != 0,
            surfaceUsed: surface,
            radiusBand: band,
            lookAheadMeters: connection.double(statement, 12),
            contextKey: key,
            brakingDistanceMeters: connection.isNull(statement, 13) ? nil : connection.double(statement, 13)
        )
        return StoredPass(id: connection.text(statement, 0), tripID: connection.text(statement, 1), pass: pass)
    }

    private func feet(forBand band: String) -> Double {
        switch band {
        case "under-150":
            return 100
        case "300-600":
            return 400
        default:
            return 200
        }
    }
}
