import Foundation
import XCTest
@testable import RydAR

/// Linux mirror of the pure halves of ios/RydARTests/SealFollowupTests.swift.
final class SealFollowupLinuxTests: XCTestCase {
    func testVoiceLanguageFollowsTheSpokenText() {
        XCTAssertEqual(SpokenLanguage.spanish.voiceLanguage(deviceCode: "es-MX"), "es-MX")
        XCTAssertEqual(SpokenLanguage.spanish.voiceLanguage(deviceCode: "es_ES"), "es-ES")
        XCTAssertEqual(SpokenLanguage.spanish.voiceLanguage(deviceCode: "pt-BR"), "es-US")
        XCTAssertEqual(SpokenLanguage.english.voiceLanguage(deviceCode: "en-GB"), "en-GB")
        XCTAssertEqual(SpokenLanguage.english.voiceLanguage(deviceCode: "es-MX"), "en-US")
        XCTAssertEqual(SpokenLanguage.english.voiceLanguage(deviceCode: "fr-FR"), "en-US")
    }

    func testReadoutCurrency() {
        XCTAssertTrue(driveFixIsCurrent(paused: false, availability: .on))
        XCTAssertTrue(driveFixIsCurrent(paused: false, availability: .outsideCoverage))
        XCTAssertTrue(driveFixIsCurrent(paused: false, availability: .waitingForLocation))
        XCTAssertFalse(driveFixIsCurrent(paused: false, availability: .gpsLost))
        XCTAssertFalse(driveFixIsCurrent(paused: false, availability: .initialFixUnavailable))
        XCTAssertTrue(driveFixIsCurrent(paused: true, availability: .gpsLost))
    }
}
