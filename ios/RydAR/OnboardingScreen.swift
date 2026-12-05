import SwiftUI
import CoreLocation
import UIKit

/// Requests authorization only. The trip engine owns all location updates.
@MainActor
final class ScreenPermissions: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var locationStatus: CLAuthorizationStatus = .notDetermined

    override init() {
        super.init()
        manager.delegate = self
        locationStatus = manager.authorizationStatus
    }
    func requestLocation() { manager.requestWhenInUseAuthorization() }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in locationStatus = status }
    }
}

struct OnboardingScreen: View {
    var onContinue: () -> Void
    @StateObject private var permissions = ScreenPermissions()
    @State private var tread: TreadChoice?
    /// The rider's sharing choice, made here before any trip can send a pass.
    @State private var shareCurves = false
    /// The rider's camera choice, made here before any trip opens the camera.
    @State private var cameraCheck = true
    @AppStorage(UnitSystem.key) private var units = UnitSystem.imperial.rawValue
    @AppStorage(UnitSystem.distanceKey) private var distanceUnits = ""
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 48

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.system(size: iconSize))
                        .foregroundStyle(RydarTheme.accent)
                        .accessibilityHidden(true)
                    Text("A heads-up before a tight curve.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))

            Section {
                OnboardingRow(symbol: "exclamationmark.triangle.fill",
                              title: "Eyes on the road",
                              detail: "Set up before you drive and leave the phone alone while moving. Warnings are advice from road records, not a guarantee. Posted signs, the road, and the weather come first.")
            }

            Section {
                OnboardingRow(symbol: "speaker.wave.2.fill",
                              title: "Spoken warnings",
                              detail: "Keep RydAR open while you drive. It vibrates twice, then speaks over Maps and music.",
                              footnote: "For example: “\(spokenWarningExample)”")
            }

            Section {
                locationRow
            }

            Section {
                Picker("Speed units", selection: Binding(
                    get: { units },
                    set: {
                        units = $0
                        distanceUnits = ""
                    }
                )) {
                    Text("mph").tag(UnitSystem.imperial.rawValue)
                    Text("km/h").tag(UnitSystem.metric.rawValue)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("onboardingUnits")
            } header: {
                Text("Units")
                    .textCase(nil)
            } footer: {
                Text("Chosen for your region. \(UnitDefaults.summary(speedRaw: units, distanceRaw: distanceUnits)) Change it anytime in Settings.")
            }

            Section {
                OnboardingRow(symbol: "camera.fill",
                              title: "Camera check",
                              detail: "During a trip, the camera spots gravel on roads listed as paved. Mount the phone facing the road. Frames are checked on this iPhone and never saved. Change it anytime in Settings.")
                Toggle("Use the camera check", isOn: $cameraCheck)
                    .accessibilityIdentifier("onboardingCamera")
            }

            Section {
                OnboardingRow(symbol: "lock.shield.fill",
                              title: "Sharing anonymous curve data",
                              detail: "Off unless you turn it on. If you do, a trip sends the curve, direction, speed, and hour after it ends. Never your name or route. Trips in teen driver mode are never shared. Change it anytime in Settings.")
                Toggle("Share anonymous curve data", isOn: $shareCurves)
                    .accessibilityIdentifier("onboardingUpload")
                Link("Privacy policy", destination: RydarLinks.privacyPolicy)
            }

            VehicleProfileSection()

            Section {
                ForEach(TreadChoice.allCases) { choice in
                    TreadChoiceButton(choice: choice, selection: $tread)
                }
                if tread?.replaceBeforeDriving == true {
                    Text("Your tires are worn out. Replace them.")
                        .font(.subheadline.bold())
                } else if tread == .low {
                    Text("Low tread. Speed advice will be lower.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Tire tread")
                    .textCase(nil)
            }
        }
        .contentMargins(.bottom, 12, for: .scrollContent)
        .navigationTitle("RydAR")
        .navigationBarTitleDisplayMode(.large)
        .rydarBottomBar {
            Button {
                if let tread { TreadStore.save(tread) }
                DashPreference.isOn = cameraCheck
                UserDefaults.standard.set(shareCurves, forKey: UploadConsent.optInKey)
                onContinue()
            } label: {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .disabled(tread == nil)
            .accessibilityIdentifier("finishOnboarding")
        }
    }

    @ViewBuilder
    private var locationRow: some View {
        if permissions.locationStatus == .notDetermined {
            Button {
                permissions.requestLocation()
            } label: {
                Label("Allow location", systemImage: "location")
                    .font(.body.weight(.semibold))
            }
            .accessibilityIdentifier("allowLocation")
        } else if permissions.locationStatus == .denied || permissions.locationStatus == .restricted {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Label("Turn on location in Settings", systemImage: "location.slash")
                    .font(.body.weight(.semibold))
            }
        } else {
            Label("Location is on", systemImage: "location.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

/// One onboarding fact: an accent symbol beside a title and its explanation.
private struct OnboardingRow: View {
    var symbol: String
    var title: LocalizedStringKey
    var detail: LocalizedStringKey
    var footnote: LocalizedStringKey? = nil
    @ScaledMetric(relativeTo: .headline) private var symbolWidth: CGFloat = 32

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(RydarTheme.accent)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let footnote {
                    Text(footnote)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct TreadChoiceButton: View {
    var choice: TreadChoice
    @Binding var selection: TreadChoice?

    var body: some View {
        Button {
            selection = choice
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(choice.rawValue))
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(choice.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if selection == choice {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RydarTheme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tread-\(choice.rawValue)")
        .accessibilityAddTraits(selection == choice ? .isSelected : [])
    }
}

struct TreadCheckScreen: View {
    var onContinue: () -> Void
    @State private var tread: TreadChoice?

    var body: some View {
        Form {
            Section {
                Text("It's been about 1,000 miles. How do your tires look?")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(TreadChoice.allCases) { choice in
                    TreadChoiceButton(choice: choice, selection: $tread)
                }
                if tread?.replaceBeforeDriving == true {
                    Text("Replace them before driving.")
                        .font(.subheadline.bold())
                }
            }
        }
        .contentMargins(.bottom, 12, for: .scrollContent)
        .navigationTitle("Check the tires")
        .navigationBarTitleDisplayMode(.large)
        .rydarBottomBar {
            Button {
                if let tread { TreadStore.save(tread) }
                onContinue()
            } label: {
                Text("Save")
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .disabled(tread == nil)
        }
    }
}

struct DriverGateScreen: View {
    var onStart: (DriverMode) -> Void
    @State private var selection: DriverMode? = DriverGateRules.defaultSelection
    /// The sheet is exactly as tall as its content. iPhone sheets size by detent, so the
    /// content's own height is measured and used as the detent.
    @State private var contentHeight: CGFloat = 360

    @State private var unlockedForThisTrip = false

    private var choices: [DriverMode] {
        TeenLock().availableModes(unlockedForThisTrip: unlockedForThisTrip)
    }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Who's driving?")
                    .font(.title2.bold())
                Text("This trip only.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(choices.enumerated()), id: \.element.rawValue) { index, mode in
                    choiceRow(mode)
                    if index < choices.count - 1 {
                        Divider().padding(.horizontal, 16)
                    }
                }
            }
            .rydarSheetRows()

            if choices.contains(.adult) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(PassengerCopy.gateSection)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                    VStack(spacing: 0) { choiceRow(.passenger) }
                        .rydarSheetRows()
                    if selection == .passenger {
                        Text(PassengerCopy.warning)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 4)
                            .accessibilityIdentifier("passengerWarning")
                    }
                }
            }

            if TeenLock().isOn && !unlockedForThisTrip {
                TeenGateUnlock { unlockedForThisTrip = true }
            }

            Button {
                if let selection { onStart(selection) }
            } label: {
                Text(DriverGateRules.startLabel(selection))
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .disabled(!DriverGateRules.canStart(selection))
            .accessibilityIdentifier("confirmDriver")
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: SheetHeightKey.self, value: proxy.size.height)
            }
        )
        .onPreferenceChange(SheetHeightKey.self) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .rydarSheetSurface()
        .presentationDetents([.height(contentHeight + bottomInset)])
        .presentationDragIndicator(.visible)
    }

    /// The detent height includes the home-indicator area, which the content does not use.
    private var bottomInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.bottom ?? 0
    }

    private func choiceRow(_ mode: DriverMode) -> some View {
        let chosen = selection == mode
        return Button {
            selection = mode
        } label: {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.screenTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(mode.screenDetail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(chosen ? RydarTheme.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("driver-\(mode.rawValue)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

private struct SheetHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
