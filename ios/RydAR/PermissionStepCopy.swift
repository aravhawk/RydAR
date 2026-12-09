import SwiftUI
import UIKit
import CoreLocation

/// The words and the Settings link for every RydAR screen that sits in front of the iOS location request.
/// App Review guideline 5.1.1(iv): our own button is a neutral "Continue", and the system alert follows
/// directly. There is no skip on these steps; the system alert is where a person can refuse.
enum PermissionStepCopy {
    static var continueKey: LocalizedStringKey { "Continue" }
    static var openSettingsKey: LocalizedStringKey { "Open Settings" }
    static var locationHintKey: LocalizedStringKey { "Continues to your iPhone's location request." }
    static var locationOnKey: LocalizedStringKey { "Location is on" }
    static var deniedNoteKey: LocalizedStringKey { "Location is off for RydAR. You can turn it on in Settings whenever you like." }

    /// Catalog keys of the buttons that lead into a system permission request, or to Settings after one.
    static let buttonKeys: [String] = ["Continue", "Open Settings"]

    /// Catalog keys of the accessibility hints on those buttons.
    static let hintKeys: [String] = ["Continues to your iPhone's location request."]

    /// Catalog keys of the notes that explain a refused location.
    static let noteKeys: [String] = [
        "Location is off for RydAR. You can turn it on in Settings whenever you like.",
        "Location is off for RydAR, and trips need it to find the curves ahead. You can turn it on in Settings whenever you like.",
        "Location is off. Search or pick a county.",
    ]

    @MainActor static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    /// Whether a refused location gets the calm Settings note.
    static func showsDeniedNote(_ status: CLAuthorizationStatus) -> Bool {
        status == .denied || status == .restricted
    }
}

/// A plain note with an Open Settings link. It never requests anything and never repeats.
struct LocationDeniedNote: View {
    var text: LocalizedStringKey = PermissionStepCopy.deniedNoteKey
    var identifier = "locationDeniedNote"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifier)
            Button { PermissionStepCopy.openSettings() } label: {
                Text(PermissionStepCopy.openSettingsKey)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("openLocationSettings")
        }
    }
}
