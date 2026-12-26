import Foundation
import UIKit

/// How a warning reaches the driver. The trip engine decides IF and WHEN a warning fires.
/// This only chooses the delivery channels, and it never leaves a warning with none.
enum WarningStyle: String, CaseIterable, Identifiable {
    case speechAndHaptic
    case hapticOnly
    case visualOnly
    case all

    static let key = "rydar.warningStyle"
    static let standard = WarningStyle.speechAndHaptic

    var id: String { rawValue }

    static func stored(_ defaults: UserDefaults = .standard) -> WarningStyle {
        defaults.string(forKey: key).flatMap(WarningStyle.init(rawValue:)) ?? .standard
    }

    static var current: WarningStyle { stored() }

    var title: String {
        switch self {
        case .speechAndHaptic: return String(localized: "Voice and vibration")
        case .hapticOnly: return String(localized: "Vibration only")
        case .visualOnly: return String(localized: "Screen only")
        case .all: return String(localized: "Voice, vibration, and screen")
        }
    }

    var detail: String {
        switch self {
        case .speechAndHaptic:
            return String(localized: "Two vibrations, then a spoken warning. This is the standard.")
        case .hapticOnly:
            return String(localized: "Two vibrations and a banner, no voice. For a loud cabin or a helmet.")
        case .visualOnly:
            return String(localized: "A banner on the drive screen, no voice. With the screen off, or in another app, it vibrates instead.")
        case .all:
            return String(localized: "Voice, vibration, and the banner together.")
        }
    }
}

/// The channels one warning uses.
struct WarningDelivery: Equatable {
    var speech: Bool
    var haptic: Bool
    /// The banner is drawn on the drive screen. It counts as a channel only while that screen can be seen.
    var banner: Bool
}

struct WarningEnvironment: Equatable {
    /// An adult trip with RydAR on screen. Teen trips have no screen, and another app in front hides it.
    var screenVisible: Bool
    /// A phone can vibrate. Other devices cannot.
    var hapticAvailable: Bool
}

enum WarningDeliveryPlan {
    /// The one place a style turns into channels. A style may remove speech or vibration, never the last channel.
    /// Standard and "all" always keep voice and vibration, so no style is quieter than a channel it replaces.
    static func channels(style: WarningStyle, environment: WarningEnvironment) -> WarningDelivery {
        var speech = style == .speechAndHaptic || style == .all
        var haptic = style != .visualOnly
        let banner = environment.screenVisible
        if style == .visualOnly && !environment.screenVisible {
            haptic = true
        }
        if !environment.hapticAvailable {
            haptic = false
            if style == .hapticOnly { speech = true }
        }
        if !speech && !haptic && !banner {
            speech = true
        }
        return WarningDelivery(speech: speech, haptic: haptic, banner: banner)
    }

    /// True when the driver gets the warning through something they can perceive.
    static func reaches(_ delivery: WarningDelivery) -> Bool {
        delivery.speech || delivery.haptic || delivery.banner
    }
}

/// One warning the drive screen shows as a banner.
struct WarningAlert: Equatable, Identifiable {
    var id = UUID()
    var line: String
    var delivery: WarningDelivery
}

/// Spoken warnings already reach the driver as audio, so VoiceOver stays quiet then.
/// With the voice off, VoiceOver (or a braille display) carries the line instead.
func voiceOverAnnouncement(for alert: WarningAlert, voiceOverRunning: Bool) -> String? {
    guard voiceOverRunning, !alert.delivery.speech else { return nil }
    return alert.line
}

/// Carries the banner from the delivery layer to the drive screen.
final class WarningAlertRelay {
    static let shared = WarningAlertRelay()
    /// A teen trip has no screen to show a banner on.
    var audioOnlyTrip = false
    var handler: ((WarningAlert) -> Void)?

    func post(_ alert: WarningAlert) {
        handler?(alert)
    }
}

/// Wraps the real prompt player. The engine's decision to warn is untouched: every
/// playCurveTap and speakWarning it makes reaches at least one channel.
final class StyledPrompt: PromptPlaying {
    private let inner: any PromptPlaying
    private let style: () -> WarningStyle
    private let environment: () -> WarningEnvironment
    private let relay: WarningAlertRelay
    // The engine sends the tap and line separately. Only the main queue reads or writes this.
    private var tappedForWarning = false

    init(
        inner: any PromptPlaying,
        style: @escaping () -> WarningStyle = { WarningStyle.current },
        environment: @escaping () -> WarningEnvironment = StyledPrompt.liveEnvironment,
        relay: WarningAlertRelay = .shared
    ) {
        self.inner = inner
        self.style = style
        self.environment = environment
        self.relay = relay
    }

    static func liveEnvironment() -> WarningEnvironment {
        let active = UIApplication.shared.applicationState == .active
        return WarningEnvironment(
            screenVisible: active && !WarningAlertRelay.shared.audioOnlyTrip,
            hapticAvailable: UIDevice.current.userInterfaceIdiom == .phone
        )
    }

    private func plan() -> WarningDelivery {
        WarningDeliveryPlan.channels(style: style(), environment: environment())
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func playCurveTap() {
        onMain { [self] in
            tappedForWarning = plan().haptic
            if tappedForWarning { inner.playCurveTap() }
        }
    }

    func speakWarning(_ line: String) throws {
        onMain { [self] in
            let delivery = plan()
            // A screen-only warning can lose its banner after the tap was skipped.
            if delivery.haptic && !tappedForWarning { inner.playCurveTap() }
            tappedForWarning = false
            relay.post(WarningAlert(line: line, delivery: delivery))
            if delivery.speech { try? inner.speakWarning(line) }
        }
    }

    func holdForTrip() { inner.holdForTrip() }
    func prepareHaptics() { inner.prepareHaptics() }
    func releaseAfterTrip() { inner.releaseAfterTrip() }
}
