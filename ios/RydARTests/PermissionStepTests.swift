import CoreLocation
import UIKit
import XCTest
@testable import RydAR

/// App Review 5.1.1(iv): every RydAR button in front of a system permission request says a neutral "Continue",
/// the system alert follows directly, and a refused location gets a calm note with an Open Settings link.
@MainActor
final class PermissionStepTests: XCTestCase {
    private static let sourceRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RydAR")

    private static let bannedEnglish = try! NSRegularExpression(
        pattern: "\\b(allow|enable|turn on|turn it on|grant|permit|accept)\\b", options: .caseInsensitive)
    private static let bannedSpanish = try! NSRegularExpression(
        pattern: "\\b(permitir|permite|habilitar|habilita|activar|activa|conceder|concede|otorgar|otorga|autorizar|autoriza|aceptar|acepta)\\b",
        options: .caseInsensitive)

    private func catalog() throws -> [String: [String: Any]] {
        let data = try Data(contentsOf: Self.sourceRoot.appendingPathComponent("Localizable.xcstrings"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(json["strings"] as? [String: [String: Any]])
    }

    private func spanish(_ key: String) throws -> String {
        let entry = try XCTUnwrap(try catalog()[key], "Missing catalog key: \(key)")
        let es = try XCTUnwrap((entry["localizations"] as? [String: Any])?["es"] as? [String: Any])
        let unit = try XCTUnwrap(es["stringUnit"] as? [String: Any])
        return try XCTUnwrap(unit["value"] as? String)
    }

    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.sourceRoot.appendingPathComponent(name), encoding: .utf8)
    }

    private func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    // MARK: button titles, English and Spanish

    func testTheButtonInFrontOfAPermissionRequestIsContinue() throws {
        XCTAssertEqual(PermissionStepCopy.buttonKeys.first, "Continue")
        XCTAssertEqual(try spanish("Continue"), "Continuar")
        XCTAssertEqual(PermissionStepCopy.buttonKeys, ["Continue", "Open Settings"])
        XCTAssertEqual(try spanish("Open Settings"), "Abrir Ajustes")
    }

    func testNoPermissionButtonTitleHintOrNoteUsesAllowEnableTurnOnOrGrant() throws {
        let entries = PermissionStepCopy.buttonKeys + PermissionStepCopy.hintKeys
        for key in entries {
            let spanishValue = try spanish(key)
            XCTAssertFalse(matches(Self.bannedEnglish, key), "English wording gates the permission: \(key)")
            XCTAssertFalse(matches(Self.bannedSpanish, spanishValue), "Spanish wording gates the permission: \(spanishValue)")
        }
        for key in PermissionStepCopy.noteKeys {
            XCTAssertFalse(try spanish(key).isEmpty, "No Spanish note for \(key)")
            XCTAssertFalse(key.contains("!"), "A note should stay calm: \(key)")
        }
    }

    func testOldAllowAndTurnOnLocationStringsAreGoneFromTheCatalog() throws {
        let strings = try catalog()
        for key in ["Allow location", "Turn on location in Settings", "Turn on Precise Location"] {
            XCTAssertNil(strings[key], "\(key) is still in the string catalog")
        }
        for (key, entry) in strings {
            let text = key.lowercased()
            guard text.contains("location") || text.contains("permission") else { continue }
            let shortButtonLike = key.count <= 30
            if shortButtonLike {
                XCTAssertFalse(matches(Self.bannedEnglish, key), "A short location string reads like a gate: \(key)")
                if let es = ((entry["localizations"] as? [String: Any])?["es"] as? [String: Any])?["stringUnit"] as? [String: Any],
                   let value = es["value"] as? String {
                    XCTAssertFalse(matches(Self.bannedSpanish, value), "A short Spanish location string reads like a gate: \(value)")
                }
            }
        }
    }

    func testNewPermissionStepStringsAreSpanishAndMarkedForNativeReview() throws {
        let strings = try catalog()
        let newKeys = ["Open Settings", "Continues to your iPhone's location request.", "Your iPhone asks for your permission next."]
            + PermissionStepCopy.noteKeys.filter { $0 != "Location is off. Search or pick a county." }
        for key in newKeys {
            let entry = try XCTUnwrap(strings[key], "Missing \(key)")
            XCTAssertTrue((entry["comment"] as? String ?? "").contains("pending native review"), key)
            XCTAssertFalse(try spanish(key).isEmpty)
        }
    }

    func testNoOwnButtonOnAPermissionScreenSaysAllowEnableTurnOnOrGrant() throws {
        let literal = try NSRegularExpression(pattern: "(Button|Label|Text|accessibilityLabel|accessibilityHint)\\(\\s*(Text\\()?\"([^\"]*)\"")
        for file in ["OnboardingScreen.swift", "HomeScreen.swift", "PermissionStepCopy.swift"] {
            let text = try source(file)
            for match in literal.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let value = (text as NSString).substring(with: match.range(at: 3))
                XCTAssertFalse(matches(Self.bannedEnglish, value), "\(file) has a gating string: \(value)")
            }
        }
        let map = try source("MapScreen.swift")
        XCTAssertFalse(map.contains("Button(\"Allow location\""))
        XCTAssertFalse(map.contains("\"nearbyAllow\""))
    }

    func testEveryLocationRequestButtonUsesTheSharedContinueKey() throws {
        for file in ["OnboardingScreen.swift", "HomeScreen.swift", "MapScreen.swift"] {
            XCTAssertTrue(try source(file).contains("PermissionStepCopy.continueKey"), "\(file) does not use the neutral Continue key")
        }
    }

    // MARK: denied location

    func testADeniedOrRestrictedLocationShowsTheNoteAndNothingElseDoes() {
        XCTAssertTrue(PermissionStepCopy.showsDeniedNote(.denied))
        XCTAssertTrue(PermissionStepCopy.showsDeniedNote(.restricted))
        XCTAssertFalse(PermissionStepCopy.showsDeniedNote(.notDetermined))
        XCTAssertFalse(PermissionStepCopy.showsDeniedNote(.authorizedWhenInUse))
        XCTAssertFalse(PermissionStepCopy.showsDeniedNote(.authorizedAlways))
    }

    func testTheDeniedNoteIsCalmAndPointsToSettingsInBothLanguages() throws {
        let english = "Location is off for RydAR. You can turn it on in Settings whenever you like."
        XCTAssertTrue(PermissionStepCopy.noteKeys.contains(english))
        XCTAssertTrue(english.contains("Settings"))
        XCTAssertFalse(english.contains("!"))
        let spanishNote = try spanish(english)
        XCTAssertTrue(spanishNote.contains("Ajustes"))
        XCTAssertFalse(spanishNote.contains("!"))
        XCTAssertNotNil(URL(string: UIApplication.openSettingsURLString), "Open Settings needs the system Settings URL")
    }

    func testHomeExplainsADeniedLocationAndStillBlocksOnlyTheTrip() {
        let denied = TripReadiness.evaluate(authorization: .denied, accuracy: .fullAccuracy,
                                            latitude: nil, longitude: nil, coverage: nil)
        XCTAssertEqual(denied, .locationOff)
        XCTAssertFalse(denied.canStart)
        XCTAssertTrue(denied.explanation.contains("Settings"))
        XCTAssertTrue(denied.explanation.hasPrefix("Location is off for RydAR"))
        XCTAssertEqual(TripReadiness.needsPermission.explanation, "Trips need your location to find the curves ahead.")
    }

    // MARK: Help map curves is data sharing, not a permission

    func testHelpMapCurvesNeverRequestsAPermissionOrGatesTheApp() throws {
        let text = try source("HelpMapCurvesScreen.swift")
        for forbidden in ["CoreLocation", "CLLocationManager", "Authorization", "requestAccess", "AVFoundation",
                          "openSettingsURLString", "UNUserNotificationCenter"] {
            XCTAssertFalse(text.contains(forbidden), "Help map curves must not touch a system permission: \(forbidden)")
        }
        XCTAssertTrue(text.contains("onAnswer(true)"))
        XCTAssertTrue(text.contains("onAnswer(false)"))
        XCTAssertTrue(text.contains("Text(\"Share\")"))
        XCTAssertTrue(text.contains("Text(\"Not now\")"))
        XCTAssertFalse(text.contains(".disabled("), "Neither answer may be disabled")
        let content = try source("ContentView.swift")
        let closure = try XCTUnwrap(content.range(of: "HelpMapCurvesScreen { share in"))
        let body = String(content[closure.upperBound...].prefix(160))
        XCTAssertTrue(body.contains("UploadConsent.answer(share: share)"))
        XCTAssertFalse(body.contains("requestLocation") || body.contains("Authorization"))
    }

    func testNotNowContinuesIntoTheAppWithNothingBlockedAndShareChainsNoSystemPrompt() throws {
        for share in [true, false] {
            let name = "rydar.permission.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
            defaults.removePersistentDomain(forName: name)
            UploadConsent.migrate(defaults)
            UploadConsent.beginFirstAsk(defaults)
            XCTAssertEqual(UploadConsent.pendingAsk(onboarded: true, firstAskPending: true, reconsentPending: false, teenLockOn: false), .firstRun)
            UploadConsent.answer(share: share, defaults)
            XCTAssertNil(UploadConsent.pendingAsk(onboarded: true, firstAskPending: defaults.bool(forKey: UploadConsent.firstAskPendingKey),
                                                  reconsentPending: false, teenLockOn: false),
                         "Either answer ends the step and the app opens")
            XCTAssertEqual(defaults.bool(forKey: UploadConsent.optInKey), share)
        }
        XCTAssertEqual(try spanish("Not now"), "Ahora no")
        XCTAssertEqual(try spanish("Share"), "Compartir")
    }
}
