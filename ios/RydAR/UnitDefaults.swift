import Foundation

/// Speed and distance units a region starts with. The UK shows speed in mph and distances in metres.
struct UnitProfile: Equatable {
    var speed: UnitSystem
    var distance: UnitSystem?
}

enum UnitDefaults {
    private static let imperialRegions: Set<String> = ["US", "LR", "MM"]
    static let onboardingKey = "rydar.onboardingComplete"

    static func profile(for locale: Locale) -> UnitProfile {
        let region = locale.region?.identifier
        if region == "GB" { return UnitProfile(speed: .imperial, distance: .metric) }
        if let region, imperialRegions.contains(region) { return UnitProfile(speed: .imperial, distance: nil) }
        if region == nil, locale.measurementSystem == .us { return UnitProfile(speed: .imperial, distance: nil) }
        return UnitProfile(speed: .metric, distance: nil)
    }

    /// One sentence for Settings and onboarding naming the units now in use.
    static func summary(speedRaw: String, distanceRaw: String) -> String {
        let speed = UnitSystem(rawValue: speedRaw) ?? .imperial
        let distance = UnitSystem(rawValue: distanceRaw) ?? speed
        switch (speed, distance) {
        case (.imperial, .imperial): return String(localized: "Miles per hour and feet.")
        case (.metric, .metric): return String(localized: "Kilometers per hour and meters.")
        case (.imperial, .metric): return String(localized: "Miles per hour and meters.")
        case (.metric, .imperial): return String(localized: "Kilometers per hour and feet.")
        }
    }

    /// Runs once at launch. An install that already finished onboarding was showing imperial units
    /// without ever saving a choice, so it keeps imperial. Only a new install takes its region's units.
    static func migrate(defaults: UserDefaults = .standard, locale: Locale = .current) {
        guard defaults.string(forKey: UnitSystem.key) == nil else { return }
        if defaults.bool(forKey: onboardingKey) {
            defaults.set(UnitSystem.imperial.rawValue, forKey: UnitSystem.key)
            return
        }
        let profile = profile(for: locale)
        defaults.set(profile.speed.rawValue, forKey: UnitSystem.key)
        if let distance = profile.distance {
            defaults.set(distance.rawValue, forKey: UnitSystem.distanceKey)
        }
    }
}
