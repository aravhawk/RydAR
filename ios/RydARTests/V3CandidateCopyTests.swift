import XCTest
@testable import RydAR

/// v3 candidate fixes from the OSS review: agency credits, truthful no-bends copy, no read-aloud while not
/// confirmed parked, and saved routes in the reset copy.
final class V3CandidateCopyTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .resolvingSymlinksInPath()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func text(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Every state whose bundled records include agency ("official") centerlines must be credited by name.
    func testEveryAgencySourceInTheBundledDataIsCredited() throws {
        let provenance = try text("docs/results/national-provenance.md")
        var expected: Set<String> = ["AR"] // the legacy Arkansas store is built from the Arkansas GIS Office file
        for line in provenance.split(separator: "\n") where line.hasPrefix("| ") {
            let cells = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count > 7, cells[1].count == 2, cells[1].uppercased() == cells[1] else { continue }
            let official = cells[7].split(separator: "/").first?.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: ",", with: "") ?? ""
            if let count = Int(official), count > 0 { expected.insert(cells[1]) }
        }
        XCTAssertEqual(expected.count, 11, "provenance changed: \(expected.sorted())")
        let credited = Set(AgencyCredit.all.map { $0.id.uppercased() })
        XCTAssertEqual(credited, expected)
        let ids = RoadDataCredits.entries.map(\.id)
        XCTAssertEqual(Array(ids.prefix(3)), ["osm", "tiger", "hpms"])
        XCTAssertEqual(ids.count, 3 + 11)
        XCTAssertEqual(AgencyCredit.all.map(\.region), AgencyCredit.all.map(\.region).sorted(), "states are listed alphabetically, none first")
    }

    func testAttributionLicensesAreNamedAndChangesAreDisclosed() {
        let byID = Dictionary(uniqueKeysWithValues: RoadDataCredits.entries.map { ($0.id, $0) })
        for (id, license) in [("co", "CC BY-SA 4.0"), ("dc", "CC BY 4.0"), ("ia", "CC BY 4.0"), ("ut", "CC BY 4.0"), ("ky", "CC0")] {
            XCTAssertTrue(byID[id]?.terms.contains(license) == true, "\(id) must name \(license)")
        }
        for credit in AgencyCredit.all {
            XCTAssertTrue(credit.entry.terms.contains("modified"), "\(credit.id) must say the data was modified")
            XCTAssertTrue(credit.entry.url.scheme == "https")
        }
        XCTAssertTrue(byID["ms"]?.name.contains("Mississippi Department of Transportation via MARIS") == true, "MARIS asks for this source line")
    }

    func testNoBendsCopyDoesNotImplyTheRoadIsSafe() throws {
        let screen = try text("ios/RydAR/CurveBriefScreen.swift")
        XCTAssertTrue(screen.contains("missing or out of date here. Drive for what you see."))
        XCTAssertFalse(screen.contains("No bends with curve data on this route."))
    }

    /// The brief is never read aloud: RydAR cannot confirm the car is parked on Home.
    func testTheBriefHasNoSpeechPath() throws {
        for file in ["ios/RydAR/CurveBriefScreen.swift", "ios/RydAR/RouteLibrary.swift", "ios/RydAR/BriefCopy.swift"] {
            let source = try text(file)
            for forbidden in ["AVSpeechSynthesizer", "AVSpeechUtterance", "BriefSpeaker", "speak("] {
                XCTAssertFalse(source.contains(forbidden), "\(file) contains \(forbidden)")
            }
        }
    }

    func testRecapClearlySeparatesIssuedCuesFromAudibleDelivery() throws {
        let copy = try text("ios/RydAR/BriefCopy.swift")
        XCTAssertTrue(copy.contains("Issued on route:"))
        let screen = try text("ios/RydAR/TripRecapScreen.swift")
        XCTAssertTrue(screen.contains("not confirmation that you heard them"))
        let catalog = try text("ios/RydAR/Localizable.xcstrings")
        XCTAssertTrue(catalog.contains("Emitidos en la ruta: %lld"))
        XCTAssertTrue(catalog.contains("no confirman que los hayas oído"))
    }

    func testResetCopyNamesSavedRoutesAndResetDeletesThem() throws {
        XCTAssertTrue(PrivacyCopy.resetRemoves.contains("your saved routes"))
        XCTAssertTrue(PrivacyCopy.staysOnThisPhone.contains("routes you imported for Curve Brief"))
        XCTAssertTrue(try text("ios/RydAR/SettingsScreen.swift").contains("road reports, saved routes, and the signing key"))
        let bridge = try text("ios/RydAR/ScreenModels.swift")
        let delete = try XCTUnwrap(bridge.range(of: "func deleteAllData() throws {"))
        XCTAssertTrue(String(bridge[delete.upperBound...].prefix(500)).contains("RouteLibrary.shared.deleteAll()"))
    }
}
