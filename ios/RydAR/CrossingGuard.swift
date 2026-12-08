import Foundation

/// A curve that crosses the car's path is another road, not the one the car is on: an overpass, an
/// underpass, a cross street, or a bend at a T. From far away the matcher only sees which way the
/// nearest point lies, so a curve whose middle sits straight ahead looks like the road ahead
/// whatever way it runs. This compares the car's course with the curve's own line there.
///
/// It can only turn a match down, so it counts as suppression. It ships off, and docs/maintainers/issue-17/engine-driving-context.md
/// holds the replay numbers a person would want before switching it on.
enum CrossingGuard {
    static let defaultsKey = "rydar.crossingGuard"
    static let defaultEnabled = false

    /// The most the curve's line may differ from the car's course, either way along it. A road the
    /// car is on enters a bend within this at every sampled Arkansas approach; see the replay test.
    static let maxTangentErrorDegrees = 60.0

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultEnabled
    }

    /// Inside the base engine's own on-curve distance the tangent test already runs, so this adds
    /// nothing there.
    static func keepsMatch(distanceMeters: Double, tangentError: Double) -> Bool {
        distanceMeters < DriveRules.onCurveMeters || tangentError <= maxTangentErrorDegrees
    }
}
