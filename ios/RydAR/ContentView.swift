import SwiftUI

@MainActor
struct ContentView: View {
    private let store: any CurveStore
    @StateObject private var trip: TripScreenBridge
    @AppStorage("rydar.onboardingComplete") private var onboarded = false
    @AppStorage("rydar.appearance") private var appearance = AppearancePreference.system.rawValue
    @AppStorage(UploadConsent.optInKey) private var uploadOptIn = false
    @AppStorage(UploadConsent.reconsentPendingKey) private var reconsentPending = false
    @AppStorage(UploadConsent.firstAskPendingKey) private var firstAskPending = false
    @AppStorage(TreadStore.choiceKey) private var treadRaw = ""
    @State private var phase = ScreenPhase.home
    @State private var showDriverGate = false

    /// The Help map curves step, for a new install after setup and once for an upgraded v1 install.
    private var sharingAsk: UploadConsent.Ask? {
        UploadConsent.pendingAsk(onboarded: onboarded, firstAskPending: firstAskPending,
                                 reconsentPending: reconsentPending, teenLockOn: TeenLock().isOn)
    }

    init(store: any CurveStore, trip: TripScreenBridge) {
        self.store = store
        _trip = StateObject(wrappedValue: trip)
    }

    var body: some View {
        NavigationStack {
            if !onboarded {
                OnboardingScreen {
                    UploadConsent.beginFirstAsk()
                    onboarded = true
                }
            } else if sharingAsk != nil {
                HelpMapCurvesScreen { share in
                    UploadConsent.answer(share: share)
                    trip.onUploadPreference?(share)
                }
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
                    if let recap = trip.recap {
                        TripRecapScreen(recap: recap) { trip.recap = nil }
                    } else {
                        DebriefScreen(trip: trip) { phase = .home }
                    }
                }
            }
        }
        .tint(RydarTheme.accent)
        .uiTestOverlay()
        .checkDeclaredAge(canPresent: phase == .home && !showDriverGate)
        .preferredColorScheme(AppearancePreference(rawValue: appearance)?.scheme)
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

