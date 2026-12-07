import SwiftUI

/// Settings > About > Credits: road data first, then the camera model.
struct DashCreditsScreen: View {
    var body: some View {
        List {
            Section {
                ForEach(RoadDataCredits.entries) { credit in
                    VStack(alignment: .leading, spacing: 4) {
                        Link(destination: credit.url) { Text(credit.name) }
                        Text(credit.terms)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Road data")
                    .textCase(nil)
            } footer: {
                Text("Curve data comes from public sources. Advisory speeds are estimates.")
            }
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
            } header: {
                Text("Camera model")
                    .textCase(nil)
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
        .navigationTitle("Credits")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct RoadDataCredit: Identifiable {
    let id: String
    let name: String
    let terms: String
    let url: URL
}

/// Who made the road data behind the curve warnings. The ODbL attribution and the public-domain credits.
enum RoadDataCredits {
    static var entries: [RoadDataCredit] {
        [
            RoadDataCredit(
                id: "osm",
                name: String(localized: "OpenStreetMap contributors"),
                terms: String(localized: "Road geometry © OpenStreetMap contributors, available under the Open Database License (ODbL). openstreetmap.org/copyright"),
                url: URL(string: "https://www.openstreetmap.org/copyright")!
            ),
            RoadDataCredit(
                id: "tiger",
                name: String(localized: "US Census Bureau TIGER/Line"),
                terms: String(localized: "Road and boundary data from the US Census Bureau. Public domain; credit given as a courtesy."),
                url: URL(string: "https://www.census.gov/geographies/mapping-files/time-series/geo/tiger-line-file.html")!
            ),
            RoadDataCredit(
                id: "hpms",
                name: String(localized: "FHWA Highway Performance Monitoring System (HPMS)"),
                terms: String(localized: "Road data from the Federal Highway Administration. Public domain; credit given as a courtesy."),
                url: URL(string: "https://www.fhwa.dot.gov/policyinformation/hpms.cfm")!
            ),
        ]
    }
}
