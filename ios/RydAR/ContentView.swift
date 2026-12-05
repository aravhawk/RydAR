import SwiftUI

@MainActor
struct ContentView: View {
    private let store: any CurveStore
    @StateObject private var trip: TripScreenBridge
    @AppStorage("rydar.onboardingComplete") private var onboarded = false
    @AppStorage("rydar.appearance") private var appearance = AppearancePreference.system.rawValue
    @AppStorage(UploadConsent.optInKey) private var uploadOptIn = false
    @AppStorage(UploadConsent.reconsentPendingKey) private var reconsentPending = false
    @AppStorage(TreadStore.choiceKey) private var treadRaw = ""
    @State private var phase = ScreenPhase.home
    @State private var showDriverGate = false

    init(store: any CurveStore, trip: TripScreenBridge) {
        self.store = store
        _trip = StateObject(wrappedValue: trip)
    }

    var body: some View {
        NavigationStack {
            if !onboarded {
                OnboardingScreen { onboarded = true }
            } else if treadRaw.isEmpty && phase == .home {
                TreadCheckScreen { }
            } else {
                switch phase {
                case .home:
                    HomeScreen(store: store,
                               onStart: { showDriverGate = true }, trip: trip)
                case .drive:
                    DriveScreen(trip: trip) {
                        trip.finish()
                        phase = .debrief
                    }
                case .debrief:
                    DebriefScreen(trip: trip) { phase = .home }
                }
            }
        }
        .modifier(ProbeTint())
        .modifier(ProbeOverlay())
        .modifier(ProbeScheme(raw: appearance))
        .modifier(ProbeAlert(onboarded: onboarded, reconsentPending: reconsentPending, trip: trip))
        .modifier(ProbeSheet(isPresented: $showDriverGate, trip: trip, uploadOptIn: uploadOptIn, phase: $phase))
    }
}

enum Probe {
    static func off(_ name: String) -> Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "rydar.exp." + name)
        #else
        false
        #endif
    }
}

private struct ProbeTint: ViewModifier {
    func body(content: Content) -> some View {
        if Probe.off("noTint") { content } else { content.tint(RydarTheme.accent) }
    }
}

private struct ProbeOverlay: ViewModifier {
    func body(content: Content) -> some View {
        if Probe.off("noOverlay") { content } else { content.uiTestOverlay() }
    }
}

private struct ProbeScheme: ViewModifier {
    var raw: String
    func body(content: Content) -> some View {
        if Probe.off("noScheme") { content } else { content.preferredColorScheme(AppearancePreference(rawValue: raw)?.scheme) }
    }
}

private struct ProbeAlert: ViewModifier {
    var onboarded: Bool
    var reconsentPending: Bool
    var trip: TripScreenBridge
    func body(content: Content) -> some View {
        if Probe.off("noAlert") { content } else {
            content.alert("Sharing is your choice", isPresented: Binding(
                get: { onboarded && reconsentPending },
                set: { _ in }
            )) {
                Button("Keep sharing off", role: .cancel) {
                    UploadConsent.answerReconsent(share: false)
                    trip.onUploadPreference?(false)
                }
                Button("Turn sharing on") {
                    UploadConsent.answerReconsent(share: true)
                    trip.onUploadPreference?(true)
                }
            } message: {
                Text("Earlier versions of RydAR had sharing anonymous curve data turned on for you. It is now off until you choose. Trips in teen driver mode are never shared. You can change this anytime in Settings.")
            }
        }
    }
}

private struct ProbeSheet: ViewModifier {
    @Binding var isPresented: Bool
    var trip: TripScreenBridge
    var uploadOptIn: Bool
    @Binding var phase: ScreenPhase
    func body(content: Content) -> some View {
        if Probe.off("noSheet") { content } else {
            content.sheet(isPresented: $isPresented) {
                DriverGateScreen { mode in
                    trip.start(mode: mode, uploadOptIn: uploadOptIn)
                    isPresented = false
                    if trip.drive.gpsStatus != "Trip did not start" {
                        phase = .drive
                    }
                }
                .tint(RydarTheme.accent)
            }
        }
    }
}

fileprivate enum ScreenPhase { case home, drive, debrief }

