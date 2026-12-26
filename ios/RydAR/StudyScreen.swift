import SwiftUI
import UIKit

/// Plain-language consent for pilot study mode. Bump StudyRules.consentVersion when this changes.
enum StudyConsentText {
    static let title = "Join the RydAR pilot study"

    static let sections: [(heading: String, body: String)] = [
        (
            "What this is",
            "A small study asks whether spoken curve warnings change how fast drivers enter curves. While study mode is on, each trip either keeps RydAR's curve warnings or mutes them. A muted trip does not speak, vibrate, or show the curve notice. Everything else works the same, and RydAR still watches the curves in the background."
        ),
        (
            "Safety comes first",
            "RydAR never asks you to drive faster, and suggested speeds are not targets. Follow the posted limit and drive for the conditions. On a muted trip you are driving without the warnings you may be used to. If that feels unsafe, turn study mode off in Settings at any time."
        ),
        (
            "What is saved on this iPhone",
            "For each curve you pass: the curve's ID, a random trip number, whether warnings were on or muted and how that was chosen, your speed entering the curve and the slowest speed in it, your speed and distance when the warning was due, the suggested speed, the curve's radius and surface, driver mode, the hour of the day, and GPS accuracy. It does not save your name, your route, a GPS trail, exact times, or camera images."
        ),
        (
            "It stays on this iPhone",
            "Study data is never uploaded. It is separate from Share anonymous curve data, and turning that on or off changes nothing here. It is left out of iCloud and device backups. The only way it leaves your phone is if you export a CSV file and send it yourself. Once you send it, it is out of this app's control."
        ),
        (
            "Export and delete",
            "In Settings, Export study data makes a CSV file and opens the share sheet. Delete study data erases every study row on this iPhone for good. Reset all data erases it too. Turning study mode off stops new rows but keeps the old ones until you delete them."
        ),
        (
            "Who can join",
            "You must be 18 or older. If you are under 18, a parent or legal guardian must read this and agree before you turn study mode on. Trips in teen driver mode are never part of the study and always keep their warnings."
        ),
    ]
}

struct StudyConsentView: View {
    var onAgree: () -> Void
    var onCancel: () -> Void
    @State private var confirmed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(StudyConsentText.sections, id: \.heading) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.heading).font(.headline)
                            Text(section.body).font(.body).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("I am 18 or older, or my parent or guardian agrees", isOn: $confirmed)
                        .accessibilityIdentifier("studyConsentConfirm")
                }
                .padding()
            }
            .navigationTitle(StudyConsentText.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel).accessibilityIdentifier("studyConsentCancel")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: onAgree) {
                    Text("Agree and turn on").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!confirmed)
                .padding()
                .background(.bar)
                .accessibilityIdentifier("studyConsentAgree")
            }
        }
    }
}

enum StudySheet: Identifiable {
    case consent
    case export(StudyExportFile)

    var id: String {
        switch self {
        case .consent: return "consent"
        case .export(let file): return "export-\(file.id.absoluteString)"
        }
    }
}

struct StudyExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct StudyShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { [url] _, _, _, _ in
            try? FileManager.default.removeItem(at: url)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Two Settings sections: the switch, and, once it is on, the assignment choice, export, and delete.
struct StudySettingsSection: View {
    @AppStorage(StudySettings.enabledKey) private var enabled = false
    @AppStorage(StudySettings.modeKey) private var modeRaw = StudyAssignmentMode.randomized.rawValue
    @State private var sheet: StudySheet?
    @State private var showDelete = false
    @State private var passCount = 0
    @State private var errorMessage: String?

    private var settings: StudySettings { StudySettings() }
    private var store: StudyStore? { StudyStore.shared }

    var body: some View {
        Section {
            Toggle("Pilot study mode", isOn: Binding(
                get: { enabled && settings.hasConsented },
                set: { on in
                    if !on {
                        enabled = false
                    } else if settings.hasConsented {
                        enabled = true
                    } else {
                        sheet = .consent
                    }
                }
            ))
            .disabled(store == nil)
            .accessibilityIdentifier("studyMode")
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .consent:
                    StudyConsentView(
                        onAgree: {
                            settings.agree()
                            enabled = true
                            self.sheet = nil
                        },
                        onCancel: { self.sheet = nil }
                    )
                case .export(let file):
                    StudyShareSheet(url: file.url)
                }
            }
            .alert("Delete study data?", isPresented: $showDelete) {
                Button("Delete", role: .destructive) { deleteAll() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every study row on this iPhone is erased for good.")
            }
            .alert("Study data", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear(perform: refresh)
            .onChange(of: enabled) { _, _ in refresh() }
        } header: {
            Text("Research").textCase(nil)
        } footer: {
            Text(store == nil
                 ? "Study storage is not available on this iPhone."
                 : "Off by default. Saves speeds on this iPhone only, and some trips mute curve warnings. Changes apply from the next trip.")
        }
        if enabled && settings.hasConsented {
            Section {
                Picker("Warnings", selection: $modeRaw) {
                    ForEach(StudyAssignmentMode.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue)
                    }
                }
                .accessibilityIdentifier("studyAssignment")
                Button("Export study data (\(passCount) \(passCount == 1 ? "pass" : "passes"))") { export() }
                    .disabled(passCount == 0)
                    .accessibilityIdentifier("studyExport")
                Button("Delete study data", role: .destructive) { showDelete = true }
                    .disabled(passCount == 0)
                    .accessibilityIdentifier("studyDelete")
            } footer: {
                Text("Export opens the share sheet with a CSV file. Nothing is uploaded unless you send the file.")
            }
        }
    }

    private func refresh() {
        passCount = (try? store?.passCount()) ?? 0
    }

    private func export() {
        do {
            guard let store else { return }
            sheet = .export(StudyExportFile(url: try store.exportCSV()))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteAll() {
        do {
            try store?.deleteAll()
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
