import CoreLocation
import MapKit
import XCTest
@testable import RydAR

/// Every state is equal in the app: the map opens on the rider or the whole country, About credits the road
/// sources without ranking one, and no user-facing string singles out a state.
final class EqualStatesTests: XCTestCase {
    private static let sourceRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RydAR")

    private static let creditKey = "FHWA HPMS and US Census TIGER/Line (public domain), OpenStreetMap contributors (ODbL), Arkansas GIS Office"

    private func freshDefaults(flag: Bool? = nil, offlineUS: Bool? = nil) throws -> UserDefaults {
        let name = "rydar.equal.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        if let flag { defaults.set(flag, forKey: MultiStateFlag.defaultsKey) }
        if let offlineUS { defaults.set(offlineUS, forKey: OfflineUSFlag.defaultsKey) }
        return defaults
    }

    private func catalog(_ name: String) throws -> [String: [String: Any]] {
        let data = try Data(contentsOf: Self.sourceRoot.appendingPathComponent(name))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(json["strings"] as? [String: [String: Any]])
    }

    // MARK: map framing

    func testTheMapOpensOnTheWholeCountryNotOnOneState() {
        let frame = MapFraming.unitedStates
        let box = MapFraming.box(frame)
        XCTAssertGreaterThanOrEqual(frame.span.latitudeDelta, 30)
        XCTAssertGreaterThanOrEqual(frame.span.longitudeDelta, 60)
        for (name, latitude, longitude) in [
            ("Seattle", 47.61, -122.33), ("Miami", 25.76, -80.19), ("Caribou, Maine", 46.86, -68.01),
            ("San Diego", 32.72, -117.16), ("Little Rock", 34.75, -92.29), ("Houston", 29.76, -95.37),
        ] {
            XCTAssertTrue(latitude >= box.minLatitude && latitude <= box.maxLatitude
                          && longitude >= box.minLongitude && longitude <= box.maxLongitude,
                          "\(name) is outside the opening frame")
        }
        XCTAssertLessThan(frame.span.latitudeDelta, MapFraming.widestSpan)
        XCTAssertLessThan(frame.span.longitudeDelta, MapFraming.widestSpan)
    }

    func testTheCameraCapReachesTheWholeCountryButNotTheWorld() {
        let country = MapFraming.cameraDistance(
            latitudeDelta: MapFraming.unitedStates.span.latitudeDelta,
            longitudeDelta: MapFraming.unitedStates.span.longitudeDelta,
            latitude: MapFraming.unitedStates.center.latitude,
            clamp: 0...100_000_000)
        XCTAssertLessThan(country, MapFraming.maximumDistance, "The country frame must not be clamped")
        let world = MapFraming.cameraDistance(
            latitudeDelta: 150, longitudeDelta: 350, latitude: 0,
            clamp: MapFraming.minimumDistance...MapFraming.maximumDistance)
        XCTAssertEqual(world, MapFraming.maximumDistance)
    }

    func testEveryStateAndTerritoryPointIsUsableOnTheMap() {
        for (name, latitude, longitude) in [
            ("Little Rock", 34.75, -92.29), ("Austin", 30.27, -97.74), ("Anchorage", 61.22, -149.90),
            ("Honolulu", 21.31, -157.86), ("Boston", 42.36, -71.06), ("Seattle", 47.61, -122.33),
            ("San Juan", 18.47, -66.11), ("Adak", 51.88, -176.66),
        ] {
            XCTAssertTrue(MapFraming.usable(latitude: latitude, longitude: longitude), name)
        }
        XCTAssertFalse(MapFraming.usable(latitude: 0, longitude: 0))
        XCTAssertFalse(MapFraming.usable(latitude: 48.86, longitude: 2.35))
        XCTAssertFalse(MapFraming.usable(latitude: .nan, longitude: -97))
    }

    func testAStateFrameCoversItsCountiesAndLeavesTheAleutiansOut() throws {
        func box(_ name: String, _ minLat: Double, _ maxLat: Double, _ minLon: Double, _ maxLon: Double) -> CurveCounty {
            CurveCounty(name: name, minLatitude: minLat, maxLatitude: maxLat, minLongitude: minLon, maxLongitude: maxLon, count: 1, state: "Alaska")
        }
        let frame = try XCTUnwrap(MapFraming.stateFrame([
            box("Anchorage", 60.0, 62.0, -151.0, -148.0), box("Fairbanks", 63.0, 66.0, -150.0, -144.0),
            box("Aleutians West", 51.0, 55.0, 172.0, 179.9),
        ]))
        XCTAssertLessThan(frame.span.longitudeDelta, 20)
        XCTAssertEqual(frame.center.latitude, 63.0, accuracy: 0.001)
        XCTAssertNil(MapFraming.stateFrame([]))
        XCTAssertNil(MapFraming.stateFrame([box("Wrap", 51, 71, -179, -130), box("Wide", 10, 80, -179, -30)]),
                     "A frame wider than the map accepts falls back to the whole country")
    }

    func testACurveOutsideArkansasStillGetsAMapFocus() {
        var curve = PreviewCurves.samples[0]
        curve.latitude = 30.2672
        curve.longitude = -97.7431
        let focus = MapFraming.focusCoordinate(curve)
        XCTAssertEqual(focus?.latitude ?? 0, 30.2672, accuracy: 0.000_001)
        XCTAssertEqual(focus?.longitude ?? 0, -97.7431, accuracy: 0.000_001)
    }

    // MARK: copy

    func testCoverageWordsNameNoStateWithTheFlagsInAnyPosition() throws {
        for (flag, offlineUS) in [(false, false), (true, false), (false, true), (true, true)] {
            let defaults = try freshDefaults(flag: flag, offlineUS: offlineUS)
            XCTAssertEqual(CoverageCopy.allRegions(defaults), "All coverage")
            XCTAssertEqual(CoverageCopy.outsideHeadline(defaults), "Outside coverage")
            XCTAssertEqual(CoverageCopy.homeExplanation(defaults),
                           "RydAR doesn't have curve data for this area. No warnings will play here.")
        }
    }

    func testAboutRoadDataLineCreditsEverySourceAndRanksNone() throws {
        let line = CoverageCopy.roadDataSource(try freshDefaults())
        for required in ["FHWA HPMS", "US Census TIGER/Line", "public domain", "OpenStreetMap contributors", "ODbL", "Arkansas GIS Office"] {
            XCTAssertTrue(line.contains(required), "About road data is missing \(required)")
        }
        XCTAssertFalse(line.hasPrefix("Arkansas"), "Arkansas GIS Office is one source among equals, not the first")
        XCTAssertEqual(CoverageCopy.roadDataSource(try freshDefaults(flag: false, offlineUS: false)), line,
                       "The credit does not depend on a flag")
    }

    func testNoUserFacingStringSingleOutAStateExceptTheDataCredit() throws {
        for name in ["Localizable.xcstrings", "InfoPlist.xcstrings"] {
            for (key, entry) in try catalog(name) {
                let text = String(data: try JSONSerialization.data(withJSONObject: entry), encoding: .utf8) ?? ""
                let mentions = key.localizedCaseInsensitiveContains("arkansas") || text.localizedCaseInsensitiveContains("arkansas")
                if mentions {
                    XCTAssertEqual(key, Self.creditKey, "\(name) names a state in a user-facing string: \(key)")
                }
            }
        }
    }

    func testTheNewCreditLineHasSpanishAndIsMarkedForNativeReview() throws {
        let entry = try XCTUnwrap(try catalog("Localizable.xcstrings")[Self.creditKey])
        XCTAssertTrue((entry["comment"] as? String ?? "").contains("pending native review"))
        let spanish = try XCTUnwrap(((entry["localizations"] as? [String: Any])?["es"] as? [String: Any])?["stringUnit"] as? [String: Any])
        let value = try XCTUnwrap(spanish["value"] as? String)
        for required in ["FHWA HPMS", "US Census TIGER/Line", "dominio público", "OpenStreetMap", "ODbL", "Arkansas GIS Office"] {
            XCTAssertTrue(value.contains(required), "Spanish credit is missing \(required)")
        }
        XCTAssertFalse(value.hasPrefix("Arkansas"))
    }

    func testTheRemovedStateWordsAreGoneFromBothLanguages() throws {
        let strings = try catalog("Localizable.xcstrings")
        for key in ["All of Arkansas", "Outside Arkansas", "Arkansas", "Included",
                    "RydAR only has curve data for Arkansas right now. No warnings will play here.",
                    "RydAR covers Arkansas roads. More states are coming soon.",
                    "Arkansas: built into this version of RydAR."] {
            XCTAssertNil(strings[key], key)
        }
        XCTAssertNotNil(strings["All coverage"])
        XCTAssertNotNil(strings["Outside coverage"])
    }

    // MARK: place menu

    private func county(_ name: String, _ state: String?) -> CurveCounty {
        CurveCounty(name: name, minLatitude: 1, maxLatitude: 2, minLongitude: 1, maxLongitude: 2, count: 1, state: state)
    }

    func testPlaceMenuGroupsCountiesUnderStatesInAlphabeticalOrderWithNoStateFirst() {
        let layout = CountyPicker.layout([
            county("Travis", "Texas"), county("Benton", "Arkansas"), county("Washington", "Texas"),
            county("Autauga", "Alabama"), county("Washington", "Arkansas"), county("Loose", nil),
        ])
        XCTAssertEqual(layout.states.map(\.state), ["Alabama", "Arkansas", "Texas"])
        XCTAssertEqual(layout.states.map { $0.counties.map(\.name) }, [["Autauga"], ["Benton", "Washington"], ["Travis", "Washington"]])
        XCTAssertEqual(layout.ungrouped.map(\.name), ["Loose"])
    }

    func testCountiesSharingANameInDifferentStatesStayDistinct() {
        let a = county("Washington", "Arkansas")
        let b = county("Washington", "Texas")
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertEqual(a.label, "Washington, Arkansas")
        XCTAssertEqual(county("Benton", nil).label, "Benton")
        XCTAssertEqual(county("Benton", nil).id, "Benton")
    }

    func testStateDirectoryReadsCountyFipsAndNothingElse() {
        XCTAssertEqual(StateDirectory.name(countyFIPS: "05007"), "Arkansas")
        XCTAssertEqual(StateDirectory.name(countyFIPS: "48453"), "Texas")
        XCTAssertEqual(StateDirectory.name(countyFIPS: "11001"), "District of Columbia")
        XCTAssertNil(StateDirectory.name(countyFIPS: "007"))
        XCTAssertNil(StateDirectory.name(countyFIPS: "AL-16"))
        XCTAssertNil(StateDirectory.name(countyFIPS: "99999"))
        XCTAssertEqual(StateDirectory.namesByFIPS.count, 51)
    }

    func testTheBundledNationalFileFillsThePlaceMenuForEveryStateWithoutDuplicates() throws {
        let defaults = try freshDefaults()
        let store = try XCTUnwrap(BundledCurveStore.open(defaults: defaults, packs: nil) as? OfflineNationalCurveStore)
        let counties = store.counties()
        let ids = counties.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "A county appears twice in the place menu")
        let layout = CountyPicker.layout(counties)
        let states = Set(layout.states.map(\.state))
        XCTAssertGreaterThanOrEqual(states.count, 50, "States missing from the place menu: \(Set(StateDirectory.namesByFIPS.values).subtracting(states).sorted())")
        for state in ["Arkansas", "Texas", "California", "New York", "Alaska", "Hawaii"] {
            XCTAssertTrue(states.contains(state), state)
        }
        XCTAssertTrue(layout.ungrouped.isEmpty, "Counties without a state: \(layout.ungrouped.prefix(5).map(\.name))")
        let arkansas = try XCTUnwrap(layout.states.first { $0.state == "Arkansas" })
        XCTAssertEqual(arkansas.counties.count, 75)
        XCTAssertEqual(layout.states.first?.state, "Alabama", "The menu is alphabetical, with no state first")
    }
}
