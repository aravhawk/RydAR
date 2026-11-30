import Foundation

/// What kind of vehicle the phone is in. Every profile is at least as conservative as a car:
/// a profile may only lower the suggested speed and lengthen the lead. See docs/maintainers/issue-17/engine-driving-context.md for
/// the sources and for what is not validated.
enum VehicleProfile: String, CaseIterable, Identifiable {
    case car
    case truckRV
    case motorcycle

    static let key = "rydar.vehicleProfile"

    var id: String { rawValue }

    static func stored(_ defaults: UserDefaults = .standard) -> VehicleProfile {
        defaults.string(forKey: key).flatMap(VehicleProfile.init(rawValue:)) ?? .car
    }

    var title: String {
        switch self {
        case .car: return "Car"
        case .truckRV: return "Truck, RV, or towing"
        case .motorcycle: return "Motorcycle"
        }
    }

    var detail: String {
        switch self {
        case .car: return "Standard advice"
        case .truckRV, .motorcycle: return "Lower speeds, earlier warnings"
        }
    }

    var footer: String {
        switch self {
        case .car: return "Standard advice."
        case .truckRV: return "Speeds are about 16% lower and warnings come about 30% sooner. These are cautious estimates, not tested on your vehicle."
        case .motorcycle: return "Speeds are about 10% lower and warnings come about 25% sooner. Use Bluetooth audio in a helmet. These are cautious estimates, not tested on your bike."
        }
    }

    /// Multiplier on every suggested speed. Never above 1.
    ///
    /// Truck, RV, towing: 0.84. Speed scales with the square root of the lateral acceleration the
    /// advice allows, so 0.84 allows 0.84^2 = 71% of the car's demand (e + f up to 0.17 g becomes
    /// 0.12 g). FHWA (Harwood et al., 1990, "Truck Characteristics for Use in Highway Design and
    /// Operation") puts the design rollover threshold of a loaded truck at 0.30 g and keeps a
    /// 0.13 g margin below it. A tall, loaded RV or a towed trailer can sit nearer 0.25 g, and
    /// 0.25 - 0.12 = 0.13 g keeps that same margin.
    ///
    /// Motorcycle: 0.90. The car model's 0.13 to 0.17 g is a small lean for a bike, so this is not a
    /// lean limit. FHWA-SA-16-026 notes the ball-bank method was built for four-wheel vehicles.
    /// A rider cannot brake hard while leaning and has little margin on gravel, paint, or a wet
    /// patch, so the advice gives up one tenth of the speed.
    var speedFactor: Double {
        switch self {
        case .car: return 1
        case .truckRV: return 0.84
        case .motorcycle: return 0.90
        }
    }

    /// Multiplier on the warning lead. Never below 1.
    ///
    /// Truck, RV, towing: 1.3. FHWA ("Trucking Safely Through Work Zones") says a loaded 80,000 lb
    /// truck at 55 mph needs almost 50% more stopping distance than a car. The 12 second base lead
    /// already has slack over braking time, so 30% more is the added lead.
    /// Motorcycle: 1.25, so a rider has time to roll off the throttle and brake upright.
    var leadFactor: Double {
        switch self {
        case .car: return 1
        case .truckRV: return 1.3
        case .motorcycle: return 1.25
        }
    }
}

/// How early and how cautious the warnings are. Nothing here can make a warning later or quieter.
/// Standard is today's behavior. Early and Extra warn sooner, and Extra a little below the advice.
/// Grouped keeps standard timing and merges back-to-back bends into one spoken cue that still names
/// the sharpest advice and counts every bend.
enum AlertLevel: String, CaseIterable, Identifiable {
    case standard
    case early
    case extra
    case grouped

    static let key = "rydar.alertLevel"

    var id: String { rawValue }

    static func stored(_ defaults: UserDefaults = .standard) -> AlertLevel {
        defaults.string(forKey: key).flatMap(AlertLevel.init(rawValue:)) ?? .standard
    }

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .early: return "Early"
        case .extra: return "Extra"
        case .grouped: return "Grouped"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "Warns when you are over the suggested speed."
        case .early: return "Warns about 3 seconds sooner."
        case .extra: return "Warns about 6 seconds sooner, a little below the suggested speed."
        case .grouped: return "One cue for back-to-back curves. Every curve is still covered."
        }
    }

    /// Extra seconds of lead on top of the 12 second base. Never negative.
    var extraLeadSeconds: Double {
        switch self {
        case .standard, .grouped: return 0
        case .early: return 3
        case .extra: return 6
        }
    }

    /// Multiplier on the speed that triggers a warning. Never above 1.
    var warnThresholdFactor: Double {
        self == .extra ? 0.92 : 1
    }

    /// Multiplier on the spoken advice. Never above 1.
    var speedFactor: Double {
        self == .extra ? 0.95 : 1
    }

    var grouping: CurveGrouping { self == .grouped ? .wide : .standard }
}

/// What a person told RydAR about the road right now. Only a wet road can be reported. A dry road
/// cannot lift any advice.
enum RoadConditionStore {
    static let wetKey = "rydar.roadWet"

    static func isWet(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: wetKey)
    }

    static func setWet(_ wet: Bool, _ defaults: UserDefaults = .standard) {
        defaults.set(wet, forKey: wetKey)
    }
}

/// Everything the engine knows about the vehicle, the person's settings, and the conditions that
/// can only make a warning earlier or more cautious.
struct EngineContext: Equatable {
    static let wetSpeedFactor = 0.92
    static let wetExtraLeadSeconds = 2.0
    static let darkExtraLeadSeconds = 1.5

    var vehicle: VehicleProfile = .car
    var alertLevel: AlertLevel = .standard
    /// The "Wet road" switch on the drive screen.
    var manualWet = false
    /// The camera reads standing water or snow.
    var cameraWet = false
    /// The sun is down at this place and time, or the clock says night.
    var dark = false

    static let standard = EngineContext()

    var wet: Bool { manualWet || cameraWet }

    static func current(_ defaults: UserDefaults = .standard) -> EngineContext {
        EngineContext(
            vehicle: .stored(defaults),
            alertLevel: .stored(defaults),
            manualWet: RoadConditionStore.isWet(defaults)
        )
    }
}

/// Applies the vehicle, alert level, wet road, and darkness to a decision the engine has already
/// made. These are the only rules, and each one points the same way:
/// - look-ahead never falls below the input;
/// - suggested speeds and the warning threshold never rise above the input;
/// - a warning the input gave is still given.
/// It reads nothing else and changes no surface, friction, canWarn, or silence rule.
func applyEngineContext(
    to base: WarningDecision,
    context: EngineContext,
    speedMps: Double,
    effectiveSpeedMPH: Double
) -> WarningDecision {
    let numbers = [base.lookAheadMeters, base.suggestedLowMPH, base.suggestedHighMPH, base.warnAboveMPH]
    guard numbers.allSatisfy(\.isFinite), speedMps.isFinite, effectiveSpeedMPH.isFinite else { return base }

    var extraSeconds = max(0, context.alertLevel.extraLeadSeconds)
    if context.wet { extraSeconds += EngineContext.wetExtraLeadSeconds }
    if context.dark { extraSeconds += EngineContext.darkExtraLeadSeconds }
    let leadFactor = max(1, context.vehicle.leadFactor)
    let speed = max(0, speedMps)
    let target = min(450, max(100, speed * (warningLeadSeconds + extraSeconds) * leadFactor))
    let stretched = min(450, base.lookAheadMeters * leadFactor)

    var speedFactor = min(1, max(0, context.vehicle.speedFactor))
        * min(1, max(0, context.alertLevel.speedFactor))
    if context.wet { speedFactor *= EngineContext.wetSpeedFactor }
    let warnFactor = speedFactor * min(1, max(0, context.alertLevel.warnThresholdFactor))

    var adjusted = base
    adjusted.lookAheadMeters = max(base.lookAheadMeters, target, stretched)
    adjusted.suggestedLowMPH = min(base.suggestedLowMPH, base.suggestedLowMPH * speedFactor)
    adjusted.suggestedHighMPH = min(base.suggestedHighMPH, base.suggestedHighMPH * speedFactor)
    adjusted.warnAboveMPH = min(base.warnAboveMPH, base.warnAboveMPH * warnFactor, adjusted.suggestedLowMPH)
    adjusted.shouldWarn = base.shouldWarn || effectiveSpeedMPH > adjusted.warnAboveMPH
    return adjusted
}

/// How far apart back-to-back bends may be, and how much sharper a bend may be and still join the group.
struct CurveGrouping: Equatable {
    var gapMeters: Double
    var sharperByMPH: Int

    static let standard = CurveGrouping(gapMeters: CurveAlerts.groupGapMeters, sharperByMPH: CurveAlerts.sharperByMPH)
    /// A wider reach. A sharper bend joins the group because the cue names the sharpest advice.
    static let wide = CurveGrouping(gapMeters: 800, sharperByMPH: Int.max / 2)
}
