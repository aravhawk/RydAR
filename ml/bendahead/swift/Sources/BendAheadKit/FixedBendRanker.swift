import Foundation

/// The shipped fallback (FALLBACK_SPEC.md): the fixed geometry rule frozen on the train cities.
/// Score = -ln(min radius m) + 2 ln(bend length m), on BendAhead's own bend detection. No weights, no dataset terms.
///
/// It orders bends for review or prioritization only. It must not set, raise, or lower an advisory speed,
/// and must not suppress, delay, or silence a warning.
public enum FixedBendRanker {
    public static let ruleName = "radius_plus_length_w2.0"

    public static func score(minRadiusM: Double, lengthM: Double) -> Double {
        -log(minRadiusM) + 2.0 * log(max(1.0, lengthM))
    }

    /// Every bend on a travel-order polyline (local meters) with its fallback score.
    public static func rank(_ points: [BendPoint], config: BendGeometryConfig = BendGeometryConfig()) -> [(bend: DetectedBend, score: Double)] {
        let rp = BendGeometry.resample(points, step: config.stepM)
        let kappa = BendGeometry.signedCurvature(rp, config: config)
        return BendGeometry.detectBends(kappa, config: config).map { ($0, score(minRadiusM: $0.minRadiusM, lengthM: $0.lengthM)) }
    }
}
