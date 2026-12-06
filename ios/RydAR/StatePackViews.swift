import SwiftUI

/// Home: offered when the rider is outside every installed region and the manifest has a pack for
/// where they are. Nothing downloads until they tap.
struct StatePackPrompt: View {
    @ObservedObject var controller: StatePackController
    var coordinate: TripReadinessMonitor.Coordinate?

    var body: some View {
        if let coordinate, let entry = controller.suggestion(latitude: coordinate.latitude, longitude: coordinate.longitude) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Road data for \(entry.name) is available.")
                    .font(.subheadline.weight(.semibold))
                Text("\(StatePackController.sizeText(entry.bytes)), downloaded once, then it works offline.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    Task { await controller.install(entry.code) }
                } label: {
                    if controller.busy.contains(entry.code) {
                        ProgressView()
                    } else {
                        Text("Download \(entry.name)")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(controller.busy.contains(entry.code))
                .accessibilityIdentifier("downloadStatePack")
                if let message = controller.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("statePackPrompt")
        }
    }
}

/// Settings: states on this phone with their size, a way to delete each, the states on offer, and
/// the storage used.
struct StatePacksSettingsSection: View {
    @StateObject private var controller = StatePackController()

    var body: some View {
        Section {
            LabeledContent("Arkansas", value: String(localized: "Included"))
            ForEach(controller.installed) { entry in
                LabeledContent(entry.name, value: StatePackController.sizeText(entry.bytes))
                    .swipeActions {
                        Button("Delete", role: .destructive) { controller.remove(entry.code) }
                    }
                Button("Delete \(entry.name)", role: .destructive) { controller.remove(entry.code) }
                    .accessibilityIdentifier("deleteStatePack-\(entry.code)")
            }
            ForEach(controller.available) { entry in
                HStack {
                    Text(entry.name)
                    Spacer()
                    if controller.busy.contains(entry.code) {
                        ProgressView()
                    } else {
                        Button("Download · \(StatePackController.sizeText(entry.bytes))") {
                            Task { await controller.install(entry.code) }
                        }
                        .accessibilityIdentifier("downloadStatePack-\(entry.code)")
                    }
                }
            }
            LabeledContent("Storage used", value: StatePackController.sizeText(controller.storageBytes))
            if controller.isConfigured {
                Button("Check for new road data") { Task { await controller.refresh() } }
            }
        } header: {
            Text("Road data")
                .textCase(nil)
        } footer: {
            Text(footerText)
        }
        .task { await controller.refresh() }
    }

    private var footerText: String {
        if let message = controller.message { return message }
        if !controller.isConfigured { return String(localized: "This build has no road data server set, so only the states already on this phone are available.") }
        return String(localized: "A state is downloaded once and works offline. Deleting it frees the space.")
    }
}
