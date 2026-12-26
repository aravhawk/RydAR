import Foundation
import SQLite3

/// Study rows live in their own file, apart from passlog.sqlite.
///
/// Why a separate file: the study log is research data the rider can export or delete on its own,
/// and "Delete study data" must not touch the trip history that drives timing. The file is
/// excluded from iCloud and device backups. Curve ids plus hours name places and times someone
/// drove, so the only copy that leaves the phone is the CSV the rider chooses to share.
/// Nothing in this file opens a network connection.
final class StudyStore {
    static let schemaVersion = 1

    /// Opened once for the app. Nil when the file cannot be created, which turns study mode off for the run.
    static let shared: StudyStore? = {
        do {
            return try StudyStore(databaseURL: try defaultURL(), excludeFromBackup: true)
        } catch {
            debugLog("Study store unavailable: \(error)")
            return nil
        }
    }()

    static func defaultURL() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let directory = base.appendingPathComponent("RydAR", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("study.sqlite")
    }

    private let connection: SQLiteConnection
    private let lock = NSLock()
    private let exportDirectory: URL

    init(databaseURL: URL, excludeFromBackup: Bool = false,
         exportDirectory: URL = FileManager.default.temporaryDirectory) throws {
        self.exportDirectory = exportDirectory
        connection = try SQLiteConnection(url: databaseURL, readonly: false)
        // Reject late passes for a deleted trip. Otherwise they count but disappear from the export join.
        try connection.execute("PRAGMA foreign_keys = ON;")
        try connection.execute(
            """
            CREATE TABLE IF NOT EXISTS study_trips (
              id TEXT PRIMARY KEY,
              condition TEXT NOT NULL,
              method TEXT NOT NULL,
              seed TEXT,
              driver_mode TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS study_passes (
              id TEXT PRIMARY KEY,
              trip_id TEXT NOT NULL,
              curve_id TEXT NOT NULL,
              hour_utc REAL NOT NULL,
              warning_triggered INTEGER NOT NULL,
              entry_speed_mph REAL,
              min_speed_mph REAL,
              warning_speed_mph REAL,
              warning_distance_m REAL,
              warning_gps_accuracy_m REAL,
              entry_gps_accuracy_m REAL,
              advisory_mph INTEGER NOT NULL,
              radius_ft REAL NOT NULL,
              surface TEXT NOT NULL,
              FOREIGN KEY (trip_id) REFERENCES study_trips (id)
            );
            """
        )
        try connection.execute("PRAGMA user_version = \(Self.schemaVersion);")
        if excludeFromBackup {
            var url = databaseURL
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        }
    }

    func startTrip(id: String, assignment: StudyTripAssignment, driverMode: DriverMode) throws {
        lock.lock()
        defer { lock.unlock() }
        try connection.run(
            "INSERT INTO study_trips (id, condition, method, seed, driver_mode) VALUES (?, ?, ?, ?, ?)"
        ) { statement in
            connection.bind(statement, 1, id)
            connection.bind(statement, 2, assignment.condition.rawValue)
            connection.bind(statement, 3, assignment.method.rawValue)
            if let seed = assignment.seed {
                connection.bind(statement, 4, String(seed))
            } else {
                connection.bindNull(statement, 4)
            }
            connection.bind(statement, 5, driverMode.rawValue)
        }
    }

    /// Conditions of earlier randomized trips, oldest first. The next block position comes from this.
    func randomizedConditions() throws -> [StudyCondition] {
        lock.lock()
        defer { lock.unlock() }
        var conditions: [StudyCondition] = []
        try connection.query(
            "SELECT condition FROM study_trips WHERE method = 'randomized' ORDER BY rowid"
        ) { statement in
            if let condition = StudyCondition(rawValue: connection.text(statement, 0)) {
                conditions.append(condition)
            }
        }
        return conditions
    }

    func record(_ pass: StudyPassRecord) throws {
        lock.lock()
        defer { lock.unlock() }
        try connection.run(
            """
            INSERT INTO study_passes (
              id, trip_id, curve_id, hour_utc, warning_triggered, entry_speed_mph, min_speed_mph,
              warning_speed_mph, warning_distance_m, warning_gps_accuracy_m, entry_gps_accuracy_m,
              advisory_mph, radius_ft, surface
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
        ) { statement in
            connection.bind(statement, 1, pass.id)
            connection.bind(statement, 2, pass.tripID)
            connection.bind(statement, 3, pass.curveID)
            connection.bind(statement, 4, pass.hour.timeIntervalSince1970)
            connection.bind(statement, 5, pass.warningTriggered ? 1 : 0)
            bindOptional(statement, 6, pass.entrySpeedMPH)
            bindOptional(statement, 7, pass.minSpeedMPH)
            bindOptional(statement, 8, pass.warningSpeedMPH)
            bindOptional(statement, 9, pass.warningDistanceM)
            bindOptional(statement, 10, pass.warningGPSAccuracyM)
            bindOptional(statement, 11, pass.entryGPSAccuracyM)
            connection.bind(statement, 12, pass.advisoryMPH)
            connection.bind(statement, 13, pass.radiusFeet)
            connection.bind(statement, 14, pass.surface)
        }
    }

    private func bindOptional(_ statement: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value, value.isFinite {
            connection.bind(statement, index, value)
        } else {
            connection.bindNull(statement, index)
        }
    }

    func passCount() throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        var count = 0
        try connection.query("SELECT COUNT(*) FROM study_passes") { statement in
            count = connection.int(statement, 0)
        }
        return count
    }

    func passes() throws -> [StudyPassRecord] {
        lock.lock()
        defer { lock.unlock() }
        return try passesLocked()
    }

    private func passesLocked() throws -> [StudyPassRecord] {
        var rows: [StudyPassRecord] = []
        try connection.query(
            """
            SELECT p.id, p.trip_id, p.curve_id, t.condition, t.method, t.seed, t.driver_mode, p.hour_utc,
                   p.warning_triggered, p.entry_speed_mph, p.min_speed_mph, p.warning_speed_mph,
                   p.warning_distance_m, p.warning_gps_accuracy_m, p.entry_gps_accuracy_m,
                   p.advisory_mph, p.radius_ft, p.surface
            FROM study_passes p JOIN study_trips t ON t.id = p.trip_id
            ORDER BY p.rowid
            """
        ) { statement in
            func optional(_ index: Int32) -> Double? {
                connection.isNull(statement, index) ? nil : connection.double(statement, index)
            }
            guard let condition = StudyCondition(rawValue: connection.text(statement, 3)),
                  let method = StudyAssignmentMethod(rawValue: connection.text(statement, 4)) else { return }
            rows.append(StudyPassRecord(
                id: connection.text(statement, 0),
                tripID: connection.text(statement, 1),
                curveID: connection.text(statement, 2),
                condition: condition,
                method: method,
                seed: connection.isNull(statement, 5) ? nil : UInt64(connection.text(statement, 5)),
                driverMode: connection.text(statement, 6),
                hour: Date(timeIntervalSince1970: connection.double(statement, 7)),
                warningTriggered: connection.int(statement, 8) != 0,
                entrySpeedMPH: optional(9),
                minSpeedMPH: optional(10),
                warningSpeedMPH: optional(11),
                warningDistanceM: optional(12),
                warningGPSAccuracyM: optional(13),
                entryGPSAccuracyM: optional(14),
                advisoryMPH: connection.int(statement, 15),
                radiusFeet: connection.double(statement, 16),
                surface: connection.text(statement, 17)
            ))
        }
        return rows
    }

    /// Writes the CSV to a temporary file for the share sheet and returns where it is.
    func exportCSV() throws -> URL {
        // Keep the snapshot and write together so deletion cannot finish between them.
        lock.lock()
        defer { lock.unlock() }
        let text = StudyCSV.make(try passesLocked())
        let url = exportDirectory.appendingPathComponent("RydAR-study-\(UUID().uuidString).csv")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A terminated share sheet can leave a file behind. Older versions named it by Unix hour.
    private func removeExportsLocked() throws {
        let files = try FileManager.default.contentsOfDirectory(at: exportDirectory, includingPropertiesForKeys: [.isRegularFileKey])
        let prefix = "RydAR-study-"
        for file in files where file.pathExtension == "csv" && file.lastPathComponent.hasPrefix(prefix) {
            let suffix = String(file.deletingPathExtension().lastPathComponent.dropFirst(prefix.count))
            guard UUID(uuidString: suffix) != nil || Int(suffix).map(String.init) == suffix else { continue }
            do {
                if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                    try FileManager.default.removeItem(at: file)
                }
            } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
                // The share completion may already have removed this file.
            }
        }
    }

    func deleteAll() throws {
        lock.lock()
        defer { lock.unlock() }
        try removeExportsLocked()
        try connection.execute("BEGIN IMMEDIATE")
        do {
            try connection.execute("DELETE FROM study_passes;")
            try connection.execute("DELETE FROM study_trips;")
            try connection.execute("COMMIT")
        } catch {
            try? connection.execute("ROLLBACK")
            throw error
        }
    }
}
