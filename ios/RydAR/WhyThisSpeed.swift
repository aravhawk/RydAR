import SwiftUI

/// A plain-language answer to "why this speed?" for new drivers. It uses the same numbers the warning used.
struct SpeedExplanation: Equatable {
    var rangeLine: String
    var lines: [String]

    static func make(
        radiusFeet: Double,
        surface: RoadSurface,
        tread: TreadChoice,
        range: ScreeningRange,
        cameraLowered: Bool = false
    ) -> SpeedExplanation {
        let rangeText = "\(displaySpeed(mph: range.low, down: true))–\(displaySpeed(mph: range.high, down: true)) \(UnitSystem.current.speedUnit)"
        var lines: [String] = []
        lines.append(String(localized: "The curve has a radius of \(radiusText(feet: radiusFeet)). The tighter the curve, the slower the safe speed."))
        if cameraLowered {
            lines.append(String(localized: "The road is listed as paved, but the camera saw gravel, so RydAR used the unpaved numbers."))
        } else if surface == .paved {
            lines.append(String(localized: "The road is recorded as paved."))
        } else {
            lines.append(String(localized: "The road is recorded as unpaved, so RydAR allows for less grip."))
        }
        let friction = String(format: "%.2f", screeningFriction(surface: surface, tread: tread))
        lines.append(String(localized: "RydAR assumes a wet road. It uses a grip of \(friction) for this surface. That is a cautious estimate, not a measurement."))
        if tread == .low || tread == .bars {
            lines.append(String(localized: "You said your tires are worn, so the grip is lowered."))
        }
        lines.append(String(localized: "The range allows for the road tilting 2 percent either way. The spoken speed is the low end of the range, rounded down."))
        lines.append(String(localized: "This is a guide from road records. It is not a posted speed limit. Signs, the road, and the weather come first."))
        return SpeedExplanation(
            rangeLine: String(localized: "Suggested speed: \(rangeText)"),
            lines: lines
        )
    }
}

struct WhyThisSpeedSheet: View {
    var explanation: SpeedExplanation
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(explanation.rangeLine)
                        .font(.title3.weight(.semibold))
                }
                Section {
                    ForEach(Array(explanation.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.body)
                    }
                }
            }
            .navigationTitle("Why this speed?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("whyDone")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("whyThisSpeedSheet")
    }
}

/// Opens the explanation. It is offered only while parked: on the debrief, the map, and a paused drive screen.
struct WhyThisSpeedButton: View {
    var explanation: SpeedExplanation
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Label("Why this speed?", systemImage: "questionmark.circle")
        }
        .accessibilityIdentifier("whyThisSpeed")
        .sheet(isPresented: $showing) {
            WhyThisSpeedSheet(explanation: explanation)
        }
    }
}
