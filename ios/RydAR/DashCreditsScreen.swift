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
        }
        .navigationTitle("Camera model credits")
        .navigationBarTitleDisplayMode(.inline)
    }
}
