import SwiftUI

/// Screen 3, Trip Recap. Shown after a trip that started with a brief, before the v2 Review. It compares
/// the BendAhead forecast with what the drive actually cued, read from the pass log and the cues the
/// engine had already played. Misses are listed first and never hidden.
struct TripRecapScreen: View {
    let recap: TripRecap
    var onContinue: () -> Void

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(recap.routeName)
                        .font(.title3.weight(.semibold))
                    if recap.passengerTrip {
                        Text(String(localized: "Passenger trips speak no cues, so there is nothing to compare."))
                            .font(.subheadline)
                    } else {
                        Text(BriefCopy.priorityReached(recap)).accessibilityIdentifier("recapPriorityReached")
                        Text(BriefCopy.priorityCued(recap)).accessibilityIdentifier("recapPriorityCued")
                        Text(BriefCopy.cueTotals(recap))
                            .foregroundStyle(.secondary)
                        Text("Counts show cues issued by RydAR, not confirmation that you heard them.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("recapCueDisclosure")
                        Text(BriefCopy.held(recap))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("recapHeld")
                    }
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            }

            if !recap.passengerTrip {
                if !recap.differences.isEmpty {
                    Section(String(localized: "Where the drive differed")) {
                        ForEach(recap.differences) { row in RecapRow(row: row) }
                    }
                    .accessibilityIdentifier("recapDifferences")
                }

                Section(String(localized: "Review first")) {
                    ForEach(recap.priority) { row in RecapRow(row: row) }
                }

                Section(String(localized: "All bends in route order")) {
                    ForEach(recap.bends) { row in RecapRow(row: row) }
                }

                let extras = [
                    recap.offRouteCues > 0 ? BriefCopy.offRoute(recap.offRouteCues) : nil,
                    recap.sharpTurnCautions > 0 ? BriefCopy.sharpTurns(recap.sharpTurnCautions) : nil,
                    recap.audioProblems > 0 ? BriefCopy.audioProblems(recap.audioProblems) : nil,
                ].compactMap { $0 }
                if !extras.isEmpty {
                    Section {
                        ForEach(extras, id: \.self) { Text($0).font(.subheadline) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(String(localized: "Trip Recap"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .rydarBottomBar {
            Button(action: onContinue) {
                Text(String(localized: "Continue"))
                    .frame(maxWidth: .infinity)
            }
            .rydarProminentAction()
            .accessibilityIdentifier("recapContinue")
        }
    }
}

private struct RecapRow: View {
    let row: RecapBend

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "#\(row.forecast.rank)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(row.forecast.priority ? RydarTheme.warningText : .secondary)
                Text(BriefCopy.title(row.forecast))
                    .font(.headline)
                Spacer()
                Image(systemName: icon)
                    .foregroundStyle(row.outcome.isMiss ? RydarTheme.warningText : .secondary)
                    .accessibilityHidden(true)
            }
            Text(BriefCopy.outcome(row.outcome))
                .font(.subheadline)
                .foregroundStyle(row.outcome.isMiss ? RydarTheme.warningText : .primary)
            if let context = BriefCopy.missContext(row.outcome) {
                Text(context)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recap-\(row.id)")
    }

    private var icon: String {
        switch row.outcome {
        case .cuedAsForecast, .cuedNotForecast: return "speaker.wave.2"
        case .quietAsForecast, .quietBecauseSlower: return "speaker.slash"
        case .missed: return "exclamationmark.triangle"
        case .notReached: return "circle.dashed"
        }
    }
}
