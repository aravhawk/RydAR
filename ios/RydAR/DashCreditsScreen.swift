import SwiftUI

/// Settings > About > Camera model credits.
struct DashCreditsScreen: View {
    var body: some View {
        List {
            Section {
                ForEach(DashCredits.entries()) { credit in
                    VStack(alignment: .leading, spacing: 4) {
                        Link(destination: credit.url) { Text(verbatim: credit.name) }
                        Text(verbatim: credit.terms)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("The camera model learned what roads look like from these datasets. It only changes a warning to an earlier or more cautious one.")
            }
            if DashCredits.entries().contains(where: { $0.id == "rscd" }) {
                Section {
                    Text("The model weights are licensed under CC BY-NC for non-commercial use, not under MIT. On 2026-12-01, dataset author Dr. Tong Zhao gave written permission to use the model only in RydAR, which is free. The permission does not cover commercial use.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("rscdPermissionNote")
                }
            }
        }
        .navigationTitle("Camera model credits")
        .navigationBarTitleDisplayMode(.inline)
    }
}
