import Foundation

/// Off keeps the original behavior exactly: trips are gated to the bundled Arkansas outline and the
/// copy says Arkansas. On adds the outlines and curves of installed state packs and words the
/// "no data here" states without naming a state. See docs/NATIONWIDE.md.
enum MultiStateFlag {
    static let defaultsKey = "rydar.multiStateCoverage"

    /// The one switch for the shipped launch state. A value stored under `defaultsKey` (a launch
    /// argument, a debug setting, a test) overrides it. False means Arkansas only. It may be true only
    /// when `StatePackManager.defaultManifestURL` is set, so there is somewhere to get other states;
    /// `tools/check-launch-state.mjs` and `LaunchStateTests` fail the build when the two disagree
    /// with the README, the location purpose string, or the site copy.
    static let defaultEnabled = false

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultEnabled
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
        if OfflineUSFlag.isActive(defaults), let region = RydUStore.bundledCoverage { return region }
        let arkansas = CoverageRegion.bundled
        guard MultiStateFlag.isEnabled(defaults), let extra = packs?.coverage() else { return arkansas }
        return arkansas.map { $0.merged(with: extra) } ?? extra
    }
}

/// Words for the "outside coverage" path, one place so the flag switches all of them together.
enum CoverageCopy {
    /// US-wide wording applies with state packs on, or with the offline US file on and present.
    private static func usWide(_ defaults: UserDefaults) -> Bool {
        MultiStateFlag.isEnabled(defaults) || OfflineUSFlag.isActive(defaults)
    }

    /// Map label for "every county we have".
    static func allRegions(_ defaults: UserDefaults = .standard) -> String {
        usWide(defaults) ? String(localized: "All coverage") : String(localized: "All of Arkansas")
    }

    /// Settings > About > Road data.
    static func roadDataSource(_ defaults: UserDefaults = .standard) -> String {
        usWide(defaults) ? "Arkansas GIS Office, OpenStreetMap, US Census TIGER/Line, FHWA HPMS" : "Arkansas GIS Office"
    }

    static func outsideHeadline(_ defaults: UserDefaults = .standard) -> String {
        usWide(defaults) ? String(localized: "Outside coverage") : String(localized: "Outside Arkansas")
    }

    static func homeExplanation(_ defaults: UserDefaults = .standard) -> String {
        usWide(defaults)
            ? String(localized: "RydAR doesn't have curve data for this area. No warnings will play here.")
            : String(localized: "RydAR only has curve data for Arkansas right now. No warnings will play here.")
    }
}

/// Which road data controls the rider sees. A build with no pack host and no installed packs has
/// nothing to download or delete, so it shows no Download button that cannot work.
enum RoadDataVisibility {
    static func showsPackManagement(_ defaults: UserDefaults = .standard, installedCount: Int) -> Bool {
        guard MultiStateFlag.isEnabled(defaults), !OfflineUSFlag.isActive(defaults) else { return false }
        return StatePackManager.configuredManifestURL(defaults) != nil || installedCount > 0
    }
}
