import SwiftUI

struct DebriefScreen: View {
    @ObservedObject var trip: TripScreenBridge
    @AppStorage(UnitSystem.key) private var units = UnitSystem.imperial.rawValue
    var onDone: () -> Void
    @AppStorage(UploadConsent.optInKey) private var uploadOptIn = false

    /// The Settings switch can stay on while this trip sent nothing.
    private var uploadSentence: String {
        if trip.driverMode == .under18 {
            return "Teen trips are never shared."
        }
        if !uploadOptIn {
            return "Uploads are off."
        }
        if trip.isConnected && !trip.uploadConfigured {
            return "Saved on this iPhone."
        }
        if trip.debrief.passes.isEmpty {
            return "No curves to share."
        }
        if trip.debrief.passes.contains(where: anonymousPassAccepted) {
            return "Shared anonymously."
        }
        return "Saved on this iPhone."
    }

    private var headerDetail: String {
        let count = trip.debrief.overRangePasses.count
        if count == 0 {
            return trip.isConnected ? "No curves over the suggested speed" : "Nothing recorded"
        }
        return count == 1 ? "1 curve over the suggested speed" : "\(count) curves over the suggested speed"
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
                        Text("+\(pass.gapAboveLowEnd * (UnitSystem.current == .imperial ? 1 : kilometersPerMile), specifier: "%.1f") \(UnitSystem.current.speedUnit)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(RydarTheme.warningText)
                    }
                    Text("You went \(speedText(mph: pass.effectiveMPH))")
                        .font(.subheadline)
                    ScreeningRangeLabel(range: pass.range)
                    Text(pass.surfaceUsed.rawValue.capitalized)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ReportCurveButton(curveID: pass.curve.id)
                }
            }
            if !trip.timingNote.isEmpty {
                Section {
                    Text(trip.timingNote)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("timingNote")
                }
            }
            ForEach(trip.debrief.earlierPromptCards) { card in
                Section {
                    Label("Warnings will come earlier", systemImage: "clock.arrow.circlepath")
                        .font(.headline)
                    Text(card.message)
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
