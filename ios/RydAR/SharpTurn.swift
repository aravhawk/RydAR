import Foundation

/// Off keeps the numeric engine exactly as it was. On adds a plain "sharp turn ahead" caution for the
/// bends `canWarn` drops for being under 50 ft in radius. See docs/maintainers/issue-17/engine-driving-context.md.
enum SharpTurnFlag {
    static let defaultsKey = "rydar.sharpTurnCaution"
    static let defaultEnabled = true

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultEnabled
    }
}

/// A bend under 50 ft in radius is dropped from the numeric advice because its vertices are sparse
/// and the radius is not trustworthy. The bend itself is real: the file's own flag names it a
/// corner or hairpin. This gives it a generic caution with no speed in it, so there is no number
/// that could be wrong.
enum SharpTurnCaution {
    static let hairpinFlag = "lt50ft_corner_or_hairpin"
    /// The only other flag a sharp-turn candidate may carry. Every other flag (closed loop, ramp,
    /// and so on) keeps the bend out.
    static let toleratedFlags: Set<String> = [hairpinFlag, "sparse_vertices_gt25m"]
    /// A corner that turns less than this is not a hairpin whatever its radius says.
    static let minimumDeflectionDegrees = 60.0
    /// Below this the car is already slow enough for any bend this tight. The tightest radius the
    /// numeric model still allows (50 ft, paved) has a low end of 9.9 mph.
    static let minimumSpeedMPH = 15.0
    /// Longer than the 12 second numeric lead, so the caution comes earlier.
    static let leadSeconds = 15.0
    static var spokenLine: String { localizedText("Sharp turn ahead. Slow down.") }

    /// Same screens as `canWarn` (closed loops, private roads, ramps), but the radius flag and the
    /// radius itself are the reason it qualifies.
    static func qualifies(_ curve: Curve) -> Bool {
        let flags = curve.qualityFlags
            .split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard flags.contains(hairpinFlag), flags.allSatisfy({ toleratedFlags.contains($0) }) else { return false }
        guard curve.radiusFeet < 50 else { return false }
        guard curve.deflectionDegrees.isFinite, curve.deflectionDegrees >= minimumDeflectionDegrees else { return false }
        return passesRoadScreens(curve)
    }

    /// The closed-loop, private-road, and ramp screens of canWarn, repeated here so canWarn itself
    /// stays untouched. A test pins the two together.
    static func passesRoadScreens(_ curve: Curve) -> Bool {
        if curve.closedLoop { return false }
        if curve.roadClass.range(of: "private", options: .caseInsensitive) != nil { return false }
        if curve.roadClass.range(of: "ramp", options: .caseInsensitive) != nil { return false }
        if isRampDesign(curve.roadDesign) { return false }
        return true
    }
}

/// Follows hairpin candidates the way the numeric path follows curves: a match must hold for three
/// fixes, a caution speaks once per pass, and one that is too close or already behind never speaks
/// late.
struct SharpTurnTracker {
    private var streakID: String?
    private var streak = 0
    private var lastMatchAt: Date?
    private var spoken: Set<String> = []
    private var silenced: Set<String> = []
    private var closest: [String: Double] = [:]

    mutating func reset() {
        self = SharpTurnTracker()
    }

    /// True when a caution should play on this fix. `blocked` is set when a numeric warning is
    /// playing or the junction is ambiguous. The caution then waits, and is not used up.
    mutating func evaluate(
        fix: LocationFix,
        nearby: [Curve],
        effectiveSpeedMPH: Double,
        moment: Date,
        soundAllowed: Bool,
        blocked: Bool
    ) -> Bool {
        let candidates = nearby.filter(SharpTurnCaution.qualifies)
        let present = Set(candidates.map(\.id))
        spoken.formIntersection(present)
        silenced.formIntersection(present)
        closest = closest.filter { present.contains($0.key) }
        guard !candidates.isEmpty else {
            endStreak(at: moment)
            return false
        }

        let speed = max(0, fix.speedMps)
        let lookAhead = min(450, max(100, speed * SharpTurnCaution.leadSeconds))
        var hot: [(curve: Curve, distance: Double)] = []
        for curve in candidates {
            let sight = Geo.sight(
                latitude: fix.latitude,
                longitude: fix.longitude,
                courseDegrees: fix.courseDegrees,
                curve: curve
            )
            guard sight.headingError <= 90 else {
                if let nearest = closest[curve.id], sight.distanceMeters > nearest + DriveRules.passClearMeters {
                    spoken.remove(curve.id)
                    silenced.remove(curve.id)
                    closest.removeValue(forKey: curve.id)
                }
                continue
            }
            closest[curve.id] = min(closest[curve.id] ?? sight.distanceMeters, sight.distanceMeters)
            let sideways = sight.distanceMeters * sin(sight.headingError * .pi / 180)
            let onThisRoad = sight.distanceMeters < DriveRules.onCurveMeters
                || sideways <= max(DriveRules.lateralFloorMeters, sight.distanceMeters * DriveRules.lateralFraction)
            let confidence = onThisRoad ? max(0, cos(sight.headingError * .pi / 180)) : 0
            if confidence >= DriveRules.matchConfidenceMinimum {
                hot.append((curve, sight.distanceMeters))
            }
        }
        hot.sort { $0.distance < $1.distance }
        guard let target = hot.first(where: {
            $0.distance <= lookAhead && !spoken.contains($0.curve.id) && !silenced.contains($0.curve.id)
        }) else {
            if hot.isEmpty { endStreak(at: moment) }
            return false
        }

        let continuous = lastMatchAt.map { moment.timeIntervalSince($0) <= DriveRules.matchGapSeconds } ?? false
        streak = (continuous && streakID == target.curve.id) ? streak + 1 : 1
        streakID = target.curve.id
        lastMatchAt = moment
        guard streak >= DriveRules.requiredFixes, soundAllowed, !blocked else { return false }
        guard effectiveSpeedMPH >= SharpTurnCaution.minimumSpeedMPH else { return false }

        let minimumWarning = max(DriveRules.minimumWarningMeters, speed * DriveRules.minimumWarningSeconds)
        let approaching = target.distance <= (closest[target.curve.id] ?? target.distance) + DriveRules.approachSlackMeters
        if target.distance < minimumWarning || !approaching {
            silenced.insert(target.curve.id)
            return false
        }
        spoken.insert(target.curve.id)
        return true
    }

    private mutating func endStreak(at moment: Date) {
        guard let lastMatchAt, moment.timeIntervalSince(lastMatchAt) > DriveRules.matchGapSeconds else { return }
        streak = 0
        streakID = nil
        self.lastMatchAt = nil
    }
}
