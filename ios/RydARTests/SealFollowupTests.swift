import AVFoundation
import XCTest
@testable import RydAR

/// Follow-ups from the GTM red-team review: voice language, stale drive readout, Curve Brief reset and a
/// visible start failure. None of these changes a warning, its text, or when it plays.
final class SealFollowupTests: XCTestCase {
    private static let sourceRoot = URL(fileURLWithPath: #filePath)
        .resolvingSymlinksInPath()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RydAR")

    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.sourceRoot.appendingPathComponent(name), encoding: .utf8)
    }

    // MARK: Voice language

    func testVoiceLanguageFollowsTheSpokenTextNotAnUnrelatedDeviceLanguage() {
        XCTAssertEqual(SpokenLanguage.spanish.voiceLanguage(deviceCode: "es-MX"), "es-MX")
        XCTAssertEqual(SpokenLanguage.spanish.voiceLanguage(deviceCode: "es_ES"), "es-ES")
        XCTAssertEqual(SpokenLanguage.spanish.voiceLanguage(deviceCode: "pt-BR"), "es-US", "Spanish text on a pt-BR phone")
        XCTAssertEqual(SpokenLanguage.spanish.voiceLanguage(deviceCode: "en-US"), "es-US")
        XCTAssertEqual(SpokenLanguage.english.voiceLanguage(deviceCode: "en-GB"), "en-GB")
        XCTAssertEqual(SpokenLanguage.english.voiceLanguage(deviceCode: "es-MX"), "en-US", "English text on a Spanish phone")
        XCTAssertEqual(SpokenLanguage.english.voiceLanguage(deviceCode: "fr-FR"), "en-US")
    }

    func testTheBetterVoiceIsStillPreferredInsideTheMatchedLanguage() {
        struct V { var id: String; var lang: String; var q: AVSpeechSynthesisVoiceQuality }
        let voices = [V(id: "en.premium", lang: "en-US", q: .premium), V(id: "es.default", lang: "es-ES", q: .default),
                      V(id: "es.enhanced", lang: "es-MX", q: .enhanced)]
        let code = SpokenLanguage.spanish.voiceLanguage(deviceCode: "pt-BR")
        let best = SpeechVoicePicker.best(from: voices, languageCode: SpeechVoicePicker.warningLanguage(for: code),
                                          quality: { $0.q }, language: { $0.lang }, identifier: { $0.id })
        XCTAssertEqual(best?.id, "es.enhanced", "never the English premium voice for Spanish text")
    }

    func testOnlyTheVoiceLanguageDefaultChangedInSpeechPrompt() throws {
        let text = try source("SpeechPrompt.swift")
        XCTAssertTrue(text.contains("languageCode: String = SpokenLanguage.current.voiceLanguage(deviceCode: AVSpeechSynthesisVoice.currentLanguageCode())"))
        XCTAssertTrue(text.contains("AVSpeechUtterance(string: SpeechRendering.utteranceText(for: spoken, language: .current))"))
        XCTAssertTrue(text.contains("utterance.prefersAssistiveTechnologySettings = true"))
        XCTAssertTrue(text.contains("utterance.rate = Self.speechRate"))
    }

    // MARK: Stale drive readout

    func testTheReadoutIsNotCurrentOnceGPSIsLostOrNeverArrived() {
        XCTAssertTrue(driveFixIsCurrent(paused: false, availability: .on))
        XCTAssertTrue(driveFixIsCurrent(paused: false, availability: .outsideCoverage))
        XCTAssertTrue(driveFixIsCurrent(paused: false, availability: .waitingForLocation), "a parked phone's place is current")
        XCTAssertFalse(driveFixIsCurrent(paused: false, availability: .gpsLost))
        XCTAssertFalse(driveFixIsCurrent(paused: false, availability: .initialFixUnavailable))
        XCTAssertTrue(driveFixIsCurrent(paused: true, availability: .gpsLost), "the paused screen has its own layout")
    }

    func testLostSignalHidesTheOldDistanceAdviceSpeedAndPlace() throws {
        let text = try source("DriveScreen.swift")
        let live = try XCTUnwrap(text.range(of: "private var liveReadout: some View"))
        let body = String(text[live.lowerBound...].prefix(2400))
        XCTAssertTrue(body.contains("if fixIsCurrent {\n                curveReadout\n            } else {\n                unavailableCurveReadout"))
        XCTAssertTrue(body.contains("if fixIsCurrent, let mph = readout.speedMPH"))
        XCTAssertTrue(body.contains("if fixIsCurrent, let pin = readout.locationPin"))
        XCTAssertTrue(body.contains("if fixIsCurrent, let measured = trip.drive.measuredSpeedMPH"))
        XCTAssertFalse(try source("TripEngine.swift").contains("driveFixIsCurrent"), "display only; the engine never reads it")
    }

    // MARK: Curve Brief reset

    func testResettingRemovesTheCruiseSpeed() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "rydar.seal-followup.\(UUID().uuidString)"))
        defaults.set(70.0, forKey: BriefSettingsStore.cruiseKey)
        BriefSettingsStore.reset(defaults)
        XCTAssertNil(defaults.object(forKey: BriefSettingsStore.cruiseKey))
    }

    func testBothConfirmedResetsClearTheCruiseSpeedOnlyAfterSuccess() throws {
        let text = try source("SettingsScreen.swift")
        let defaultsRange = try XCTUnwrap(text.range(of: "private func applyDefaults(clearTread: Bool) {"))
        XCTAssertTrue(String(text[defaultsRange.lowerBound...].prefix(700)).contains("BriefSettingsStore.reset()"))
        let delete = try XCTUnwrap(text.range(of: "private func deleteEverything() {"))
        let body = String(text[delete.lowerBound...].prefix(900))
        let tryDelete = try XCTUnwrap(body.range(of: "try trip.deleteAllData()"))
        let apply = try XCTUnwrap(body.range(of: "applyDefaults(clearTread: true)"))
        XCTAssertLessThan(tryDelete.lowerBound, apply.lowerBound, "a failed data reset must not reach the defaults")
    }

    // MARK: Start failure

    func testAFailedStartIsShownOnHomeWithTheExistingLocalizedLine() throws {
        let home = try source("HomeScreen.swift")
        XCTAssertTrue(home.contains("if trip.drive.gpsStatus == \"Trip did not start\""))
        XCTAssertTrue(home.contains(".accessibilityIdentifier(\"tripStartFailed\")"))
        XCTAssertTrue(try source("LiveTrip.swift").contains("gps: \"Trip did not start\""))
        XCTAssertTrue(try source("ContentView.swift").contains("if trip.drive.gpsStatus != \"Trip did not start\""),
                      "a failed start stays on Home, where Start trip retries")
        let data = try Data(contentsOf: Self.sourceRoot.appendingPathComponent("Localizable.xcstrings"))
        let strings = try XCTUnwrap((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: Any])
        let entry = try XCTUnwrap(strings["Trip did not start"] as? [String: Any])
        let es = ((entry["localizations"] as? [String: Any])?["es"] as? [String: Any])?["stringUnit"] as? [String: Any]
        XCTAssertEqual(es?["value"] as? String, "El viaje no se inició")
    }

    @MainActor
    func testANewStartClearsTheFailureLine() {
        let bridge = TripScreenBridge()
        bridge.drive.gpsStatus = "Trip did not start"
        bridge.start(mode: .adult, uploadOptIn: false)
        XCTAssertNotEqual(bridge.drive.gpsStatus, "Trip did not start")
    }
}
