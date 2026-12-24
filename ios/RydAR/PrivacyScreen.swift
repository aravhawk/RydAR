import SwiftUI

/// The plain-language account of what RydAR keeps, what it shares, and what deleting does. The same
/// facts are on rydar.org/data-and-privacy; this screen works offline.
enum PrivacyCopy {
    static let staysOnThisPhone = "Your trips, the curves you passed and how fast, what RydAR learned about when you tend to brake, road reports you wrote, routes you imported for Curve Brief, and the teen lock if you set one. RydAR does not add your name to these records. They stay on this iPhone unless you share or email them."
    static let whatSharingSends = "Only after you tap Share on the Help map curves step or turn on Share anonymous curve data in Settings, and never from a Teen driver trip: after an adult trip, the curve ID, the direction, your speed, the hour of day, and the app version, signed by a key that Apple vouches for. No name, no route, no GPS points, no start or end time."
    static let placeLookup = "Separate from curve sharing, RydAR may ask Apple for a street or town name using your current position when it detects a stop or near-stop with a measured speed during a foreground Driver or Passenger trip. It does not do this in Teen driver mode, while paused, or in the background. Apple’s privacy policy covers these requests."
    static let teenTrips = "Trips in Teen driver mode are never shared, whatever the switch says. Their data stays on this iPhone."
    static let resetRemoves = "Reset all data deletes your trips and passes, what RydAR learned about your braking, passes waiting to be shared, the key that signs shared passes, your road reports, your saved routes, the teen lock, and your tire, sharing, and camera choices. RydAR then starts over. Road data stays, because it is not about you. If cleanup fails, RydAR reports it and pauses curve sharing until cleanup succeeds."
    static let alreadyShared = "Passes you already shared carry no name or device ID. They are counters on the server, so RydAR cannot find the ones that came from you and cannot delete them one by one. Turning curve sharing off prevents new uploads. A request already started may finish."
    static let supportEmail = "If you send a road report or support email, your email address and message are visible to RydAR. Resetting the app cannot recall an email you sent."
    static let serverKeys = "The server also holds a hash of the signing key and its public key, with a replay counter. Those records are deleted after 180 days without use, and sooner is not possible per person because they are not linked to you."
}

struct PrivacyScreen: View {
    @AppStorage(UploadConsent.optInKey) private var uploadOptIn = false
    @AppStorage(PendingPassStore.cleanupFailureKey) private var passCleanupFailed = false

    private var sharingState: String {
        if passCleanupFailed { return "Sharing is paused until cleanup succeeds." }
        return uploadOptIn ? "Sharing anonymous curve data is on." : "Sharing anonymous curve data is off."
    }

    var body: some View {
        List {
            Section {
                Text(LocalizedStringKey(sharingState))
                    .font(.headline)
                    .accessibilityIdentifier("privacySharingState")
            } footer: {
                Text("You can change this in Settings at any time. It stays off until you tap Share.")
            }
            Section("What stays on this iPhone") {
                Text(localizedText(PrivacyCopy.staysOnThisPhone))
            }
            Section("What sharing sends") {
                Text(localizedText(PrivacyCopy.whatSharingSends))
                Text(localizedText(PrivacyCopy.teenTrips))
                Text(localizedText(PrivacyCopy.placeLookup))
            }
            Section("What Reset all data does") {
                Text(localizedText(PrivacyCopy.resetRemoves))
            }
            Section("What cannot be deleted") {
                Text(localizedText(PrivacyCopy.alreadyShared))
                Text(localizedText(PrivacyCopy.serverKeys))
                Text(localizedText(PrivacyCopy.supportEmail))
            }
            Section {
                Link("Read the full privacy policy", destination: RydarLinks.privacyPolicy)
                if let supportURL = URL(string: "mailto:\(CurveReportMail.recipient)") {
                    Link("Email support", destination: supportURL)
                }
            }
        }
        .navigationTitle("Privacy and your data")
        .navigationBarTitleDisplayMode(.inline)
    }
}
