import Foundation

// Stand-ins for the app types that live in UIKit-only files. Nothing here changes the logic under
// test: TripEngine only calls these to start sound, haptics and the Lock Screen card.

protocol PromptPlaying: AnyObject {
    func speakWarning(_ line: String) throws
    func playCurveTap()
    func holdForTrip()
    func prepareHaptics()
    func releaseAfterTrip()
}

extension PromptPlaying {
    func playCurveTap() {}
    func holdForTrip() {}
    func prepareHaptics() {}
    func releaseAfterTrip() {}
}

final class SpeechPrompt: PromptPlaying {
    func speakWarning(_ line: String) throws {}
}

enum DriveLiveActivity {
    static func begin(speaks: Bool) {}
    static func end() {}
}

struct TripScreenDebrief {
    init() {}
}

enum LiveTripDebrief {
    static func make(tripID: String, log: PassLog, curves: any CurveStore) throws -> TripScreenDebrief {
        TripScreenDebrief()
    }
}

func localizedText(_ key: String) -> String { key }

extension String {
    init(localized key: String) { self = key }
}

/// ios/RydAR/UITestSupport.swift needs SwiftUI. The engine only calls these, and the replay never speaks.
enum UITestHook {
    static func spoken(_ line: String, update: TripUpdate) {}
    static func notice(_ line: String) {}
    static func handled(_ update: TripUpdate, curve: Curve?) {}
    static func completed(_ fix: LocationFix) -> LocationFix { fix }
}
