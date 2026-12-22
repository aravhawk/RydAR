import AVFoundation
import XCTest
@testable import RydAR

/// Spoken units and voice choice. These check text and selection logic; they say nothing about how a voice sounds.
final class SpeechRenderingTests: XCTestCase {
    private func copy(_ language: SpokenLanguage, _ speed: UnitSystem, _ distance: UnitSystem? = nil) -> SpokenCopy {
        SpokenCopy(language: language, speedUnits: speed, distanceUnits: distance ?? speed,
                   locale: Locale(identifier: language == .spanish ? "es_US" : "en_US"))
    }

    func testEnglishUnitsAreSpokenInFullWords() {
        let en = SpeechRendering.self
        XCTAssertEqual(en.utteranceText(for: "Slow to 25 mph for the curve ahead.", language: .english),
                       "Slow to 25 miles per hour for the curve ahead.")
        XCTAssertEqual(en.utteranceText(for: "Slow to 1 mph for the curve ahead.", language: .english),
                       "Slow to 1 mile per hour for the curve ahead.")
        XCTAssertEqual(en.utteranceText(for: "Slow to 40 km/h for the curve ahead.", language: .english),
                       "Slow to 40 kilometers per hour for the curve ahead.")
        XCTAssertEqual(en.utteranceText(for: "Curves ahead for the next 550 feet, keep it under 17 mph.", language: .english),
                       "Curves ahead for the next 550 feet, keep it under 17 miles per hour.")
        XCTAssertEqual(en.utteranceText(for: "3 curves ahead over the next half mile, keep it under 20 km/h.", language: .english),
                       "3 curves ahead over the next half mile, keep it under 20 kilometers per hour.")
        XCTAssertEqual(en.utteranceText(for: "Keep it under 30 kph", language: .english), "Keep it under 30 kilometers per hour")
    }

    func testSpanishShortUnitsUseSpanishWordsAndFullWordsPassThrough() {
        XCTAssertEqual(SpeechRendering.utteranceText(for: "Reduzca a 40 km/h para la curva que viene.", language: .spanish),
                       "Reduzca a 40 kilómetros por hora para la curva que viene.")
        XCTAssertEqual(SpeechRendering.utteranceText(for: "Reduzca a 1 mph para la curva que viene.", language: .spanish),
                       "Reduzca a 1 milla por hora para la curva que viene.")
        let full = "Reduzca a 25 millas por hora para la curva que viene."
        XCTAssertEqual(SpeechRendering.utteranceText(for: full, language: .spanish), full)
    }

    func testOnlyANumberFollowedByAUnitChanges() {
        for unchanged in ["Sharp turn ahead. Slow down.", "GPS signal lost. Curve warnings are paused.",
                          "mph", "Slow to mph", "25mph", "25 mphx", "2.5 mph", "1,5 km/h", "25 km/hr", "x25 mph"] {
            XCTAssertEqual(SpeechRendering.utteranceText(for: unchanged, language: .english), unchanged, unchanged)
        }
    }

    /// Every line the engine can build: single and grouped cues, both languages, both unit systems, every
    /// advice from 0 to 90 mph and grouped ranges from 100 m to 3 km. The spoken text must carry no
    /// abbreviation, and must differ from the line only in the unit words.
    func testEveryWarningTemplateIsSpokenWithoutAbbreviations() {
        let banned = try! NSRegularExpression(pattern: "\\b(mph|kph|kmh)\\b|km/h", options: [.caseInsensitive])
        var lines = 0
        for language in SpokenLanguage.allCases {
            for (speed, distance) in [(UnitSystem.imperial, UnitSystem.imperial), (.metric, .metric), (.imperial, .metric), (.metric, .imperial)] {
                let c = copy(language, speed, distance)
                for mph in 0...90 {
                    var built = [c.curveWarning(advisoryMPH: mph)]
                    for meters in stride(from: 100.0, through: 3000, by: 75) {
                        built.append(c.groupedWarning(limitMPH: mph, endMeters: meters))
                        built.append(c.groupedWarning(limitMPH: mph, endMeters: meters, count: 3))
                    }
                    for line in built {
                        lines += 1
                        let spoken = SpeechRendering.utteranceText(for: line, language: language)
                        let text = NSRange(spoken.startIndex..., in: spoken)
                        XCTAssertNil(banned.firstMatch(in: spoken, range: text), "\(language) \(speed): \(spoken)")
                        let unitWords = ["miles per hour", "mile per hour", "kilometers per hour", "kilometer per hour",
                                         "millas por hora", "milla por hora", "kilómetros por hora", "kilómetro por hora"]
                        var a = line, b = spoken
                        for word in unitWords { b = b.replacingOccurrences(of: word, with: "U") }
                        for word in ["mph", "km/h"] + unitWords { a = a.replacingOccurrences(of: word, with: "U") }
                        XCTAssertEqual(a, b, "only the unit may change: \(line) -> \(spoken)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(lines, 10_000)
    }

    func testTheDisplayedLineIsNotChanged() throws {
        // The banner, Live Activity, logs and replay read SpokenCopy; it still writes the short unit.
        XCTAssertEqual(copy(.english, .imperial).curveWarning(advisoryMPH: 25), "Slow to 25 mph for the curve ahead.")
        XCTAssertEqual(copy(.english, .metric).curveWarning(advisoryMPH: 25), "Slow to 40 km/h for the curve ahead.")
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("RydAR/SpeechPrompt.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("AVSpeechUtterance(string: SpeechRendering.utteranceText(for: spoken, language: .current))"))
        XCTAssertTrue(source.contains("let spoken = line"), "the fallback banner still gets the original line")
    }

    // MARK: voice choice

    private struct Sample {
        var quality: AVSpeechSynthesisVoiceQuality
        var language: String
        var identifier: String
        var novelty = false
        var personal = false
    }

    private func pick(_ voices: [Sample], _ code: String) -> Sample? {
        SpeechVoicePicker.best(from: voices, languageCode: code, quality: \.quality, language: \.language,
                               identifier: \.identifier, novelty: \.novelty, personal: \.personal)
    }

    func testPremiumBeatsEnhancedBeatsDefaultWithinTheLanguage() {
        let voices = [
            Sample(quality: .default, language: "en-US", identifier: "com.apple.voice.compact.en-US.Samantha"),
            Sample(quality: .enhanced, language: "en-US", identifier: "com.apple.voice.enhanced.en-US.Evan"),
            Sample(quality: .premium, language: "en-US", identifier: "com.apple.voice.premium.en-US.Zoe"),
            Sample(quality: .premium, language: "es-MX", identifier: "com.apple.voice.premium.es-MX.Paulina"),
        ]
        XCTAssertEqual(pick(voices, "en-US")?.identifier, "com.apple.voice.premium.en-US.Zoe")
        XCTAssertEqual(pick(Array(voices.dropLast(2)), "en-US")?.identifier, "com.apple.voice.enhanced.en-US.Evan")
        XCTAssertEqual(pick(voices, "es-US")?.language, "es-MX", "same language family, no English voice for Spanish")
    }

    func testWithOnlyCompactVoicesTheDefaultIsStillChosen() {
        let compact = [Sample(quality: .default, language: "en-US", identifier: "com.apple.voice.compact.en-US.Samantha"),
                       Sample(quality: .default, language: "en-GB", identifier: "com.apple.voice.compact.en-GB.Daniel")]
        XCTAssertEqual(pick(compact, "en-GB")?.identifier, "com.apple.voice.compact.en-GB.Daniel", "exact locale breaks the tie")
        XCTAssertNil(pick([], "en-US"), "no voice listed: SpeechPrompt falls back to AVSpeechSynthesisVoice(language:)")
    }

    func testPersonalAndNoveltyVoicesAreNeverChosen() {
        let voices = [
            Sample(quality: .default, language: "en-US", identifier: "com.apple.voice.compact.en-US.Samantha"),
            Sample(quality: .premium, language: "en-US", identifier: "com.apple.speech.personalvoice.1", personal: true),
            Sample(quality: .premium, language: "en-US", identifier: "com.apple.speech.synthesis.voice.Zarvox", novelty: true),
        ]
        XCTAssertEqual(pick(voices, "en-US")?.identifier, "com.apple.voice.compact.en-US.Samantha")
    }

    func testTheChoiceDoesNotDependOnListOrder() {
        let voices = [
            Sample(quality: .enhanced, language: "en-US", identifier: "com.apple.voice.enhanced.en-US.Evan"),
            Sample(quality: .enhanced, language: "en-US", identifier: "com.apple.voice.enhanced.en-US.Allison"),
            Sample(quality: .enhanced, language: "en-US", identifier: "com.apple.voice.enhanced.en-US.Tom"),
        ]
        let first = pick(voices, "en-US")?.identifier
        XCTAssertEqual(pick(voices.reversed(), "en-US")?.identifier, first)
        XCTAssertEqual(pick([voices[1], voices[2], voices[0]], "en-US")?.identifier, first)
    }

    /// The real device list, whatever this simulator has installed. Reports it; asserts only the rules.
    func testTheInstalledVoiceListResolvesWithinTheWarningLanguage() {
        for code in ["en-US", "es-US", "es-MX", "de-DE"] {
            let voice = SpeechPrompt.resolvedVoice(languageCode: code)
            let family = SpeechVoicePicker.warningLanguage(for: code).prefix(2)
            print("RYDAR-VOICE \(code) -> \(voice?.identifier ?? "nil") quality=\(voice.map { SpeechVoicePicker.rank($0.quality) } ?? 0)")
            if let voice {
                XCTAssertTrue(voice.language.hasPrefix(String(family)), "\(code) got \(voice.language)")
                XCTAssertFalse(voice.voiceTraits.contains(.isPersonalVoice))
                XCTAssertFalse(voice.voiceTraits.contains(.isNoveltyVoice))
            }
        }
    }
}
