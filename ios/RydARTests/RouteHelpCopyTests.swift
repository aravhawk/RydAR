import XCTest
@testable import RydAR

/// Curve Brief explains a route file in plain words. Text and source checks; on-screen layout needs a Mac.
final class RouteHelpCopyTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("RydAR")
    private func source(_ name: String) throws -> String { try String(contentsOf: Self.root.appendingPathComponent(name), encoding: .utf8) }

    func testTheEntryLeadsWithPlainWordsAndKeepsGPXAsTheFormat() {
        XCTAssertEqual(RouteHelpCopy.importButton, "Import a route file")
        XCTAssertFalse(RouteHelpCopy.importButton.contains("GPX"))
        XCTAssertTrue(RouteHelpCopy.footer.hasPrefix("Optional. Preview the tight bends"))
        XCTAssertTrue(RouteHelpCopy.footer.contains("a GPX file is a saved path"))
        XCTAssertTrue(RouteHelpCopy.footer.contains("You don't need a route file to get warnings while driving"))
        XCTAssertTrue(RouteHelpCopy.importHint.contains("GPX"))
    }

    func testHowToGetAFileIsShortParkedAndTruthful() {
        XCTAssertEqual(RouteHelpCopy.question, "How do I get a route file?")
        XCTAssertEqual(RouteHelpCopy.steps.count, 3)
        XCTAssertTrue(RouteHelpCopy.steps[0].hasPrefix("While parked"))
        XCTAssertTrue(RouteHelpCopy.steps[0].contains("Ride with GPS"))
        XCTAssertTrue(RouteHelpCopy.steps[0].contains("a route planner that exports GPX"))
        XCTAssertFalse(RouteHelpCopy.steps[0].contains("Google Maps"))
        XCTAssertFalse(RouteHelpCopy.steps[0].contains("Apple Maps"))
        XCTAssertTrue(RouteHelpCopy.steps[1].contains("Save to Files"))
        XCTAssertTrue(RouteHelpCopy.steps[2].contains(RouteHelpCopy.importButton))
        XCTAssertTrue(RouteHelpCopy.notNavigation.contains("does not give turn-by-turn directions"))
        for line in RouteHelpCopy.steps + [RouteHelpCopy.footer, RouteHelpCopy.notNavigation] {
            XCTAssertFalse(line.lowercased().contains("navigat"), "no navigation claim: \(line)")
        }
    }

    func testEveryLineHasSpanishAndNoOldGPXFirstKeysRemain() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("Localizable.xcstrings"))
        let strings = try XCTUnwrap((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: [String: Any]])
        for key in [RouteHelpCopy.importButton, RouteHelpCopy.importHint, RouteHelpCopy.footer, RouteHelpCopy.question, RouteHelpCopy.notNavigation] + RouteHelpCopy.steps {
            let es = ((strings[key]?["localizations"] as? [String: Any])?["es"] as? [String: Any])?["stringUnit"] as? [String: Any]
            XCTAssertFalse((es?["value"] as? String ?? "").isEmpty, key)
            XCTAssertTrue((strings[key]?["comment"] as? String ?? "").contains("pending native review"), key)
        }
        for old in ["Import GPX", "This GPX contains disconnected routes. Export one continuous route and import it again."] {
            XCTAssertNil(strings[old], old)
        }
    }

    /// Help is a collapsed disclosure next to the import button: no new permission, network, or interaction while driving.
    func testHelpIsACollapsedDisclosureAndImportBehaviorIsUnchanged() throws {
        let screen = try source("CurveBriefScreen.swift")
        XCTAssertTrue(screen.contains("@State private var showsRouteHelp = false"))
        XCTAssertTrue(screen.contains("DisclosureGroup(isExpanded: $showsRouteHelp)"))
        XCTAssertTrue(screen.contains(".accessibilityHint(RouteHelpCopy.importHint)"))
        XCTAssertTrue(screen.contains(".fileImporter(isPresented: $importing, allowedContentTypes: Self.gpxTypes)"))
        XCTAssertTrue(screen.contains("UTType(filenameExtension: \"gpx\", conformingTo: .xml)"))
        for forbidden in ["URLSession", "openURL", "Link(", "CLLocationManager", "UIApplication.shared.open"] {
            XCTAssertFalse(screen.contains(forbidden), forbidden)
        }
    }
}
