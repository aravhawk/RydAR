import AVFoundation
import Foundation

/// Audio session handling for spoken alerts (gaps E6 and C1).
///
/// The session is reached through `AudioSessionControlling` so tests can fail it, interrupt it and
/// change its route without a phone call. The category, mode and option sets stay in SpeechPrompt.

protocol AudioSessionControlling: AnyObject {
    func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws
    func allowHapticsAndSystemSoundsDuringRecording() throws
    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws
    /// 0 to 1. Spoken alerts follow it.
    var outputVolume: Float { get }
    var outputPorts: [AVAudioSession.Port] { get }
}

final class SystemAudioSession: AudioSessionControlling {
    private var session: AVAudioSession { AVAudioSession.sharedInstance() }

    func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws {
        try session.setCategory(category, mode: mode, options: options)
    }

    func allowHapticsAndSystemSoundsDuringRecording() throws {
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
    }

    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
        try session.setActive(active, options: options)
    }

    var outputVolume: Float { session.outputVolume }
    var outputPorts: [AVAudioSession.Port] { session.currentRoute.outputs.map(\.portType) }
}

enum AudioRouteChangeReason: Equatable {
    case newDeviceAvailable
    case oldDeviceUnavailable
    case categoryChange
    case override
    case wakeFromSleep
    case noSuitableRouteForCategory
    case routeConfigurationChange
    case unknown

    init(_ reason: AVAudioSession.RouteChangeReason) {
        switch reason {
        case .newDeviceAvailable: self = .newDeviceAvailable
        case .oldDeviceUnavailable: self = .oldDeviceUnavailable
        case .categoryChange: self = .categoryChange
        case .override: self = .override
        case .wakeFromSleep: self = .wakeFromSleep
        case .noSuitableRouteForCategory: self = .noSuitableRouteForCategory
        case .routeConfigurationChange: self = .routeConfigurationChange
        default: self = .unknown
        }
    }
}

enum AudioSessionEvent: Equatable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    case routeChanged(AudioRouteChangeReason)

    /// Reads an `AVAudioSession.interruptionNotification` or `routeChangeNotification`.
    init?(_ notification: Notification) {
        let info = notification.userInfo ?? [:]
        switch notification.name {
        case AVAudioSession.interruptionNotification:
            guard let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return nil }
            switch type {
            case .began:
                self = .interruptionBegan
            case .ended:
                let options = (info[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
                self = .interruptionEnded(shouldResume: options.contains(.shouldResume))
            @unknown default:
                return nil
            }
        case AVAudioSession.routeChangeNotification:
            guard let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return nil }
            self = .routeChanged(AudioRouteChangeReason(reason))
        default:
            return nil
        }
    }
}

/// What to do after an interruption or a route change.
struct AudioRecovery: Equatable {
    /// Put the category and options back and activate the session again.
    var reactivate = false
    /// An alert may have been cut off or cannot reach the rider. Fall back to haptic and the screen.
    var alertLost = false

    static func after(_ event: AudioSessionEvent, holding: Bool, speaking: Bool) -> AudioRecovery {
        guard holding else { return AudioRecovery() }
        switch event {
        case .interruptionBegan:
            return AudioRecovery(reactivate: false, alertLost: speaking)
        case .interruptionEnded:
            // A call or Siri ended. The session is ours to take back whether or not the system asks to resume.
            return AudioRecovery(reactivate: true, alertLost: false)
        case .routeChanged(let reason):
            switch reason {
            case .noSuitableRouteForCategory:
                return AudioRecovery(reactivate: true, alertLost: speaking)
            case .newDeviceAvailable, .oldDeviceUnavailable, .categoryChange, .override,
                 .routeConfigurationChange, .wakeFromSleep:
                return AudioRecovery(reactivate: true, alertLost: false)
            case .unknown:
                return AudioRecovery()
            }
        }
    }
}

/// Where the alert is heard. Car-stereo, Bluetooth and AirPlay routes use the same playback session as the speaker.
enum AudioRouteKind: Equatable {
    case builtIn
    case headphones
    case bluetooth
    case carAudio
    case airPlay

    static func kind(of ports: [AVAudioSession.Port]) -> AudioRouteKind {
        if ports.contains(.carAudio) { return .carAudio }
        if ports.contains(where: { [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0) }) { return .bluetooth }
        if ports.contains(.airPlay) { return .airPlay }
        if ports.contains(where: { [.headphones, .usbAudio, .lineOut].contains($0) }) { return .headphones }
        return .builtIn
    }
}

/// Wraps the session with the retry the alert needs. `sleep` is injected so tests do not wait.
final class AlertAudioSession {
    static let attempts = 3
    static let retryDelays: [TimeInterval] = [0.4, 0.8]
    /// Alerts follow media volume. Below this a rider on the speaker may not hear one.
    static let quietVolume: Float = 0.15

    private let session: any AudioSessionControlling
    private let sleep: (TimeInterval) -> Void

    init(session: any AudioSessionControlling = SystemAudioSession(), sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        self.session = session
        self.sleep = sleep
    }

    /// Sets the category for an alert or for the quiet time between alerts and activates the session.
    /// Tries `attempts` times, because a call or another app can hold the session for a moment.
    @discardableResult
    func activate(alert: Bool) -> Bool {
        for attempt in 0..<Self.attempts {
            do {
                try session.setCategory(
                    SpeechPrompt.category,
                    mode: SpeechPrompt.mode,
                    options: alert ? SpeechPrompt.options : SpeechPrompt.idleOptions
                )
                try session.allowHapticsAndSystemSoundsDuringRecording()
                try session.setActive(true, options: [])
                return true
            } catch {
                if attempt < Self.retryDelays.count { sleep(Self.retryDelays[attempt]) }
            }
        }
        return false
    }

    func deactivate() {
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
    }

    var route: AudioRouteKind { AudioRouteKind.kind(of: session.outputPorts) }

    /// A short notice when the alert would be hard to hear. Nil on an external route (car, Bluetooth, AirPlay).
    func volumeNotice() -> String? {
        guard session.outputVolume < Self.quietVolume else { return nil }
        switch route {
        case .builtIn, .headphones:
            return String(localized: "Phone volume is low. Spoken warnings may be hard to hear.")
        case .bluetooth, .carAudio, .airPlay:
            return nil
        }
    }
}

extension Notification.Name {
    /// Posted when a spoken alert could not be played or may have been cut off. userInfo: `rydarAlertLine` (String?), `rydarAudioReason` (String).
    static let rydarAudioUnavailable = Notification.Name("rydar.audioUnavailable")
}

enum AudioNotice {
    static let lineKey = "rydarAlertLine"
    static let reasonKey = "rydarAudioReason"

    /// Banner text for the drive screen. Includes the warning itself so a driver who looks can still read it.
    static func banner(line: String?, reason: String) -> String {
        guard let line, !line.isEmpty else { return reason }
        return "\(reason) \(line)"
    }

    static func post(line: String?, reason: String, center: NotificationCenter = .default) {
        var info: [AnyHashable: Any] = [reasonKey: reason]
        if let line { info[lineKey] = line }
        center.post(name: .rydarAudioUnavailable, object: nil, userInfo: info)
    }
}
