import XCTest
@testable import RydAR

final class LocalizationTests: XCTestCase {
    private static let sourceRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RydAR")

    private func loadCatalog(_ name: String) throws -> [String: [String: Any]] {
        let data = try Data(contentsOf: Self.sourceRoot.appendingPathComponent(name))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["sourceLanguage"] as? String, "en")
        return try XCTUnwrap(json["strings"] as? [String: [String: Any]])
    }

    private func spanishValues(_ entry: [String: Any]) -> [String] {
        guard let localizations = entry["localizations"] as? [String: Any],
              let spanish = localizations["es"] as? [String: Any] else { return [] }
        if let unit = spanish["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
            return [value]
        }
        guard let variations = spanish["variations"] as? [String: Any],
              let plural = variations["plural"] as? [String: Any] else { return [] }
        return plural.values.compactMap { form in
            ((form as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
        }
    }

    private func placeholders(_ text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?(?:lld|@|\\.\\d+f|lf|d)")
        let range = NSRange(text.startIndex..., in: text)
        return pattern.matches(in: text, range: range).map { String(text[Range($0.range, in: text)!]) }.sorted()
    }

    func testEveryCatalogKeyHasASpanishValueWithTheSamePlaceholders() throws {
        let strings = try loadCatalog("Localizable.xcstrings")
        XCTAssertGreaterThan(strings.count, 150)
        for (key, entry) in strings where entry["shouldTranslate"] as? Bool != false {
            let values = spanishValues(entry)
            XCTAssertFalse(values.isEmpty, "No Spanish value for \(key)")
            for value in values {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, "Empty Spanish for \(key)")
                XCTAssertEqual(placeholders(value), placeholders(key), "Placeholders differ in \(key)")
            }
        }
    }

    func testInfoPlistStringsAreTranslated() throws {
        let strings = try loadCatalog("InfoPlist.xcstrings")
        for key in ["NSCameraUsageDescription", "NSLocationWhenInUseUsageDescription", "NSMotionUsageDescription", "PreciseCurve"] {
            let entry = try XCTUnwrap(strings[key], "Missing \(key)")
            XCTAssertFalse(spanishValues(entry).isEmpty, "No Spanish value for \(key)")
        }
    }

    func testTheSpanishTextFitsWhereTheEnglishDoes() throws {
        let strings = try loadCatalog("Localizable.xcstrings")
        for (key, entry) in strings where entry["shouldTranslate"] as? Bool != false {
            for value in spanishValues(entry) {
                let limit = Double(key.count) * 2.0 + 8
                XCTAssertLessThanOrEqual(Double(value.count), limit, "Spanish for \(key) is too long to fit: \(value)")
            }
        }
    }

    func testPluralsHaveOneAndOtherForms() throws {
        let strings = try loadCatalog("Localizable.xcstrings")
        let plural = try XCTUnwrap(strings["%lld curves over the suggested speed"])
        XCTAssertEqual(spanishValues(plural).count, 2)
    }

    // MARK: spoken sentences

    private func copy(_ language: SpokenLanguage, speed: UnitSystem, distance: UnitSystem? = nil, locale: String = "en_US") -> SpokenCopy {
        SpokenCopy(language: language, speedUnits: speed, distanceUnits: distance ?? speed, locale: Locale(identifier: locale))
    }

    func testLanguageResolution() {
        XCTAssertEqual(SpokenLanguage.resolve("es"), .spanish)
        XCTAssertEqual(SpokenLanguage.resolve("es-MX"), .spanish)
        XCTAssertEqual(SpokenLanguage.resolve("es_419"), .spanish)
        XCTAssertEqual(SpokenLanguage.resolve("en-GB"), .english)
        XCTAssertEqual(SpokenLanguage.resolve("fr"), .english)
        XCTAssertEqual(SpokenLanguage.resolve("est"), .english)
    }

    func testEnglishWarningsMatchTheOriginalWording() {
        let imperial = copy(.english, speed: .imperial)
        XCTAssertEqual(imperial.curveWarning(advisoryMPH: 25), "Slow to 25 mph for the curve ahead.")
        let metric = copy(.english, speed: .metric)
        XCTAssertEqual(metric.curveWarning(advisoryMPH: 25), "Slow to 40 km/h for the curve ahead.")
        XCTAssertEqual(imperial.groupedWarning(limitMPH: 20, endMeters: 800),
                       "Curves ahead for the next half mile, keep it under 20 mph.")
    }

    func testSpanishSingleCurveWarning() {
        XCTAssertEqual(copy(.spanish, speed: .imperial).curveWarning(advisoryMPH: 25),
                       "Reduzca a 25 millas por hora para la curva que viene.")
        XCTAssertEqual(copy(.spanish, speed: .metric).curveWarning(advisoryMPH: 25),
                       "Reduzca a 40 kilómetros por hora para la curva que viene.")
        XCTAssertEqual(copy(.spanish, speed: .imperial).curveWarning(advisoryMPH: 1),
                       "Reduzca a 1 milla por hora para la curva que viene.")
    }

    func testSpanishGroupedWarningAndDistances() {
        let miles = copy(.spanish, speed: .imperial)
        XCTAssertEqual(miles.groupedWarning(limitMPH: 20, endMeters: 800),
                       "Curvas adelante durante media milla. Mantenga menos de 20 millas por hora.")
        XCTAssertEqual(miles.distancePhrase(meters: 400), "un cuarto de milla")
        XCTAssertEqual(miles.distancePhrase(meters: 1609.344), "una milla")
        XCTAssertEqual(miles.distancePhrase(meters: 3218.688), "2 millas")
        XCTAssertEqual(miles.distancePhrase(meters: 100), "350 pies")
        let metric = copy(.spanish, speed: .metric, locale: "es_ES")
        XCTAssertEqual(metric.distancePhrase(meters: 500), "500 metros")
        XCTAssertEqual(metric.distancePhrase(meters: 1000), "un kilómetro")
        XCTAssertEqual(metric.distancePhrase(meters: 3000), "3 kilómetros")
        XCTAssertEqual(metric.distancePhrase(meters: 1500), "1,5 kilómetros")
        XCTAssertEqual(copy(.spanish, speed: .metric, locale: "es_MX").distancePhrase(meters: 1500), "1.5 kilómetros")
    }

    func testSpanishScreenNoticesKeepTheShortUnit() {
        let metric = copy(.spanish, speed: .metric)
        XCTAssertEqual(metric.suggestedNotice(limitMPH: 25), "Velocidad sugerida: 40 km/h")
        XCTAssertEqual(metric.groupedNotice(limitMPH: 25), "Mantenga menos de 40 km/h")
        XCTAssertEqual(copy(.english, speed: .imperial).suggestedNotice(limitMPH: 25), "Suggested speed: 25 mph")
    }

    func testMixedUnitsUseSpeedUnitForSpeedAndDistanceUnitForDistance() {
        let uk = copy(.english, speed: .imperial, distance: .metric)
        XCTAssertEqual(uk.curveWarning(advisoryMPH: 30), "Slow to 30 mph for the curve ahead.")
        XCTAssertEqual(uk.distancePhrase(meters: 500), "500 meters")
    }

    func testBadNumbersNeverCrashEitherLanguage() {
        for language in SpokenLanguage.allCases {
            let spoken = copy(language, speed: .metric)
            _ = spoken.distancePhrase(meters: .nan)
            _ = spoken.distancePhrase(meters: .infinity)
            _ = spoken.distancePhrase(meters: -50)
            _ = spoken.curveWarning(advisoryMPH: Int.max / 2)
        }
    }

    func testVoiceLanguageFollowsTheDeviceForEnglishAndSpanishOnly() {
        XCTAssertEqual(SpeechVoicePicker.warningLanguage(for: "es-US"), "es-US")
        XCTAssertEqual(SpeechVoicePicker.warningLanguage(for: "es_MX"), "es-MX")
        XCTAssertEqual(SpeechVoicePicker.warningLanguage(for: "de-DE"), "en-US")
        XCTAssertEqual(SpokenLanguage.spanish.fallbackVoiceTag, "es-US")
        XCTAssertEqual(SpokenLanguage.english.fallbackVoiceTag, "en-US")
    }
}
