import Foundation

/// Off by default. Off keeps today's behavior exactly: trips are gated to the bundled Arkansas
/// outline and the copy says Arkansas. On adds the outlines of installed state packs to the gate and
/// words the "no data here" states without naming a state.
enum MultiStateFlag {
    static let defaultsKey = "rydar.multiStateCoverage"

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: defaultsKey)
    }
}

enum AppCoverage {
    /// The outline a trip is checked against. With the flag off this is the bundled Arkansas
    /// outline and nothing else. Nil means there is nothing to check against, which callers treat
    /// as covered so a missing file never blocks a trip.
    static func current(
        defaults: UserDefaults = .standard,
        packs: StatePackStore? = StatePackStore.shared
    ) -> CoverageRegion? {
        let arkansas = CoverageRegion.bundled
        guard MultiStateFlag.isEnabled(defaults), let extra = packs?.coverage() else { return arkansas }
        return arkansas.map { $0.merged(with: extra) } ?? extra
    }
}

/// Words for the "outside coverage" path, one place so the flag switches all of them together.
enum CoverageCopy {
    static func outsideHeadline(_ defaults: UserDefaults = .standard) -> String {
        MultiStateFlag.isEnabled(defaults) ? "Outside coverage" : "Outside Arkansas"
    }

    static func homeExplanation(_ defaults: UserDefaults = .standard) -> String {
        MultiStateFlag.isEnabled(defaults)
            ? "RydAR doesn't have curve data for this area yet."
            : "RydAR covers Arkansas roads. More states are coming soon."
    }
}
