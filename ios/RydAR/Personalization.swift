import Foundation

/// On-device adaptive warnings. Everything in this file is pure: no network, no clock, no storage.
/// PassLog keeps the profile, TripMatcher calls `personalize`, and the rules below are the whole proof
/// that a profile can only make a warning earlier, more frequent, or more conservative.
enum PersonalizationFlag {
    static let defaultsKey = "rydar.personalization"
    /// The one switch for the shipped default. A value stored under `defaultsKey` (the Settings
    /// toggle, a launch argument, a test) overrides it.
    static let defaultEnabled = false

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultEnabled
    }
}

enum PersonalizationPolicy {
    /// Most extra warning time personalization may add on top of `warningLeadSeconds`.
    static let maxExtraSeconds = 6.0
    /// Teen trips always warn this much earlier and slow the suggestion by this factor, learned or not.
    static let teenExtraSeconds = 2.0
    static let teenSpeedFactor = 0.95
    /// Standing water or snow seen by the camera. The camera is the only rain signal; nothing is fetched.
    static let wetSpeedFactor = 0.95
    /// A driver whose entry speed runs above the suggestion is warned a little below it, up to this share.
    static let maxHabitWarnCut = 0.10
    static let habitRatioFloor = 1.05
    static let habitLeadFloor = 1.10
    static let maxHabitLeadSeconds = 2.0
    static let harshDecelMps2 = 3.0
    static let maxHarshLeadSeconds = 1.5
    static let maxReactionExtraSeconds = 5.0
    /// Part of a driver's reaction time the 12 second base lead already covers.
    static let reactionGraceSeconds = 1.0
    static let maxReactionLagSeconds = 8.0
    static let darkSunElevationDegrees = -0.833
}

/// A running mean that turns into a slow exponential average once there are enough samples.
/// `confidence` stays small until the estimate has seen a few passes, so one odd pass moves nothing.
struct RunningEstimate: Codable, Equatable {
    static let alpha = 0.2
    static let confidencePrior = 3.0

    var count = 0
    var value = 0.0

    mutating func add(_ sample: Double) {
        guard sample.isFinite else { return }
        count += 1
        value += max(1 / Double(count), Self.alpha) * (sample - value)
    }

    var confidence: Double { Double(count) / (Double(count) + Self.confidencePrior) }
}

/// What the phone has learned about one driver. Aggregates only: no places, times, or routes.
struct DriverProfile: Codable, Equatable {
    static let empty = DriverProfile()

    var passes = 0
    /// Seconds between the warning window opening and the driver starting to brake, on warned passes.
    var reactionLagSeconds = RunningEstimate()
    var reactionLagDarkSeconds = RunningEstimate()
    var reactionLagWetSeconds = RunningEstimate()
    /// Entry speed over the unadjusted suggested speed.
    var entryRatio = RunningEstimate()
    /// Peak deceleration while braking for a curve, m/s². Harsh braking means the warning came late.
    var peakDecel = RunningEstimate()

    mutating func learn(from pass: CompletedPass) {
        passes += 1
        if pass.spoke, let onset = pass.brakingDistanceMeters, onset.isFinite,
           let window = pass.onsetWindowMeters, window.isFinite {
            let speed = max(3, pass.onsetSpeedMps ?? pass.effectiveSpeedMPH / 2.23694)
            let late = min(PersonalizationPolicy.maxReactionLagSeconds, max(0, (window - onset) / speed))
            reactionLagSeconds.add(late)
            if pass.wet {
                reactionLagWetSeconds.add(late)
            } else if pass.dark {
                reactionLagDarkSeconds.add(late)
            }
            if let decel = pass.peakDecelMps2, decel.isFinite {
                peakDecel.add(min(10, max(0, decel)))
            }
        }
        if pass.vLoMPH > 0, pass.effectiveSpeedMPH > 0 {
            entryRatio.add(min(3, pass.effectiveSpeedMPH / max(5, pass.vLoMPH)))
        }
    }
}

/// The parts of a warning decision personalization may touch. It is built from the engine's own
/// values and handed back to it.
struct WarningDecision: Equatable {
    var lookAheadMeters: Double
    var suggestedLowMPH: Double
    var suggestedHighMPH: Double
    /// Effective speed above this triggers the warning. The base engine uses `suggestedLowMPH`.
    var warnAboveMPH: Double
    var shouldWarn: Bool

    static func base(lookAheadMeters: Double, range: ScreeningRange, effectiveSpeedMPH: Double) -> WarningDecision {
        WarningDecision(
            lookAheadMeters: lookAheadMeters,
            suggestedLowMPH: range.low,
            suggestedHighMPH: range.high,
            warnAboveMPH: range.low,
            shouldWarn: shouldSpeak(effectiveSpeed: effectiveSpeedMPH, range: range)
        )
    }
}

struct PersonalizationContext: Equatable {
    var teen: Bool
    var dark: Bool
    var wet: Bool
    var speedMps: Double
    var effectiveSpeedMPH: Double
}

struct PersonalizationInput: Equatable {
    var profile: DriverProfile
}

/// Only ever makes the warning earlier, more frequent, or more conservative:
/// - lookAheadMeters never falls below the base value.
/// - suggested speeds never rise above the base values.
/// - warnAboveMPH never rises above the base value, so shouldWarn is true whenever the base was.
/// Teen mode adds to every term. Nothing here reads or changes surface, friction, tread, canWarn,
/// clamp, minimum-warning or silence rules; those stay in the engine and run on the result.
func personalize(
    base: WarningDecision,
    profile: DriverProfile,
    context: PersonalizationContext
) -> WarningDecision {
    let numbers = [base.lookAheadMeters, base.suggestedLowMPH, base.suggestedHighMPH, base.warnAboveMPH]
    guard numbers.allSatisfy(\.isFinite), context.speedMps.isFinite, context.effectiveSpeedMPH.isFinite else {
        return base
    }
    typealias Policy = PersonalizationPolicy

    var lag = profile.reactionLagSeconds.value
    let bucket = context.wet ? profile.reactionLagWetSeconds : (context.dark ? profile.reactionLagDarkSeconds : nil)
    if let bucket, bucket.count > 0 {
        lag = (1 - bucket.confidence) * lag + bucket.confidence * bucket.value
    }
    let late = profile.reactionLagSeconds.confidence
        * min(Policy.maxReactionExtraSeconds, max(0, lag - Policy.reactionGraceSeconds))

    let ratio = profile.entryRatio.value
    let habit = profile.entryRatio.confidence
    let habitLead = habit * min(Policy.maxHabitLeadSeconds, max(0, (ratio - Policy.habitLeadFloor) * 2))
    let harsh = profile.peakDecel.confidence
        * min(Policy.maxHarshLeadSeconds, max(0, (profile.peakDecel.value - Policy.harshDecelMps2) * 0.75))

    var extra = late + habitLead + harsh
    if context.teen { extra += Policy.teenExtraSeconds }
    extra = min(Policy.maxExtraSeconds, max(0, extra))

    let speed = max(0, context.speedMps)
    let target = min(450, max(100, speed * (warningLeadSeconds + extra)))
    var speedFactor = 1.0
    if context.teen { speedFactor *= Policy.teenSpeedFactor }
    if context.wet { speedFactor *= Policy.wetSpeedFactor }
    let warnCut = habit * min(Policy.maxHabitWarnCut, max(0, ratio - Policy.habitRatioFloor))

    var adjusted = base
    adjusted.lookAheadMeters = max(base.lookAheadMeters, target)
    adjusted.suggestedLowMPH = min(base.suggestedLowMPH, base.suggestedLowMPH * speedFactor)
    adjusted.suggestedHighMPH = min(base.suggestedHighMPH, base.suggestedHighMPH * speedFactor)
    adjusted.warnAboveMPH = min(
        base.warnAboveMPH,
        base.warnAboveMPH * speedFactor * (1 - warnCut),
        adjusted.suggestedLowMPH
    )
    adjusted.shouldWarn = base.shouldWarn || context.effectiveSpeedMPH > adjusted.warnAboveMPH
    return adjusted
}

/// Sun height above the horizon in degrees, from the low-precision Astronomical Almanac formulas
/// (about 0.01 degrees). Used only to tell dark from light; it needs no network and no permission.
func solarElevationDegrees(date: Date, latitude: Double, longitude: Double) -> Double {
    let days = date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545.0
    func wrap(_ value: Double, _ period: Double) -> Double {
        let rest = value.truncatingRemainder(dividingBy: period)
        return rest < 0 ? rest + period : rest
    }
    let radians = Double.pi / 180
    let meanLongitude = wrap(280.460 + 0.9856474 * days, 360)
    let anomaly = wrap(357.528 + 0.9856003 * days, 360) * radians
    let eclipticLongitude = (meanLongitude + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * radians
    let obliquity = (23.439 - 0.0000004 * days) * radians
    let declination = asin(sin(obliquity) * sin(eclipticLongitude))
    let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude), cos(eclipticLongitude))
    let siderealDegrees = wrap(18.697374558 + 24.06570982441908 * days, 24) * 15
    let hourAngle = (siderealDegrees + longitude) * radians - rightAscension
    let latitudeRadians = latitude * radians
    let sine = sin(latitudeRadians) * sin(declination)
        + cos(latitudeRadians) * cos(declination) * cos(hourAngle)
    return asin(min(1, max(-1, sine))) / radians
}

/// True when the sun is down, or the clock says night. The union can only call more trips dark.
func isDarkNow(date: Date, hour: Int, latitude: Double, longitude: Double) -> Bool {
    if isNightHour(hour) { return true }
    guard latitude.isFinite, longitude.isFinite else { return false }
    return solarElevationDegrees(date: date, latitude: latitude, longitude: longitude)
        < PersonalizationPolicy.darkSunElevationDegrees
}
