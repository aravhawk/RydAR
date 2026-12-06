import SwiftUI

/// Words for the teen and parent features, in one place so the screen, the docs, and the tests agree.
enum TeenCopy {
    static let intro = "Teen driver mode speaks the same curve warnings, with two buzzes before each one, no camera, and a screen that can sleep."
    static let lockConsent = "A parent can set a passcode that keeps this iPhone on Teen driver mode. With it on, only Teen driver is offered at the start of a trip. Driver needs the passcode for that one trip, and so does turning the lock off or using Reset all data. The passcode and everything about this lock stay on this iPhone."
    static let lockLimits = "This is a speed bump, not a lock-box. Deleting the app removes it, so a parent who needs more can also use Screen Time to stop app deletion. If you forget the passcode, delete and reinstall RydAR, which also erases its data on this iPhone."
    static let neverDoes = "RydAR does not track where anyone drives, does not show a parent a map, a trip list, or live location, does not send anything to a parent, and does not upload teen trips. The summary below is made on this iPhone and leaves only if the teen taps Share."
    static let weekFooter = "Counts only: no places, roads, routes, or times. The teen decides whether to share it."
}

struct PasscodeSheet: View {
    enum Purpose { case create, change, verify }

    var title: String
    var message: String
    var purpose: Purpose
    /// Gets the current and new passcode. Returns nil when it worked, or the words to show.
    var onSubmit: (String, String) -> String?
    var onDone: () -> Void
    @State private var current = ""
    @State private var fresh = ""
    @State private var again = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if purpose != .create {
                        SecureField(LocalizedStringKey(purpose == .change ? "Current passcode" : "Parent passcode"), text: $current)
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("passcodeCurrent")
                    }
                    if purpose != .verify {
                        SecureField("New passcode (4 to 6 digits)", text: $fresh)
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("passcodeNew")
                        SecureField("Repeat new passcode", text: $again)
                            .keyboardType(.numberPad)
                            .accessibilityIdentifier("passcodeAgain")
                    }
                } footer: {
                    Text(localizedText(message))
                }
                if let errorText {
                    Text(localizedText(errorText))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("passcodeError")
                }
            }
            .navigationTitle(localizedText(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDone)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: submit)
                        .accessibilityIdentifier("passcodeDone")
                }
            }
        }
    }

    private func submit() {
        if purpose != .verify && fresh != again {
            errorText = String(localized: "The two new passcodes do not match.")
            return
        }
        if let problem = onSubmit(current, fresh) {
            errorText = problem
            return
        }
        onDone()
    }
}

enum TeenLockMessages {
    static func problem(_ result: TeenLock.Verification, now: Date = Date()) -> String? {
        switch result {
        case .accepted:
            return nil
        case .wrong(let left):
            return left > 0 ? String(localized: "Wrong passcode. \(left) tries left.") : String(localized: "Wrong passcode.")
        case .lockedOut(let until):
            let minutes = max(1, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
            return String(localized: "Too many wrong tries. Try again in \(minutes) minutes.")
        }
    }
}

struct TeenModeScreen: View {
    private enum Sheet: String, Identifiable {
        case create, change, turnOff
        var id: String { rawValue }
    }

    @State private var week: TeenWeekSummary?
    @State private var lockOn = TeenLock().isOn
    @State private var sheet: Sheet?

    var body: some View {
        List {
            Section {
                Text(localizedText(TeenCopy.intro))
                Text(localizedText(TeenCopy.neverDoes))
            } header: {
                Text("Teen driver mode").textCase(nil)
            }

            Section {
                if let week {
                    LabeledContent("Trips", value: "\(week.trips)")
                    LabeledContent("Curves passed", value: "\(week.curvesPassed)")
                    LabeledContent("Over the suggested speed", value: "\(week.overSuggestedSpeed)")
                    ShareLink(item: week.text()) {
                        Text("Share my week…")
                    }
                    .accessibilityIdentifier("shareTeenWeek")
                } else {
                    Text("No summary yet.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("My week").textCase(nil)
            } footer: {
                Text(localizedText(TeenCopy.weekFooter))
            }

            Section {
                Text(localizedText(TeenCopy.lockConsent))
                Text(localizedText(TeenCopy.lockLimits))
                if lockOn {
                    Text("The parent lock is on.")
                        .font(.headline)
                        .accessibilityIdentifier("teenLockState")
                    Button("Change passcode") { sheet = .change }
                        .accessibilityIdentifier("teenLockChange")
                    Button("Turn off the parent lock", role: .destructive) { sheet = .turnOff }
                        .accessibilityIdentifier("teenLockOff")
                } else {
                    Button("Set a parent passcode") { sheet = .create }
                        .accessibilityIdentifier("teenLockSetUp")
                }
            } header: {
                Text("Parent lock (optional)").textCase(nil)
            }
        }
        .navigationTitle("Teen driver and parents")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard let url = try? BundledCurves.passLogURL() else { return }
            week = try? PassLog(databaseURL: url).teenWeek()
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .create:
                PasscodeSheet(title: "Set a parent passcode", message: "4 to 6 digits. Keep it where your teen will not find it.", purpose: .create, onSubmit: { _, new in
                    do {
                        try TeenLock().setPasscode(new)
                        lockOn = true
                        return nil
                    } catch {
                        return String(localized: "Use 4 to 6 digits.")
                    }
                }, onDone: { sheet = nil })
            case .change:
                PasscodeSheet(title: "Change passcode", message: "Enter the current passcode, then the new one.", purpose: .change, onSubmit: { old, new in
                    if let problem = TeenLockMessages.problem(TeenLock().verify(old)) { return problem }
                    do {
                        try TeenLock().setPasscode(new)
                        return nil
                    } catch {
                        return String(localized: "Use 4 to 6 digits.")
                    }
                }, onDone: { sheet = nil })
            case .turnOff:
                PasscodeSheet(title: "Turn off the parent lock", message: "Enter the parent passcode.", purpose: .verify, onSubmit: { old, _ in
                    if let problem = TeenLockMessages.problem(TeenLock().verify(old)) { return problem }
                    TeenLock().clear()
                    lockOn = false
                    return nil
                }, onDone: { sheet = nil })
            }
        }
    }
}

/// Under the trip choices when the parent lock is on.
struct TeenGateUnlock: View {
    var onUnlock: () -> Void
    @State private var showSheet = false

    var body: some View {
        Button("Parent: unlock Driver for this trip") { showSheet = true }
            .font(.subheadline)
            .accessibilityIdentifier("unlockDriver")
            .sheet(isPresented: $showSheet) {
                PasscodeSheet(title: "Unlock Driver", message: "Enter the parent passcode. This unlocks Driver for this trip only.", purpose: .verify, onSubmit: { code, _ in
                    if let problem = TeenLockMessages.problem(TeenLock().verify(code)) { return problem }
                    onUnlock()
                    return nil
                }, onDone: { showSheet = false })
            }
    }
}

/// One group of links in Settings, kept in its own view so Settings changes stay one line.
struct PrivacyAndSafetySettingsSection: View {
    var body: some View {
        Section {
            NavigationLink("Privacy and your data") { PrivacyScreen() }
                .accessibilityIdentifier("openPrivacy")
            NavigationLink("Road reports") { RoadReportsScreen() }
                .accessibilityIdentifier("openRoadReports")
            NavigationLink("Teen driver and parents") { TeenModeScreen() }
                .accessibilityIdentifier("openTeenMode")
        } header: {
            Text("Privacy and safety").textCase(nil)
        }
    }
}
