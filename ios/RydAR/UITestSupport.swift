import AVFoundation
import Foundation
import SwiftUI

/// Hooks for the simulator UI tests (ios/RydARUITests, tools/ci). The real code is inside `#if DEBUG` and
/// does nothing unless the launch arguments say so, so a Release build holds only the three empty
/// functions and one modifier that returns the view unchanged.
///
/// Launch arguments (all read from UserDefaults, so `-rydar.uiTest YES` works):
///   rydar.uiTest               switches the hooks on
///   rydar.uiTestReset          clears this app's defaults and installed state packs before anything reads them
///   rydar.uiTestSeed           "onboarded" marks onboarding and the tire question as answered. "helpMapCurves" does that and
///                              leaves the Help map curves step to answer, "reconsent" leaves the upgraded-install prompt to
///                              answer, and "helpMapCurvesTeenLock" is the first one with the teen lock set (passcode 2468)
///   rydar.uiTestAgent          http://127.0.0.1:PORT of tools/ci/sim_host_agent.py; each fix and warning is posted there
///   rydar.uiTestInterruptOnWarning   posts an audio interruption 0.4 s after the next spoken warning
enum UITestHook {
    /// A curve warning the engine is about to speak, with the fix that triggered it.
    static func spoken(_ line: String, update: TripUpdate) {
        #if DEBUG
        UITestProbe.shared.noteSpoken(line, update: update)
        #endif
    }

    /// A notice (signal lost, outside coverage) the engine is about to speak.
    static func notice(_ line: String) {
        #if DEBUG
        UITestProbe.shared.noteNotice(line)
        #endif
    }

    /// The simulator's GPX playback reports speed but no course and no speed accuracy, which the engine reads as
    /// "Direction unknown". A real phone supplies both, so the UI tests fill them in from consecutive fixes.
    static func completed(_ fix: LocationFix) -> LocationFix {
        #if DEBUG
        return UITestProbe.shared.complete(fix)
        #else
        return fix
        #endif
    }

    /// A line for the CI log when something outside the engine fails quietly, such as a state pack manifest fetch.
    static func diagnostic(_ text: String) {
        #if DEBUG
        UITestProbe.shared.noteDiagnostic(text)
        #endif
    }

    /// Every fix the engine handled during a trip.
    static func handled(_ update: TripUpdate, curve: Curve?) {
        #if DEBUG
        UITestProbe.shared.noteHandled(update, curve: curve)
        #endif
    }
}

extension View {
    /// Adds the probe element and the audio-injection buttons when the UI tests ask for them.
    @ViewBuilder
    func uiTestOverlay() -> some View {
        #if DEBUG
        if UITestSupport.isOn {
            overlay(alignment: .bottomLeading) { UITestOverlayView() }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if DEBUG
enum UITestSupport {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "rydar.uiTest") }
    static var agentURL: URL? { UserDefaults.standard.string(forKey: "rydar.uiTestAgent").flatMap { URL(string: $0) } }

    /// Runs first in the app's init, before any screen reads a default.
    static func configure() {
        guard isOn else { return }
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        for key in ["rydar.multiStateCoverage", "rydar.offlineUS", "rydar.dashEnabled"] {
            if let text = arguments[key] as? String {
                arguments[key] = ["YES", "TRUE", "1"].contains(text.uppercased())
            }
        }
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        if defaults.bool(forKey: "rydar.uiTestReset") {
            if let identifier = Bundle.main.bundleIdentifier {
                defaults.removePersistentDomain(forName: identifier)
            }
            if let store = StatePackStore.shared {
                for entry in store.installed() { try? store.remove(entry.code) }
            }
        }
        let seed = defaults.string(forKey: "rydar.uiTestSeed")
        if let seed, ["onboarded", "helpMapCurves", "reconsent", "helpMapCurvesTeenLock"].contains(seed) {
            defaults.set(true, forKey: "rydar.onboardingComplete")
            TreadStore.save(.unsure)
        }
        if seed == "helpMapCurves" || seed == "helpMapCurvesTeenLock" {
            UploadConsent.beginFirstAsk(defaults)
        }
        if seed == "reconsent" {
            defaults.set(true, forKey: UploadConsent.reconsentPendingKey)
        }
        if seed == "helpMapCurvesTeenLock" {
            try? TeenLock(defaults: defaults).setPasscode("2468")
        }
    }

    static func inject(_ name: String) {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        UITestProbe.shared.noteInjected(name)
        switch name {
        case "interruptBegan":
            center.post(name: AVAudioSession.interruptionNotification, object: session,
                        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        case "interruptEnded":
            center.post(name: AVAudioSession.interruptionNotification, object: session, userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue,
            ])
        case "routeLost":
            center.post(name: AVAudioSession.routeChangeNotification, object: session, userInfo: [
                AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.noSuitableRouteForCategory.rawValue,
            ])
        case "audioUnavailable":
            AudioNotice.post(line: "Slow to 11 mph for the curve ahead.", reason: "Audio unavailable.")
        default:
            break
        }
    }
}

/// What the engine did, readable from outside the process. The summary string is the accessibility value of
/// the `uiTestProbe` element. With an agent URL each record is also posted as one JSON line.
final class UITestProbe: ObservableObject {
    static let shared = UITestProbe()

    @Published private(set) var summary = "{\"fixes\":0,\"events\":[]}"
    private var fixes = 0
    private var events: [[String: Any]] = []
    private var last: [String: Any] = [:]
    private var pendingInterrupt = UserDefaults.standard.bool(forKey: "rydar.uiTestInterruptOnWarning")
    private let started = Date()

    private func rounded(_ value: Double?, _ scale: Double = 100_000) -> Any {
        guard let value, value.isFinite else { return NSNull() }
        return (value * scale).rounded() / scale
    }

    private func elapsed() -> Double {
        (Date().timeIntervalSince(started) * 1000).rounded() / 1000
    }

    private var previousFix: (latitude: Double, longitude: Double)?
    private var lastBearing = -1.0
    private var rawCourse = -1.0
    private var rawSpeedAccuracy = -1.0

    func complete(_ fix: LocationFix) -> LocationFix {
        guard UITestSupport.isOn else { return fix }
        rawCourse = fix.courseDegrees
        rawSpeedAccuracy = fix.speedAccuracyMps
        var out = fix
        if let previous = previousFix {
            let dLat = fix.latitude - previous.latitude
            let dLon = (fix.longitude - previous.longitude) * cos(fix.latitude * .pi / 180)
            if dLat != 0 || dLon != 0 {
                var degrees = atan2(dLon, dLat) * 180 / .pi
                if degrees < 0 { degrees += 360 }
                lastBearing = degrees
            }
        }
        previousFix = (fix.latitude, fix.longitude)
        if (out.courseDegrees < 0 || out.courseDegrees > 360), lastBearing >= 0 {
            out.courseDegrees = lastBearing
        }
        if out.speedAccuracyMps < 0 { out.speedAccuracyMps = 1 }
        return out
    }

    func noteHandled(_ update: TripUpdate, curve: Curve?) {
        fixes += 1
        var record: [String: Any] = [:]
        record["fix"] = fixes
        record["rawCourse"] = rounded(rawCourse, 10)
        record["rawSpeedAccuracy"] = rounded(rawSpeedAccuracy, 10)
        record["t"] = elapsed()
        record["lat"] = rounded(update.latitude)
        record["lon"] = rounded(update.longitude)
        record["mph"] = rounded(update.measuredSpeedMPH, 10)
        record["gps"] = update.gpsStatus
        record["curve"] = update.matchedCurveID ?? NSNull()
        record["distanceM"] = rounded(update.distanceMeters, 10)
        record["advisory"] = update.advisoryNotice ?? NSNull()
        last = record
        var posted = record
        posted["type"] = "fix"
        post(posted)
        publish()
    }

    func noteSpoken(_ line: String, update: TripUpdate) {
        var event: [String: Any] = [:]
        event["type"] = "curve"
        event["fix"] = fixes
        event["line"] = line
        event["lat"] = rounded(update.latitude)
        event["lon"] = rounded(update.longitude)
        event["mph"] = rounded(update.measuredSpeedMPH, 10)
        event["curve"] = update.matchedCurveID ?? NSNull()
        event["distanceM"] = rounded(update.distanceMeters, 10)
        event["promptMph"] = rounded(update.promptSpeedMPH, 10)
        event["t"] = elapsed()
        append(event)
        guard pendingInterrupt else { return }
        pendingInterrupt = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { UITestSupport.inject("interruptBegan") }
    }

    func noteNotice(_ line: String) {
        var event: [String: Any] = [:]
        event["type"] = "notice"
        event["line"] = line
        event["t"] = elapsed()
        append(event)
    }

    func noteDiagnostic(_ text: String) {
        guard UITestSupport.isOn else { return }
        var event: [String: Any] = [:]
        event["type"] = "diagnostic"
        event["line"] = text
        event["t"] = elapsed()
        append(event)
    }

    func noteInjected(_ name: String) {
        var event: [String: Any] = [:]
        event["type"] = "inject"
        event["name"] = name
        event["t"] = elapsed()
        append(event)
    }

    private func append(_ event: [String: Any]) {
        events.append(event)
        post(event)
        publish()
    }

    private func publish() {
        var body: [String: Any] = [:]
        body["fixes"] = fixes
        body["last"] = last
        body["events"] = Array(events.suffix(12))
        body["eventCount"] = events.count
        guard let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async { self.summary = text }
    }

    private func post(_ record: [String: Any]) {
        guard let base = UITestSupport.agentURL,
              let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
        var request = URLRequest(url: base.appendingPathComponent("event"))
        request.httpMethod = "POST"
        request.httpBody = data
        URLSession.shared.dataTask(with: request).resume()
    }
}

struct UITestOverlayView: View {
    @ObservedObject private var probe = UITestProbe.shared

    var body: some View {
        HStack(spacing: 2) {
            Rectangle()
                .fill(Color.black.opacity(0.02))
                .frame(width: 6, height: 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("uiTestProbe")
                .accessibilityValue(probe.summary)
                .accessibilityIdentifier("uiTestProbe")
            ForEach(["interruptBegan", "interruptEnded", "routeLost", "audioUnavailable"], id: \.self) { name in
                Button { UITestSupport.inject(name) } label: {
                    Rectangle().fill(Color.black.opacity(0.02)).frame(width: 14, height: 6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityIdentifier("uiTest-\(name)")
            }
        }
        .padding(.leading, 1)
        .padding(.bottom, 1)
    }
}
#endif
