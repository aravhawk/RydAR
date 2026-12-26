import Foundation

/// Pilot study mode: a with/without-warnings comparison that stays on the phone.
///
/// Everything here is pure logic. Nothing in this file touches the network, and nothing
/// reads or changes how a curve is matched or when a warning is due.
enum StudyRules {
    /// Bump when the consent text or what is logged changes. A rider who agreed to an
    /// earlier version is asked again.
    static let consentVersion = 1
    /// A curve counts as entered when the car first comes this close to its line while
    /// heading toward it. This is the engine's own on-curve distance.
    static let entryMeters = DriveRules.onCurveMeters
    /// An entry speed is only interpolated between fixes this close in time.
    static let interpolationSeconds: TimeInterval = 5
    /// An approach that no fix has mentioned for this long is dropped.
    static let staleApproachSeconds: TimeInterval = 60
    /// Study mode only covers adult driver mode. Teen trips always keep their warnings and are
    /// never logged. Muting a safety prompt for a minor needs a parental-consent path this pilot does not have.
    static func covers(_ mode: DriverMode) -> Bool { mode == .adult }
}

enum StudyCondition: String, CaseIterable, Equatable {
    case warningsOn = "on"
    case warningsMuted = "muted"

    var opposite: StudyCondition { self == .warningsOn ? .warningsMuted : .warningsOn }

    /// Muted trips do not speak, vibrate, or show the curve notice. Matching, the countdown,
    /// the pass log, and the engine's own bookkeeping run exactly as they do with warnings on.
    func applying(to update: TripUpdate) -> TripUpdate {
        guard self == .warningsMuted else { return update }
        var quiet = update
        quiet.prompt = nil
        quiet.spokenLine = nil
        quiet.advisoryNotice = nil
        quiet.advisoryWarning = nil
        quiet.completed = update.completed.map {
            var pass = $0
            pass.spoke = false
            return pass
        }
        return quiet
    }
}

enum StudyAssignmentMethod: String, Equatable {
    case randomized
    case manual
}

/// The rider's choice in Settings. Randomized is the default for a study trip.
enum StudyAssignmentMode: String, CaseIterable, Identifiable {
    case randomized
    case alwaysOn
    case alwaysMuted

    var id: String { rawValue }

    var label: String {
        switch self {
        case .randomized: return "Random for each trip"
        case .alwaysOn: return "Warnings on (manual)"
        case .alwaysMuted: return "Warnings muted (manual)"
        }
    }
}

struct StudyTripAssignment: Equatable {
    var condition: StudyCondition
    var method: StudyAssignmentMethod
    /// Present for a randomized trip, so the coin can be replayed from the export.
    var seed: UInt64?
}

enum StudyAssignment {
    /// SplitMix64. Small, public, and identical in tools/study/analyze_study.py, which checks it
    /// against the same test vectors.
    static func splitMix64(_ seed: UInt64) -> UInt64 {
        var z = seed &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    static func coin(seed: UInt64) -> StudyCondition {
        splitMix64(seed) & 1 == 0 ? .warningsOn : .warningsMuted
    }

    /// Randomized trips come in blocks of two. The first trip of a block is a seeded coin flip and
    /// the second is its opposite, so every rider ends up near 50/50 even with few trips.
    static func assign(
        mode: StudyAssignmentMode,
        priorRandomized: [StudyCondition],
        seed: UInt64
    ) -> StudyTripAssignment {
        switch mode {
        case .alwaysOn:
            return StudyTripAssignment(condition: .warningsOn, method: .manual, seed: nil)
        case .alwaysMuted:
            return StudyTripAssignment(condition: .warningsMuted, method: .manual, seed: nil)
        case .randomized:
            if priorRandomized.count % 2 == 1, let last = priorRandomized.last {
                return StudyTripAssignment(condition: last.opposite, method: .randomized, seed: seed)
            }
            return StudyTripAssignment(condition: coin(seed: seed), method: .randomized, seed: seed)
        }
    }
}

/// Study switches live in UserDefaults, so the Settings screen and the engine share them.
/// Study mode is off until the rider both turns it on and has agreed to the current consent text.
struct StudySettings {
    static let enabledKey = "rydar.study.enabled"
    static let consentKey = "rydar.study.consentVersion"
    static let modeKey = "rydar.study.assignmentMode"

    var defaults: UserDefaults = .standard
    /// False in every build that is not a study build. Nothing below can be active without it.
    var available: Bool = StudyBuild.isAvailable

    var enabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    var hasConsented: Bool { defaults.integer(forKey: Self.consentKey) == StudyRules.consentVersion }

    var isActive: Bool { available && enabled && hasConsented }

    var assignmentMode: StudyAssignmentMode {
        get { defaults.string(forKey: Self.modeKey).flatMap(StudyAssignmentMode.init(rawValue:)) ?? .randomized }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.modeKey) }
    }

    func agree() {
        defaults.set(StudyRules.consentVersion, forKey: Self.consentKey)
        enabled = true
    }

    func withdraw() {
        defaults.removeObject(forKey: Self.consentKey)
        defaults.removeObject(forKey: Self.modeKey)
        enabled = false
    }
}

struct StudyCurveSample: Equatable {
    var curveID: String
    var distanceMeters: Double
    /// False once the car is past the curve and moving away from it.
    var ahead: Bool
}

struct StudyWarnedCurve: Equatable {
    var curveID: String
    var distanceMeters: Double
}

/// One row per curve pass.
///
/// Speeds are raw GPS speed in mph, not the engine's effective speed.
/// - entrySpeedMPH: speed where the car first comes within StudyRules.entryMeters of the curve's
///   line while heading toward it, linearly interpolated in distance between the last fix beyond
///   that line and the first fix inside it.
/// - minSpeedMPH: slowest speed from that entry until the car leaves the curve's 25 m zone.
/// - warningSpeedMPH, warningDistanceM: speed and distance to the curve at the fix where the
///   warning was triggered. A muted trip logs the same point: the engine still decides the warning,
///   it just is not played.
struct StudyPassRecord: Equatable {
    var id: String
    var tripID: String
    var curveID: String
    var condition: StudyCondition
    var method: StudyAssignmentMethod
    var seed: UInt64?
    var driverMode: String
    /// Start of the UTC hour of the pass.
    var hour: Date
    var warningTriggered: Bool
    var entrySpeedMPH: Double?
    var minSpeedMPH: Double?
    var warningSpeedMPH: Double?
    var warningDistanceM: Double?
    var warningGPSAccuracyM: Double?
    var entryGPSAccuracyM: Double?
    var advisoryMPH: Int
    var radiusFeet: Double
    var surface: String
}

struct StudyApproachResult: Equatable {
    var curveID: String
    var entrySpeedMPH: Double?
    var entryGPSAccuracyM: Double?
    var minSpeedMPH: Double?
    var warningSpeedMPH: Double?
    var warningDistanceM: Double?
    var warningGPSAccuracyM: Double?
    var warningTriggered: Bool
}

/// Watches one trip's fixes and turns each completed pass into entry, minimum, and warning
/// measurements. It reads the engine's output and never feeds anything back.
struct StudyRecorder {
    private struct Approach {
        var lastDistance: Double?
        var lastSpeed: Double?
        var lastTime: Date?
        var entrySpeed: Double?
        var entryAccuracy: Double?
        var minSpeed: Double?
        var warning: (speed: Double?, distance: Double, accuracy: Double)?
        var lastSeen: Date
    }

    private var approaches: [String: Approach] = [:]

    mutating func reset() { approaches = [:] }

    mutating func observe(fix: LocationFix, update: TripUpdate) -> [StudyApproachResult] {
        // The first fix after a gap can mention the same curve and refresh lastSeen.
        approaches = approaches.filter { fix.timestamp.timeIntervalSince($0.value.lastSeen) <= StudyRules.staleApproachSeconds }
        let speed = measuredSpeedMPH(speedMps: fix.speedMps)
        for sample in update.studySamples {
            var approach = approaches[sample.curveID] ?? Approach(lastSeen: fix.timestamp)
            approach.lastSeen = fix.timestamp
            if let speed, sample.distanceMeters <= StudyRules.entryMeters {
                if approach.entrySpeed == nil, sample.ahead {
                    let entry = Self.entrySpeed(approach, fixSpeed: speed, distance: sample.distanceMeters, at: fix.timestamp)
                    approach.entrySpeed = entry
                    approach.entryAccuracy = fix.horizontalAccuracyMeters
                    approach.minSpeed = min(entry, speed)
                } else if let current = approach.minSpeed {
                    approach.minSpeed = min(current, speed)
                }
            }
            approach.lastDistance = sample.distanceMeters
            approach.lastSpeed = speed
            approach.lastTime = fix.timestamp
            approaches[sample.curveID] = approach
        }
        for warned in update.warnedCurves {
            var approach = approaches[warned.curveID] ?? Approach(lastSeen: fix.timestamp)
            if approach.warning == nil {
                approach.warning = (speed, warned.distanceMeters, fix.horizontalAccuracyMeters)
            }
            approaches[warned.curveID] = approach
        }
        let results = update.completed.map { pass -> StudyApproachResult in
            let approach = approaches.removeValue(forKey: pass.curveID)
            return StudyApproachResult(
                curveID: pass.curveID,
                entrySpeedMPH: approach?.entrySpeed,
                entryGPSAccuracyM: approach?.entryAccuracy,
                minSpeedMPH: approach?.minSpeed,
                warningSpeedMPH: approach?.warning?.speed,
                warningDistanceM: approach?.warning?.distance,
                warningGPSAccuracyM: approach?.warning?.accuracy,
                warningTriggered: approach?.warning != nil
            )
        }
        return results
    }

    private static func entrySpeed(_ approach: Approach, fixSpeed: Double, distance: Double, at time: Date) -> Double {
        guard let previousDistance = approach.lastDistance,
              let previousSpeed = approach.lastSpeed,
              let previousTime = approach.lastTime,
              previousDistance > StudyRules.entryMeters,
              previousDistance > distance else { return fixSpeed }
        let elapsed = time.timeIntervalSince(previousTime)
        guard elapsed > 0, elapsed <= StudyRules.interpolationSeconds else { return fixSpeed }
        let fraction = (previousDistance - StudyRules.entryMeters) / (previousDistance - distance)
        return previousSpeed + fraction * (fixSpeed - previousSpeed)
    }
}

/// What the engine holds for one study trip: the condition, the recorder, and the store.
final class StudyTripSession {
    let tripID: String
    let assignment: StudyTripAssignment
    let driverMode: DriverMode
    private var recorder = StudyRecorder()
    private let store: StudyStore

    init(store: StudyStore, assignment: StudyTripAssignment, driverMode: DriverMode) throws {
        self.store = store
        self.assignment = assignment
        self.driverMode = driverMode
        tripID = UUID().uuidString
        try store.startTrip(id: tripID, assignment: assignment, driverMode: driverMode)
    }

    func resetApproach() { recorder.reset() }

    /// Logs this fix's completed passes, then returns the update the rest of the app should see.
    func process(_ update: TripUpdate, fix: LocationFix, at moment: Date) -> TripUpdate {
        for result in recorder.observe(fix: fix, update: update) {
            guard let pass = update.completed.first(where: { $0.curveID == result.curveID }) else { continue }
            let record = StudyPassRecord(
                id: UUID().uuidString,
                tripID: tripID,
                curveID: result.curveID,
                condition: assignment.condition,
                method: assignment.method,
                seed: assignment.seed,
                driverMode: driverMode.rawValue,
                hour: Date(timeIntervalSince1970: (moment.timeIntervalSince1970 / 3600).rounded(.down) * 3600),
                warningTriggered: result.warningTriggered,
                entrySpeedMPH: result.entrySpeedMPH,
                minSpeedMPH: result.minSpeedMPH,
                warningSpeedMPH: result.warningSpeedMPH,
                warningDistanceM: result.warningDistanceM,
                warningGPSAccuracyM: result.warningGPSAccuracyM,
                entryGPSAccuracyM: result.entryGPSAccuracyM,
                advisoryMPH: advisorySpeedMPH(ScreeningRange(low: pass.vLoMPH, high: pass.vHiMPH)),
                radiusFeet: pass.onsetRadiusFeet ?? 0,
                surface: pass.surfaceUsed.rawValue
            )
            do {
                try store.record(record)
            } catch {
                debugLog("Study log failed: \(error)")
            }
        }
        return assignment.condition.applying(to: update)
    }
}

enum StudyCSV {
    static let columns = [
        "pass_id", "trip_id", "curve_id", "condition", "assignment_method", "assignment_seed",
        "driver_mode", "hour_utc", "warning_triggered", "entry_speed_mph", "min_speed_mph",
        "warning_speed_mph", "warning_distance_m", "warning_gps_accuracy_m", "entry_gps_accuracy_m",
        "advisory_mph", "radius_ft", "surface",
    ]

    static func field(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func number(_ value: Double?, places: Int) -> String {
        guard let value, value.isFinite else { return "" }
        return String(format: "%.\(places)f", value)
    }

    static func make(_ records: [StudyPassRecord]) -> String {
        let hours = ISO8601DateFormatter()
        hours.formatOptions = [.withInternetDateTime]
        var lines = [columns.joined(separator: ",")]
        for record in records {
            let cells = [
                record.id, record.tripID, record.curveID, record.condition.rawValue, record.method.rawValue,
                record.seed.map { String($0) } ?? "", record.driverMode, hours.string(from: record.hour),
                record.warningTriggered ? "1" : "0",
                number(record.entrySpeedMPH, places: 2), number(record.minSpeedMPH, places: 2),
                number(record.warningSpeedMPH, places: 2), number(record.warningDistanceM, places: 1),
                number(record.warningGPSAccuracyM, places: 1), number(record.entryGPSAccuracyM, places: 1),
                String(record.advisoryMPH), number(record.radiusFeet, places: 0), record.surface,
            ]
            lines.append(cells.map(field).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
