import SwiftUI

@main
struct RydARApp: App {
    /// Nil when the bundled curve file or the trip log cannot be opened. The app then says so
    /// instead of showing roads it does not have.
    private let session: LiveTripSession?
    private let startupFailure: String?

    init() {
        #if DEBUG
        UITestSupport.configure()
        #endif
        UnitDefaults.migrate()
        // No trip survives a relaunch. A Lock Screen card left by a trip the system ended
        // would still read "Watching for curves" while nothing is watching, so clear it.
        DriveLiveActivity.end()
        UploadConsent.migrate()
        do {
            let curves = try BundledCurveStore.open()
            let engine = try TripEngine.bundled(sharingNationalIndexFrom: curves)
            let bridge = TripScreenBridge()
            session = LiveTripSession(engine: engine, bridge: bridge, curves: curves)
            startupFailure = nil
        } catch {
            session = nil
            startupFailure = "\(error)"
        }
    }

    var body: some Scene {
        WindowGroup {
            if let session {
                ContentView(store: session.curves, trip: session.bridge)
            } else {
                StartupFailureView(detail: startupFailure ?? "")
            }
        }
    }
}

/// Shown when the app cannot open its own data. Nothing here records or warns.
private struct StartupFailureView: View {
    var detail: String

    var body: some View {
        ContentUnavailableView {
            Label("RydAR can't open its curve data.", systemImage: "exclamationmark.triangle")
        } description: {
            VStack(spacing: 12) {
                Text("Quit and reopen the app. If it keeps happening, reinstall it. Nothing is being recorded and no warnings will play.")
                if !detail.isEmpty {
                    Text(detail)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
    }
}
