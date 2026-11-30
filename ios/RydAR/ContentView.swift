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
        .tint(RydarTheme.accent)
        .uiTestOverlay()
        .preferredColorScheme(AppearancePreference(rawValue: appearance)?.scheme)
        .alert("Sharing is your choice", isPresented: Binding(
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
        .sheet(isPresented: $showDriverGate) {
            DriverGateScreen { mode in
                trip.start(mode: mode, uploadOptIn: uploadOptIn)
                showDriverGate = false
                if trip.drive.gpsStatus != "Trip did not start" {
                    phase = .drive
                }
            }
            .tint(RydarTheme.accent)
        }
    }
}

private enum ScreenPhase { case home, drive, debrief }

