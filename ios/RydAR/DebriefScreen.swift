import SwiftUI

extension TripCurvePass {
    var speedExplanation: SpeedExplanation {
        SpeedExplanation.make(
            radiusFeet: curve.radiusFeet,
            surface: surfaceUsed,
            tread: TreadStore.choice ?? .unsure,
            range: range,
            cameraLowered: curve.surface == .paved && surfaceUsed == .unpaved
        )
    }
}

struct DebriefScreen: View {
    @ObservedObject var trip: TripScreenBridge
    @AppStorage(UnitSystem.key) private var units = UnitSystem.imperial.rawValue
    var onDone: () -> Void
    @AppStorage(UploadConsent.optInKey) private var uploadOptIn = false
    @AppStorage(PendingPassStore.cleanupFailureKey) private var passCleanupFailed = false

    /// The Settings switch can stay on while this trip sent nothing.
    private var uploadSentence: String {
        if trip.driverMode == .under18 {
            return "Teen trips are never shared."
        }
        if passCleanupFailed {
            return String(localized: "Sharing is paused until cleanup succeeds.")
        }
        if !uploadOptIn {
            return String(localized: "Uploads are off.")
        }
        if trip.isConnected && !trip.uploadConfigured {
            return String(localized: "Saved on this iPhone.")
        }
        if trip.debrief.passes.isEmpty {
            return String(localized: "No curves to share.")
        }
        if trip.debrief.passes.contains(where: anonymousPassAccepted) {
            return String(localized: "Curve sharing is on. Eligible passes may be uploaded.")
        }
        return String(localized: "Saved on this iPhone.")
    }

    private var headerDetail: String {
        let count = trip.debrief.overRangePasses.count
        if count == 0 {
            return trip.isConnected ? String(localized: "No curves over the suggested speed") : String(localized: "Nothing recorded")
        }
        return String(localized: "\(count) curves over the suggested speed")
    }

    /// Same acceptance rule as the uploader: `AnonymousPass.body` returns nil for a rejected pass.
    private func anonymousPassAccepted(_ pass: TripCurvePass) -> Bool {
        let completed = CompletedPass(
            curveID: pass.curve.id,
            direction: pass.direction,
            effectiveSpeedMPH: pass.effectiveMPH,
            vLoMPH: pass.range.low,
            vHiMPH: pass.range.high,
            spoke: false,
            hourBucket: pass.hourBucket,
            late: false,
            surfaceUsed: pass.surfaceUsed,
            radiusBand: "",
            lookAheadMeters: 0,
            contextKey: ""
        )
        return AnonymousPass.body(from: completed, appVersion: PassUpload.appVersion) != nil
    }

    var body: some View {
        List {
            Section {
                Text(headerDetail)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RydarTheme.accentText)
                    .padding(.vertical, 4)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            ForEach(trip.debrief.overRangePasses) { pass in
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text(pass.curve.roadName)
                            .font(.headline)
                        Spacer()
                        Text(verbatim: "+" + String(format: "%.1f", pass.gapAboveLowEnd * (UnitSystem.current == .imperial ? 1 : kilometersPerMile)) + " " + UnitSystem.current.speedUnit)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(RydarTheme.warningText)
                    }
                    Text("You went \(speedText(mph: pass.effectiveMPH))")
                        .font(.subheadline)
                    ScreeningRangeLabel(range: pass.range)
                    Text(LocalizedStringKey(pass.surfaceUsed.rawValue.capitalized))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    WhyThisSpeedButton(explanation: pass.speedExplanation)
                    ReportCurveButton(curveID: pass.curve.id)
                }
            }
            if !trip.timingNote.isEmpty {
                Section {
                    Text(localizedText(trip.timingNote))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("timingNote")
                }
            }
            ForEach(trip.debrief.earlierPromptCards) { card in
                Section {
                    Label("Warnings will come earlier", systemImage: "clock.arrow.circlepath")
                        .font(.headline)
                    Text(localizedText(card.message))
                        .font(.subheadline)
                    Text(card.caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Text(uploadSentence)
                    .font(.subheadline)
                    .accessibilityIdentifier("debriefUpload")
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, 8, for: .scrollContent)
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .rydarBottomBar {
            Button(action: onDone) {
                Text("Done")
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .accessibilityIdentifier("debriefDone")
        }
    }
}
