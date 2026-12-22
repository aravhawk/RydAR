import SwiftUI

/// One row of a choice list: a title, a detail line, and a check on the picked row.
private struct ChoiceRow: View {
    let title: String
    let detail: String
    let selected: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localizedText(title))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(localizedText(detail))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RydarTheme.accent)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// The vehicle choice. Used in onboarding before the first trip and again in Settings.
struct VehicleProfileSection: View {
    @AppStorage(VehicleProfile.key) private var raw = VehicleProfile.car.rawValue

    var body: some View {
        Section {
            ForEach(VehicleProfile.allCases) { profile in
                ChoiceRow(
                    title: profile.title,
                    detail: profile.detail,
                    selected: raw == profile.rawValue,
                    identifier: "vehicle-\(profile.rawValue)"
                ) { raw = profile.rawValue }
            }
        } header: {
            Text("Vehicle")
                .textCase(nil)
        } footer: {
            Text(localizedText(VehicleProfile(rawValue: raw)?.footer ?? ""))
        }
    }
}

/// Settings entries for how warnings are tuned. Every choice here is earlier or more cautious,
/// never later or quieter.
struct WarningTuningSection: View {
    @AppStorage(AlertLevel.key) private var alertRaw = AlertLevel.standard.rawValue
    @AppStorage(SharpTurnFlag.defaultsKey) private var sharpTurns = SharpTurnFlag.defaultEnabled

    var body: some View {
        Section {
            ForEach(AlertLevel.allCases) { level in
                ChoiceRow(
                    title: level.title,
                    detail: level.detail,
                    selected: alertRaw == level.rawValue,
                    identifier: "alertLevel-\(level.rawValue)"
                ) { alertRaw = level.rawValue }
            }
            Toggle("Sharp-turn caution", isOn: $sharpTurns)
                .accessibilityIdentifier("sharpTurnCaution")
        } header: {
            Text("Alert level")
                .textCase(nil)
        } footer: {
            Text("No level turns a warning off. Sharp-turn caution says \"Sharp turn ahead\" for hairpins too tight for a speed number. Changes apply from the next trip.")
        }
    }
}

/// A big, plain switch for the drive screen. A wet road only ever lowers the advice.
struct WetRoadToggle: View {
    @AppStorage(RoadConditionStore.wetKey) private var wet = false

    var body: some View {
        Toggle(isOn: $wet) {
            Label("Wet road", systemImage: wet ? "cloud.rain.fill" : "cloud.rain")
                .font(.headline)
        }
        // Keep the native switch's trailing artwork inside the Drive scroll viewport.
        .padding(.trailing, 8)
        .accessibilityHint("Makes the suggested speed lower and warnings earlier.")
        .accessibilityIdentifier("wetRoad")
    }
}
