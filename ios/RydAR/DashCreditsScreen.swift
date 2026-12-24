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
        ] + AgencyCredit.all.map(\.entry)
    }
}

/// State and district agencies whose road centerlines are in the bundled curve data: the "official" inputs in
/// docs/results/national-provenance.md (Arkansas through the legacy store). Terms are as recorded in
/// docs/data-sources/states.json. Agency, place and license names are proper names and stay as written.
struct AgencyCredit {
    enum Terms {
        case license(String)
        case publicDomain
        case creditRequired
        case acknowledgementRequested
        case noLicenseStated

        var text: String {
            switch self {
            case .license(let name): return name
            case .publicDomain: return String(localized: "Public domain")
            case .creditRequired: return String(localized: "Redistribution allowed with credit to the agency")
            case .acknowledgementRequested: return String(localized: "Acknowledgement requested by the agency")
            case .noLicenseStated: return String(localized: "No license stated; credited as the source")
            }
        }
    }

    let id: String
    let region: String
    let publisher: String
    let terms: Terms
    let url: String

    var entry: RoadDataCredit {
        let place = region
        let source = publisher
        let license = terms.text
        return RoadDataCredit(
            id: id,
            name: publisher,
            terms: String(localized: "Road centerlines for \(place) from \(source). \(license). RydAR derived curve records from this data, so it is modified."),
            url: URL(string: url)!
        )
    }

    static let all: [AgencyCredit] = [
        AgencyCredit(id: "ak", region: "Alaska", publisher: "Alaska Department of Transportation & Public Facilities",
                     terms: .creditRequired, url: "https://www.arcgis.com/home/item.html?id=85eda5cf21ef4014b03d1819dd388869"),
        AgencyCredit(id: "ar", region: "Arkansas", publisher: "Arkansas GIS Office",
                     terms: .noLicenseStated, url: "https://geodata.gis.arkansas.gov/pages/arkansas-centerline-file-acf"),
        AgencyCredit(id: "co", region: "Colorado", publisher: "Colorado Department of Transportation (CDOT)",
                     terms: .license("CC BY-SA 4.0"), url: "https://www.arcgis.com/home/item.html?id=f031695aeaeb42a0b86e4887108d03c8"),
        AgencyCredit(id: "dc", region: "District of Columbia", publisher: "District Department of Transportation (DDOT), Open Data DC",
                     terms: .license("CC BY 4.0"), url: "https://www.arcgis.com/home/item.html?id=6fcba8618ae744949630da3ea12d90eb"),
        AgencyCredit(id: "ia", region: "Iowa", publisher: "Iowa Department of Transportation",
                     terms: .license("CC BY 4.0"), url: "https://www.arcgis.com/home/item.html?id=a8d6cac036164c0194eb3226f66f2aa8"),
        AgencyCredit(id: "ky", region: "Kentucky", publisher: "Kentucky Transportation Cabinet (KYTC)",
                     terms: .license("CC0"), url: "https://www.arcgis.com/home/item.html?id=7817cde8fd6b4a6a85021989df760737"),
        AgencyCredit(id: "ma", region: "Massachusetts", publisher: "Massachusetts Department of Transportation (MassDOT)",
                     terms: .publicDomain, url: "https://www.arcgis.com/home/item.html?id=0d89635e41ea4791ad9bbb10f46b53e9"),
        AgencyCredit(id: "ms", region: "Mississippi", publisher: "Mississippi Department of Transportation via MARIS, https://www.mdot.ms.gov",
                     terms: .publicDomain, url: "https://maris.mississippi.edu/HTML/DATA/data_Transportation/MDOTRoadCenterlines.html"),
        AgencyCredit(id: "nj", region: "New Jersey", publisher: "NJ Office of Information Technology, Office of GIS (NJOGIS)",
                     terms: .acknowledgementRequested, url: "https://www.arcgis.com/home/item.html?id=fc3d0a95921b4026b386643eef5ff088"),
        AgencyCredit(id: "sd", region: "South Dakota", publisher: "South Dakota Department of Transportation (SDDOT)",
                     terms: .creditRequired, url: "https://www.arcgis.com/home/item.html?id=ed3b489797754aa0a60ce3896bea4681"),
        AgencyCredit(id: "ut", region: "Utah", publisher: "Utah Geospatial Resource Center (UGRC)",
                     terms: .license("CC BY 4.0"), url: "https://www.arcgis.com/home/item.html?id=478fbef62481427f95a3510a4707b24a"),
    ]
}
