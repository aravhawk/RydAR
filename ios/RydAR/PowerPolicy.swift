import Foundation

/// Battery and heat policy (gap E5).
///
/// Nothing here feeds the warning engine. TripMatcher never reads a PowerPlan, an IdleTripMonitor
/// state, or a motion rate. These types only decide what the rest of the app spends while a trip
/// runs: the camera, the screen, the motion sensor and how often the drive screen redraws.
/// A warning is never delayed, dropped or softened because the phone is hot, low on power or idle.

enum DeviceThermal: Int, Comparable, CaseIterable {
    case nominal
    case fair
    case serious
    case critical

    static func < (lhs: DeviceThermal, rhs: DeviceThermal) -> Bool { lhs.rawValue < rhs.rawValue }

#if !os(Linux)
    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .serious
        }
    }
#endif
}

struct PowerConditions: Equatable {
    var thermal: DeviceThermal = .nominal
    var lowPowerMode = false

#if !os(Linux)
    static func current(_ info: ProcessInfo = .processInfo) -> PowerConditions {
        PowerConditions(thermal: DeviceThermal(info.thermalState), lowPowerMode: info.isLowPowerModeEnabled)
    }
#endif
}

/// What a trip may spend under the current conditions. Warnings are always on.
struct PowerPlan: Equatable {
    /// The road-surface camera is the heaviest consumer. Without it the engine uses road records, as it does with the camera off.
    var cameraAllowed: Bool
    /// Smallest gap between two routine redraws of the drive screen and Live Activity.
    /// A warning, a new curve or a status change is never held back by it.
    var hudMinIntervalSeconds: TimeInterval
    /// One line for the drive screen, nil when nothing is degraded.
    var notice: String?

    static let full = PowerPlan(cameraAllowed: true, hudMinIntervalSeconds: 0, notice: nil)

    static func plan(for conditions: PowerConditions) -> PowerPlan {
        let hot = conditions.thermal >= .serious
        if hot || conditions.lowPowerMode {
            return PowerPlan(
                cameraAllowed: false,
                hudMinIntervalSeconds: 2,
                notice: hot
                    ? String(localized: "Camera check paused because the phone is hot. Curve warnings stay on.")
                    : String(localized: "Camera check paused because Low Power Mode is on. Curve warnings stay on.")
            )
        }
        if conditions.thermal == .fair {
            return PowerPlan(cameraAllowed: true, hudMinIntervalSeconds: 1, notice: nil)
        }
        return .full
    }
}

/// Redraw limiter for routine drive-screen updates while the phone is saving power.
/// `urgent` updates (a warning, a changed notice, a status change) always pass.
struct HUDThrottle {
    private var lastPublish: Date?
    private var lastKey: String?

    mutating func shouldPublish(now: Date, minInterval: TimeInterval, key: String, urgent: Bool) -> Bool {
        let due = lastPublish.map {
            let elapsed = now.timeIntervalSince($0)
            return elapsed < 0 || elapsed >= minInterval
        } ?? true
        guard urgent || due || key != lastKey || minInterval <= 0 else { return false }
        lastPublish = now
        lastKey = key
        return true
    }

    mutating func reset() {
        lastPublish = nil
        lastKey = nil
    }
}

/// Detects a trip that has been standing still for a long time, such as a trip left running in a parked car.
/// It only ever asks the app to spend less (screen may sleep, camera and motion sensor off) or to ask
/// the rider whether to end the trip. It never pauses the trip or stops location on its own: the first
/// fix that shows movement puts everything back, and warnings were on the whole time.
struct IdleTripMonitor {
    enum State: Equatable {
        case active
        /// Parked for `savingAfter`. Save power, keep warnings and location on.
        case saving
        /// Parked for `askEndAfter`. Same as saving, and the drive screen asks whether to end the trip.
        case askEnd
    }

    static let savingAfter: TimeInterval = 10 * 60
    static let askEndAfter: TimeInterval = 30 * 60
    /// Below this the phone counts as still. Creeping traffic is faster and resets the timer.
    static let stillSpeedMps = 0.5
    /// Drifting farther than this from where the stop began means the car moved, whatever speed the fix claims.
    static let driftMeters = 40.0

    private(set) var state = State.active
    private var stillSince: Date?
    private var anchor: (latitude: Double, longitude: Double)?

    /// `stationary` is true only for a fresh, precise fix that reports no motion.
    mutating func note(speedMps: Double, stationary: Bool, latitude: Double, longitude: Double, at moment: Date) -> State {
        var still = stationary && (speedMps < 0 || speedMps < Self.stillSpeedMps)
        if still, let anchor,
           Geo.distanceMeters(fromLat: anchor.latitude, fromLon: anchor.longitude, toLat: latitude, toLon: longitude) > Self.driftMeters {
            still = false
        }
        guard still else {
            stillSince = nil
            anchor = nil
            state = .active
            return state
        }
        let since = stillSince ?? moment
        stillSince = since
        if anchor == nil { anchor = (latitude, longitude) }
        let idle = moment.timeIntervalSince(since)
        if idle >= Self.askEndAfter {
            state = .askEnd
        } else if idle >= Self.savingAfter {
            state = .saving
        } else {
            state = .active
        }
        return state
    }

    mutating func reset() {
        stillSince = nil
        anchor = nil
        state = .active
    }
}

/// Device-motion sampling. Braking is detected from the mean horizontal acceleration over the last
/// `windowSeconds`. Halving the rate halves the sample count and keeps the window the same length.
enum MotionSampling {
    static let intervalSeconds = 0.02
    static let windowSeconds = 0.1
    static var windowCapacity: Int { max(1, Int((windowSeconds / intervalSeconds).rounded())) }
}
