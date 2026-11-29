import XCTest
@testable import RydAR

final class UnitDefaultsTests: XCTestCase {
    private func suite(_ name: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: "ws14.units.\(name)")!
        defaults.removePersistentDomain(forName: "ws14.units.\(name)")
        return defaults
    }

    func testRegionProfiles() {
        XCTAssertEqual(UnitDefaults.profile(for: Locale(identifier: "en_US")), UnitProfile(speed: .imperial, distance: nil))
        XCTAssertEqual(UnitDefaults.profile(for: Locale(identifier: "es_US")), UnitProfile(speed: .imperial, distance: nil))
        XCTAssertEqual(UnitDefaults.profile(for: Locale(identifier: "en_GB")), UnitProfile(speed: .imperial, distance: .metric))
        for identifier in ["en_CA", "fr_CA", "es_ES", "es_MX", "de_DE", "fr_FR", "pt_BR", "en_AU"] {
            XCTAssertEqual(
                UnitDefaults.profile(for: Locale(identifier: identifier)),
                UnitProfile(speed: .metric, distance: nil),
                identifier
            )
        }
    }

    func testANewInstallTakesItsRegionsUnits() {
        let defaults = suite("new-es")
        UnitDefaults.migrate(defaults: defaults, locale: Locale(identifier: "es_ES"))
        XCTAssertEqual(defaults.string(forKey: UnitSystem.key), "metric")
        XCTAssertNil(defaults.string(forKey: UnitSystem.distanceKey))

        let uk = suite("new-gb")
        UnitDefaults.migrate(defaults: uk, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(uk.string(forKey: UnitSystem.key), "imperial")
        XCTAssertEqual(uk.string(forKey: UnitSystem.distanceKey), "metric")

        let us = suite("new-us")
        UnitDefaults.migrate(defaults: us, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(us.string(forKey: UnitSystem.key), "imperial")
    }

    func testAnExistingInstallKeepsImperialUnitsEvenInAMetricRegion() {
        let defaults = suite("existing")
        defaults.set(true, forKey: UnitDefaults.onboardingKey)
        UnitDefaults.migrate(defaults: defaults, locale: Locale(identifier: "es_ES"))
        XCTAssertEqual(defaults.string(forKey: UnitSystem.key), "imperial")
        XCTAssertNil(defaults.string(forKey: UnitSystem.distanceKey))
    }

    func testAChoiceTheRiderAlreadyMadeIsNeverOverwritten() {
        for onboarded in [true, false] {
            let defaults = suite("chosen-\(onboarded)")
            defaults.set("metric", forKey: UnitSystem.key)
            defaults.set(onboarded, forKey: UnitDefaults.onboardingKey)
            UnitDefaults.migrate(defaults: defaults, locale: Locale(identifier: "en_US"))
            XCTAssertEqual(defaults.string(forKey: UnitSystem.key), "metric")
            XCTAssertNil(defaults.string(forKey: UnitSystem.distanceKey))
        }
    }

    func testMigrationRunsOnceAndStaysPut() {
        let defaults = suite("idempotent")
        UnitDefaults.migrate(defaults: defaults, locale: Locale(identifier: "en_GB"))
        UnitDefaults.migrate(defaults: defaults, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(defaults.string(forKey: UnitSystem.key), "imperial")
        XCTAssertEqual(defaults.string(forKey: UnitSystem.distanceKey), "metric")
    }

    func testDistanceFollowsSpeedUnlessOverridden() {
        let standard = UserDefaults.standard
        let savedSpeed = standard.string(forKey: UnitSystem.key)
        let savedDistance = standard.string(forKey: UnitSystem.distanceKey)
        defer {
            standard.set(savedSpeed, forKey: UnitSystem.key)
            standard.set(savedDistance, forKey: UnitSystem.distanceKey)
        }
        standard.set("imperial", forKey: UnitSystem.key)
        standard.removeObject(forKey: UnitSystem.distanceKey)
        XCTAssertEqual(UnitSystem.currentDistance, .imperial)
        XCTAssertEqual(distanceText(meters: 76.2), "250 ft")
        standard.set("metric", forKey: UnitSystem.distanceKey)
        XCTAssertEqual(UnitSystem.current, .imperial)
        XCTAssertEqual(UnitSystem.currentDistance, .metric)
        XCTAssertEqual(distanceText(meters: 76.2), "80 m")
        XCTAssertEqual(speedText(mph: 25, down: true), "25 mph")
        standard.set("", forKey: UnitSystem.distanceKey)
        XCTAssertEqual(UnitSystem.currentDistance, .imperial)
    }

    func testSummarySentencesNameBothUnits() {
        XCTAssertEqual(UnitDefaults.summary(speedRaw: "imperial", distanceRaw: ""), "Miles per hour and feet.")
        XCTAssertEqual(UnitDefaults.summary(speedRaw: "metric", distanceRaw: ""), "Kilometers per hour and meters.")
        XCTAssertEqual(UnitDefaults.summary(speedRaw: "imperial", distanceRaw: "metric"), "Miles per hour and meters.")
        XCTAssertEqual(UnitDefaults.summary(speedRaw: "metric", distanceRaw: "imperial"), "Kilometers per hour and feet.")
    }
}
