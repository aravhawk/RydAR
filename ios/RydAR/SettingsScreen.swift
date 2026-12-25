import SwiftUI

struct SettingsScreen: View {
    @ObservedObject var trip: TripScreenBridge
    @AppStorage("rydar.appearance") private var appearance = AppearancePreference.system.rawValue
    @AppStorage(UploadConsent.optInKey) private var uploadOptIn = false
    @AppStorage(PendingPassStore.cleanupFailureKey) private var passCleanupFailed = false
    @AppStorage(UnitSystem.key) private var units = UnitSystem.imperial.rawValue
    @AppStorage(UnitSystem.distanceKey) private var distanceUnits = ""
    @AppStorage(WarningStyle.key) private var warningStyle = WarningStyle.standard.rawValue
    @AppStorage(DriveContrast.key) private var driveHighContrast = DriveContrast.defaultEnabled
    @AppStorage("rydar.dashEnabled") private var dashEnabled = true
    @AppStorage("rydar.onboardingComplete") private var onboarded = false
    @AppStorage(TreadStore.choiceKey) private var treadRaw = ""
    @AppStorage(PersonalizationFlag.defaultsKey) private var personalization = PersonalizationFlag.defaultEnabled
    @State private var prompt: SettingsPrompt?
    @State private var showPrompt = false
    @State private var showResetPasscode = false

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? version : "\(version) (\(build))"
    }

    private var unitsFooter: String {
        UnitDefaults.summary(speedRaw: units, distanceRaw: distanceUnits)
    }

    private func ask(_ next: SettingsPrompt) {
        prompt = next
        showPrompt = true
    }

    /// Puts the switches back. Settings reset keeps a tire answer so this screen stays up.
    /// Clearing the answer would replace the whole app with the tire check.
    /// Sharing and the camera check are consent choices. They are never switched back on here:
    /// only the rider turns them on.
    private func applyDefaults(clearTread: Bool) {
        appearance = AppearancePreference.system.rawValue
        let regionUnits = UnitDefaults.profile(for: .current)
        units = regionUnits.speed.rawValue
        distanceUnits = regionUnits.distance?.rawValue ?? ""
        warningStyle = WarningStyle.standard.rawValue
        driveHighContrast = DriveContrast.defaultEnabled
        BriefSettingsStore.reset()
        if clearTread {
            TreadStore.clear()
            treadRaw = ""
        } else {
            TreadStore.save(.unsure)
            treadRaw = TreadChoice.unsure.rawValue
        }
    }

    private func resetPersonalization() {
        do {
            try trip.resetPersonalization()
        } catch {
            let message = error.localizedDescription
            DispatchQueue.main.async { ask(.failed(message)) }
        }
    }

    private func deleteEverything() {
        // A confirmed reset revokes sharing first, even if a later local delete fails.
        uploadOptIn = false
        do {
            try trip.deleteAllData()
            SignLogStore.shared.deleteAll()
            applyDefaults(clearTread: true)
            // Nothing is shared and the camera stays closed until onboarding asks again.
            dashEnabled = false
            CurveReportStore.shared.removeAll()
            DeclaredAgeCheck.shared.reset()
            TeenLock().clear()
            onboarded = false
        } catch {
            let message = error.localizedDescription
            DispatchQueue.main.async { ask(.failed(message)) }
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppearancePreference.allCases) { choice in
                        Text(LocalizedStringKey(choice.rawValue)).tag(choice.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("appearance")
            } header: {
                Text("Appearance")
                    .textCase(nil)
            }

            Section {
                Toggle("Use metric", isOn: Binding(
                    get: { units == UnitSystem.metric.rawValue },
                    set: {
                        units = ($0 ? UnitSystem.metric : UnitSystem.imperial).rawValue
                        distanceUnits = ""
                    }
                ))
                .accessibilityIdentifier("metricUnits")
                Picker("Distances", selection: $distanceUnits) {
                    Text("Same as speed").tag("")
                    Text("Meters and kilometers").tag(UnitSystem.metric.rawValue)
                    Text("Feet and miles").tag(UnitSystem.imperial.rawValue)
                }
                .accessibilityIdentifier("distanceUnits")
            } header: {
                Text("Units")
                    .textCase(nil)
            } footer: {
                Text(unitsFooter)
            }

            Section {
                Picker("Warning style", selection: $warningStyle) {
                    ForEach(WarningStyle.allCases) { style in
                        Text(style.title).tag(style.rawValue)
                    }
                }
                .accessibilityIdentifier("warningStyle")
                Toggle("High-contrast drive screen", isOn: $driveHighContrast)
                    .accessibilityIdentifier("driveHighContrast")
            } header: {
                Text("Warnings")
                    .textCase(nil)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text((WarningStyle(rawValue: warningStyle) ?? .standard).detail)
                    Text("RydAR still decides when to warn. This only changes how a warning reaches you, and at least one way always stays on.")
                }
            }

            Section {
                Toggle("Share anonymous curve data", isOn: Binding(
                    get: { uploadOptIn },
                    set: { value in
                        uploadOptIn = value
                        trip.onUploadPreference?(value)
                    }
                ))
                    .accessibilityIdentifier("settingsUpload")
                if passCleanupFailed {
                    Text("Sharing is paused. RydAR could not remove earlier waiting passes or their signing key. Use Reset all data to retry.")
                        .font(.footnote)
                        .accessibilityIdentifier("passCleanupFailure")
                }
                Link("Privacy policy", destination: RydarLinks.privacyPolicy)
                    .accessibilityIdentifier("privacyPolicy")
            } header: {
                Text("Privacy")
                    .textCase(nil)
            } footer: {
                Text("Sharing starts only after you tap Share on the Help map curves step or turn this on here. After a trip, sends the curve, direction, speed, and hour. Never your name or route. Trips in teen driver mode are never shared.")
            }

            Section {
                Picker("Tire tread", selection: Binding(
                    get: { treadRaw.isEmpty ? TreadChoice.unsure.rawValue : treadRaw },
                    set: { newValue in
                        treadRaw = newValue
                        if let choice = TreadChoice(rawValue: newValue) { TreadStore.save(choice) }
                    }
                )) {
                    ForEach(TreadChoice.allCases) { choice in
                        Text(verbatim: "\(localizedText(choice.rawValue)) · \(choice.detail)").tag(choice.rawValue)
                    }
                }
                .accessibilityIdentifier("treadSetting")
                Toggle("Camera check", isOn: $dashEnabled)
                    .accessibilityIdentifier("dashMode")
            } header: {
                Text("Trips")
                    .textCase(nil)
            } footer: {
                Text("Mount the phone with the camera facing the road, or turn this off. It spots gravel on roads listed as paved.")
            }

            Section {
                Toggle("Adapt warnings to my driving", isOn: $personalization)
                    .accessibilityIdentifier("personalization")
                Button("Reset what RydAR learned", role: .destructive) { ask(.resetPersonalization) }
                    .accessibilityIdentifier("resetPersonalization")
            } header: {
                Text("Personalization")
                    .textCase(nil)
            } footer: {
                Text("Learns on this iPhone how early you tend to brake, and warns earlier if you brake late. It can only make warnings earlier or more cautious, never later. Nothing leaves your iPhone. Changes apply from the next trip.")
            }

            VehicleProfileSection()
            WarningTuningSection()

            if RoadDataVisibility.showsPackManagement(installedCount: StatePackStore.shared?.installed().count ?? 0) {
                StatePacksSettingsSection()
            }
            PrivacyAndSafetySettingsSection()
            if StudyBuild.isAvailable {
                StudySettingsSection()
            }

            Section {
                NavigationLink("Log a posted advisory sign") { SignLogScreen() }
                    .accessibilityIdentifier("signLog")
            } header: {
                Text("Field validation")
                    .textCase(nil)
            } footer: {
                Text("For volunteers checking RydAR's suggested speeds against real curve signs. Stays on this iPhone unless you share the file.")
            }

            Section {
                Button("Reset all settings", role: .destructive) { ask(.resetSettings) }
                    .accessibilityIdentifier("resetSettings")
                Button("Reset all data", role: .destructive) {
                    if TeenLock().isOn { showResetPasscode = true } else { ask(.deleteData) }
                }
                    .accessibilityIdentifier("deleteAllData")
            } header: {
                Text("On this iPhone")
                    .textCase(nil)
            } footer: {
                Text("Reset all settings keeps your trips. Reset all data deletes trips, history, what RydAR learned, road reports, saved routes, and the signing key, and starts RydAR over. Road data stays. See Privacy and your data for what cannot be deleted.")
            }

            Section {
                LabeledContent("Version", value: Self.versionText)
                LabeledContent("Road data", value: CoverageCopy.roadDataSource())
                ForEach(StatePackStore.shared?.installed() ?? []) { entry in
                    Text(RoadDataFreshness.packLine(entry))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if MultiStateFlag.isEnabled() || OfflineUSFlag.isActive() {
                    Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                }
                NavigationLink("Credits") { DashCreditsScreen() }
                    .accessibilityIdentifier("openDashCredits")
                Link("rydar.org", destination: RydarLinks.website)
            } header: {
                Text("About")
                    .textCase(nil)
            } footer: {
                Text(RoadDataFreshness.roadsChangeNote)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showResetPasscode) {
            PasscodeSheet(title: "Reset all data", message: "A parent passcode is needed to reset this iPhone.", purpose: .verify, onSubmit: { code, _ in
                if let problem = TeenLockMessages.problem(TeenLock().verify(code)) { return problem }
                DispatchQueue.main.async { ask(.deleteData) }
                return nil
            }, onDone: { showResetPasscode = false })
        }
        // One alert. Two confirmation dialogs on this form open as a small popover
        // whose confirm button does not receive taps, and neither one offers Cancel.
        .alert(
            prompt?.title ?? "",
            isPresented: $showPrompt,
            presenting: prompt
        ) { prompt in
            switch prompt {
            case .resetSettings:
                Button("Reset all settings", role: .destructive) { applyDefaults(clearTread: false) }
                Button("Cancel", role: .cancel) {}
            case .deleteData:
                Button("Reset all data", role: .destructive) { deleteEverything() }
                Button("Cancel", role: .cancel) {}
            case .resetPersonalization:
                Button("Reset", role: .destructive) { resetPersonalization() }
                Button("Cancel", role: .cancel) {}
            case .failed:
                Button("OK", role: .cancel) {}
            }
        } message: { prompt in
            Text(prompt.message)
        }
    }
}

private enum SettingsPrompt: Identifiable {
    case resetSettings
    case deleteData
    case resetPersonalization
    case failed(String)

    var id: String {
        switch self {
        case .resetSettings: return "settings"
        case .deleteData: return "data"
        case .resetPersonalization: return "personalization"
        case .failed: return "failed"
        }
    }

    var title: String {
        switch self {
        case .resetSettings: return String(localized: "Reset all settings?")
        case .deleteData: return String(localized: "Reset all data?")
        case .resetPersonalization: return String(localized: "Reset what RydAR learned?")
        case .failed: return String(localized: "Could not finish resetting data")
        }
    }

    var message: String {
        switch self {
        case .resetSettings:
            return String(localized: "Appearance, units, warning style, and tires go back to their defaults. Your sharing and camera choices, and your trips, stay.")
        case .deleteData:
            return String(localized: "Trips, history, what RydAR learned, road reports, the teen lock, and the key that signs shared passes are deleted for good. RydAR starts over. Road data stays. Passes already shared carry no name or device ID, so they cannot be found and deleted one by one.")
        case .resetPersonalization:
            return String(localized: "RydAR forgets how early you tend to brake. Your trips stay, and warnings go back to the standard timing.")
        case .failed(let message):
            return message
        }
    }
}

/// Public pages the app links to. Both open in Safari.
enum RydarLinks {
    static let privacyPolicy = URL(string: "https://rydar.org/data-and-privacy")!
    static let website = URL(string: "https://rydar.org")!
}
