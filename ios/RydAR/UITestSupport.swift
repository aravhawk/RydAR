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
///   rydar.uiTestSeed           "onboarded" marks onboarding and the tire question as answered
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
        if defaults.bool(forKey: "rydar.uiTestReset") {
            if let identifier = Bundle.main.bundleIdentifier {
                defaults.removePersistentDomain(forName: identifier)
            }
            if let store = StatePackStore.shared {
                for entry in store.installed() { try? store.remove(entry.code) }
            }
        }
        if defaults.string(forKey: "rydar.uiTestSeed") == "onboarded" {
            defaults.set(true, forKey: "rydar.onboardingComplete")
            TreadStore.save(.unsure)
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

    private func round(_ value: Double?, _ places: Double = 100_000) -> Any {
        guard let value, value.isFinite else { return NSNull() }
        return (value * places).rounded() / places
    }

    func noteHandled(_ update: TripUpdate, curve: Curve?) {
        fixes += 1
        last = [
            "fix": fixes,
            "t": round(Date().timeIntervalSince(started), 1000),
            "lat": round(update.latitude),
            "lon": round(update.longitude),
            "mph": round(update.measuredSpeedMPH, 10),
            "gps": update.gpsStatus,
            "curve": update.matchedCurveID ?? NSNull(),
            "distanceM": round(update.distanceMeters, 10),
            "advisory": update.advisoryNotice ?? NSNull(),
        ]
        post(last.merging(["type": "fix"]) { $1 })
        publish()
    }

    func noteSpoken(_ line: String, update: TripUpdate) {
        var event = last
        event["fix"] = fixes
        event["type"] = "curve"
        event["line"] = line
        event["lat"] = round(update.latitude)
        event["lon"] = round(update.longitude)
        event["mph"] = round(update.measuredSpeedMPH, 10)
        event["curve"] = update.matchedCurveID ?? NSNull()
        event["distanceM"] = round(update.distanceMeters, 10)
        event["promptMph"] = round(update.promptSpeedMPH, 10)
        event["t"] = round(Date().timeIntervalSince(started), 1000)
        append(event)
        guard pendingInterrupt else { return }
        pendingInterrupt = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { UITestSupport.inject("interruptBegan") }
    }

    func noteNotice(_ line: String) {
        append(["type": "notice", "line": line, "t": round(Date().timeIntervalSince(started), 1000)])
    }

    func noteInjected(_ name: String) {
        append(["type": "inject", "name": name, "t": round(Date().timeIntervalSince(started), 1000)])
    }

    private func append(_ event: [String: Any]) {
        events.append(event)
        post(event)
        publish()
    }

    private func publish() {
        let body: [String: Any] = ["fixes": fixes, "last": last, "events": Array(events.suffix(12)), "eventCount": events.count]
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
