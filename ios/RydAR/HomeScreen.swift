import SwiftUI
import UIKit

struct HomeScreen: View {
    let store: any CurveStore
    var onStart: () -> Void
    @ObservedObject var trip: TripScreenBridge
    @AppStorage("rydar.dashEnabled") private var dashEnabled = true
    @AppStorage(TreadStore.choiceKey) private var treadRaw = ""
    @StateObject private var readiness = TripReadinessMonitor()
    @StateObject private var statePacks = StatePackController()
    /// Drive Ready: low media volume on the iPhone speaker or wired headphones. Parked Home only; read-only.
    /// The audio-session reads run off the main thread, so they are not on the launch path to the first frame.
    @StateObject private var parkedVolume = ParkedVolumeMonitor(readQueue: DispatchQueue(label: "rydar.parked-volume", qos: .userInitiated))
    @Environment(\.scenePhase) private var scenePhase

    private var tread: TreadChoice? { TreadChoice(rawValue: treadRaw) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Parked.")
                        .font(.largeTitle.bold())
                    Text(LocalizedStringKey(dashEnabled ? "Camera check is on." : "Camera check is off."))
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("cameraStatus")
                    Text(LocalizedStringKey(dashEnabled
                         ? "Mount the phone with the camera facing the road, or turn it off."
                         : "Turn it on only with the phone mounted and the camera facing the road."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    NavigationLink("Check the mount") { MountGuideScreen() }
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("checkMount")
                    if !trip.timingNote.isEmpty {
                        Text(trip.timingNote)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("timingNote")
                    }
                    if !readiness.readiness.explanation.isEmpty {
                        Text(readiness.readiness.explanation)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(readiness.readiness == .outsideArkansas ? Color.primary : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("tripReadiness")
                    }
                    if trip.drive.gpsStatus == "Trip did not start" {
                        // Set by LiveTripSession when beginTrip throws; Start trip stays available to retry.
                        Text(localizedText(trip.drive.gpsStatus))
                            .font(.subheadline.weight(.semibold))
                            .accessibilityIdentifier("tripStartFailed")
                    }
                    ReadyLowVolumeNote(monitor: parkedVolume)
                    if MultiStateFlag.isEnabled(), !OfflineUSFlag.isActive(), readiness.readiness == .outsideArkansas {
                        StatePackPrompt(controller: statePacks, coordinate: readiness.coordinate)
                    }
                    if tread?.replaceBeforeDriving == true {
                        Text("Replace your tires before driving.")
                            .font(.headline)
                    } else if tread == .low {
                        Text("Low tread. Speed advice is lower.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                BriefReadyCard(trip: trip)

                RydarGlassGroup(spacing: 12) {
                    VStack(spacing: 12) {
                        tripAction

                        if CurveBriefFlag.isEnabled() {
                            NavigationLink {
                                CurveBriefScreen(store: store, trip: trip)
                            } label: {
                                Label(String(localized: "Curve Brief"), systemImage: "list.bullet.clipboard")
                                    .frame(maxWidth: .infinity)
                            }
                            .rydarGlassAction()
                            .navigationLinkIndicatorVisibility(.hidden)
                            .accessibilityIdentifier("openCurveBrief")
                        }

                        NavigationLink {
                            MapScreen(store: store)
                        } label: {
                            Label("Map", systemImage: "map")
                                .frame(maxWidth: .infinity)
                        }
                        .rydarGlassAction()
                        .navigationLinkIndicatorVisibility(.hidden)
                        .accessibilityIdentifier("openMap")
                    }
                }

            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task(id: readiness.readiness == .outsideArkansas) {
            guard MultiStateFlag.isEnabled(), !OfflineUSFlag.isActive(), readiness.readiness == .outsideArkansas else { return }
            await statePacks.refresh()
        }
        .onAppear {
            readiness.refresh()
            parkedVolume.start()
        }
        .onChange(of: statePacks.installed) { _, _ in readiness.refresh() }
        .onDisappear {
            readiness.stop()
            parkedVolume.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { readiness.refresh() } else { readiness.stop() }
            if phase == .active { parkedVolume.start() } else { parkedVolume.stop() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("RydAR")
                    .font(.body.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { SettingsScreen(trip: trip) } label: {
                    Image(systemName: "gearshape")
                        .symbolRenderingMode(.monochrome)
                        .accessibilityLabel("Settings")
                }
                .accessibilityIdentifier("settings")
            }
        }
    }

    /// Start trip when a trip can run here. Otherwise the one step that unblocks it.
    @ViewBuilder
    private var tripAction: some View {
        switch readiness.readiness {
        case .ready:
            Button(action: onStart) {
                Label(LocalizedStringKey(tread?.replaceBeforeDriving == true ? "Start anyway" : "Start trip"), systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .accessibilityIdentifier("startTrip")
        case .needsPermission:
            Button { readiness.requestPermission() } label: {
                Label(PermissionStepCopy.continueKey, systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .accessibilityHint(Text(PermissionStepCopy.locationHintKey))
            .accessibilityIdentifier("tripLocationContinue")
        case .locationOff, .needsPrecise:
            Button { PermissionStepCopy.openSettings() } label: {
                Label(PermissionStepCopy.openSettingsKey, systemImage: "gearshape")
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .accessibilityIdentifier("openLocationSettings")
        case .locating:
            Button(action: {}) {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Start trip")
                }
                .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .disabled(true)
            .accessibilityLabel("Start trip, finding your location")
            .accessibilityIdentifier("startTrip")
        case .outsideArkansas:
            Button(action: {}) {
                Label("Start trip", systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .disabled(true)
            .accessibilityHint(CoverageCopy.homeExplanation())
            .accessibilityIdentifier("startTrip")
        }
    }
}
