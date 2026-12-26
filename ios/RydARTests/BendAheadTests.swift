import XCTest
@testable import RydAR

/// Curve Brief (BendAhead), GPX import and Trip Recap. Runs under xcodebuild and on Linux through
/// tools/replay (`swift test --filter BendAheadTests`, with RYDAR_CURVES_SQLITE set to ios/RydAR/curves.sqlite).
final class BendAheadTests: XCTestCase {
    private static let sourceRoot = URL(fileURLWithPath: #filePath)
        .resolvingSymlinksInPath()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RydAR")

    private func bundledStore() throws -> any CurveStore {
        if let path = ProcessInfo.processInfo.environment["RYDAR_CURVES_SQLITE"] {
            return try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: path))
        }
        return try SQLiteCurveStore.openBundled()
    }

    private func demoRoute() throws -> RouteTrack {
        let url = Self.sourceRoot.appendingPathComponent("DemoRoutes/shaffer-rd-two-bends.gpx")
        return try GPXReader.read(try Data(contentsOf: url), fallbackName: "demo")
    }

    private func gpx(_ body: String) -> Data {
        Data("<?xml version=\"1.0\"?><gpx xmlns=\"http://www.topografix.com/GPX/1/1\" version=\"1.1\">\(body)</gpx>".utf8)
    }

    private func line(from start: (Double, Double), meters: Double, step: Double = 20, tag: String = "trkpt") -> String {
        let count = Int(meters / step)
        return (0...count).map { index -> String in
            let lat = start.0 + Double(index) * step / Geo.metersPerDegreeLatitude
            return "<\(tag) lat=\"\(lat)\" lon=\"\(start.1)\"/>"
        }.joined()
    }

    // MARK: GPX

    func testTrackPointsWinOverWaypointsAndTheTrackNameIsKept() throws {
        let data = gpx("<wpt lat=\"1\" lon=\"1\"/><wpt lat=\"2\" lon=\"2\"/><trk><name>Ridge loop</name><trkseg>"
                       + line(from: (36.0, -94.0), meters: 500) + "</trkseg></trk>")
        let route = try GPXReader.read(data, fallbackName: "file")
        XCTAssertEqual(route.name, "Ridge loop")
        XCTAssertEqual(route.lengthMeters, 500, accuracy: 1)
        XCTAssertEqual(route.points.first?.latitude ?? 0, 36.0, accuracy: 1e-9)
    }

    func testGPX10FileNameSurvivesImport() throws {
        let data = Data("""
        <gpx xmlns="http://www.topografix.com/GPX/1/0" version="1.0" creator="Test">
            <name>Ridge loop</name>
            <trk><trkseg>\(line(from: (36, -94), meters: 300))</trkseg></trk>
        </gpx>
        """.utf8)
        XCTAssertEqual(try GPXReader.read(data, fallbackName: "export").name, "Ridge loop")
    }

    func testBlankMetadataDoesNotHideTheTrackName() throws {
        let data = gpx("<metadata><name>  </name></metadata><trk><name>Ridge loop</name><trkseg>"
                       + line(from: (36, -94), meters: 300) + "</trkseg></trk>")
        XCTAssertEqual(try GPXReader.read(data, fallbackName: "export").name, "Ridge loop")
    }

    func testRoutePointsAndWaypointsAreFallbacks() throws {
        let route = try GPXReader.read(gpx("<rte>" + line(from: (36, -94), meters: 300, tag: "rtept") + "</rte>"), fallbackName: "file")
        XCTAssertEqual(route.name, "file")
        XCTAssertEqual(route.lengthMeters, 300, accuracy: 1)
        let waypoints = try GPXReader.read(gpx(line(from: (36, -94), meters: 300, tag: "wpt")), fallbackName: "w")
        XCTAssertEqual(waypoints.lengthMeters, 300, accuracy: 1)
    }

    func testBadCoordinatesAreDroppedAndCloseOnesThinned() throws {
        let body = "<trk><trkseg><trkpt lat=\"nan\" lon=\"1\"/><trkpt lat=\"95\" lon=\"1\"/>"
            + line(from: (36, -94), meters: 200, step: 1) + "</trkseg></trk>"
        let route = try GPXReader.read(gpx(body), fallbackName: "f")
        XCTAssertEqual(route.lengthMeters, 200, accuracy: 1)
        XCTAssertLessThanOrEqual(route.points.count, 42)
    }

    func testUnusableFilesAreRejected() {
        XCTAssertThrowsError(try GPXReader.read(Data("not xml".utf8), fallbackName: "f"))
        XCTAssertThrowsError(try GPXReader.read(gpx("<trk><trkseg><trkpt lat=\"36\" lon=\"-94\"/></trkseg></trk>"), fallbackName: "f")) {
            XCTAssertEqual($0 as? RouteImportError, .noPoints)
        }
        XCTAssertThrowsError(try GPXReader.read(gpx("<trk><trkseg>" + line(from: (36, -94), meters: 60) + "</trkseg></trk>"), fallbackName: "f")) {
            XCTAssertEqual($0 as? RouteImportError, .tooShort)
        }
        XCTAssertThrowsError(try GPXReader.read(Data(count: GPXReader.maximumBytes + 1), fallbackName: "f")) {
            XCTAssertEqual($0 as? RouteImportError, .tooLarge)
        }
    }

    func testValidPointsDoNotRescueTruncatedOrNonGPXXML() {
        let points = line(from: (36, -94), meters: 300)
        let malformed = Data("<gpx><trk><trkseg>\(points)".utf8)
        XCTAssertThrowsError(try GPXReader.read(malformed, fallbackName: "broken")) {
            XCTAssertEqual($0 as? RouteImportError, .unreadable)
        }
        let notGPX = Data("<root><trk><trkseg>\(points)</trkseg></trk></root>".utf8)
        XCTAssertThrowsError(try GPXReader.read(notGPX, fallbackName: "other XML")) {
            XCTAssertEqual($0 as? RouteImportError, .unreadable)
        }
    }

    func testGPXSegmentsCanRejoinButMustNotInventAConnectingRoad() throws {
        let first = line(from: (36, -94), meters: 200)
        let end = 36 + 200 / Geo.metersPerDegreeLatitude
        let second = line(from: (end, -94), meters: 200)
        let contiguous = gpx("<trk><trkseg>" + first + "</trkseg><trkseg>" + second + "</trkseg></trk>")
        let route = try GPXReader.read(contiguous, fallbackName: "contiguous")
        XCTAssertEqual(route.lengthMeters, 400, accuracy: 1)

        let distant = line(from: (end + 100 / Geo.metersPerDegreeLatitude, -94), meters: 200)
        let disconnected = gpx("<trk><trkseg>" + first + "</trkseg><trkseg>" + distant + "</trkseg></trk>")
        XCTAssertThrowsError(try GPXReader.read(disconnected, fallbackName: "disconnected")) {
            XCTAssertEqual($0 as? RouteImportError, .disconnected)
        }
        let separateTracks = gpx("<trk><trkseg>" + first + "</trkseg></trk><trk><trkseg>" + distant + "</trkseg></trk>")
        XCTAssertThrowsError(try GPXReader.read(separateTracks, fallbackName: "separate tracks")) {
            XCTAssertEqual($0 as? RouteImportError, .disconnected)
        }
    }

    func testWorldSpanningGPXIsRejectedBeforeIndexing() {
        let a = RouteTrack.Point(latitude: -80, longitude: -170)
        let b = RouteTrack.Point(latitude: 80, longitude: 170)
        let route = RouteTrack(name: "not a road", points: [a, b])
        XCTAssertNotNil(RouteIndex.validationError(route))
        // A tiny input previously attempted billions of cell allocations. Never construct that rectangle.
        let index = RouteIndex(route: route)
        XCTAssertFalse(index.isUsable)
        XCTAssertNil(index.project(latitude: 0, longitude: 0))
        let data = gpx("<trk><trkseg><trkpt lat=\"-80\" lon=\"-170\"/><trkpt lat=\"80\" lon=\"170\"/></trkseg></trk>")
        XCTAssertThrowsError(try GPXReader.read(data, fallbackName: "world"))
    }

    func testSparsePointsAndDateLineJumpsAreRejected() {
        let sparse = gpx("<rte><rtept lat=\"36\" lon=\"-94\"/><rtept lat=\"36.2\" lon=\"-94\"/></rte>")
        XCTAssertThrowsError(try GPXReader.read(sparse, fallbackName: "sparse")) {
            XCTAssertEqual($0 as? RouteImportError, .oversparse)
        }
        let dateLine = gpx("<trk><trkseg><trkpt lat=\"52\" lon=\"179.999\"/><trkpt lat=\"52\" lon=\"-179.999\"/></trkseg></trk>")
        XCTAssertThrowsError(try GPXReader.read(dateLine, fallbackName: "date line"))
    }

    func testAggregateCellBudgetRejectsSmallPathologicalInput() {
        // At high latitude, longitude cells cover little distance: many overlapping bounding boxes
        // are possible with valid short segments. Only 501 points, each segment under 10 km.
        let a = RouteTrack.Point(latitude: 80, longitude: 0)
        let b = RouteTrack.Point(latitude: 80.04, longitude: 0.4)
        let points = (0...500).map { $0.isMultiple(of: 2) ? a : b }
        let route = RouteTrack(name: "many overlapping boxes", points: points)
        XCTAssertLessThan(route.lengthMeters, RouteIndex.maximumRouteMeters)
        XCTAssertEqual(RouteIndex.validationError(route), .tooComplex)
        XCTAssertFalse(RouteIndex(route: route).isUsable)
    }

    func testDenseLongRouteRemainsSupported() throws {
        let data = gpx("<trk><trkseg>" + line(from: (36, -94), meters: 300_000, step: 150) + "</trkseg></trk>")
        let route = try GPXReader.read(data, fallbackName: "long")
        XCTAssertGreaterThan(route.lengthMeters, 299_000)
        XCTAssertTrue(RouteIndex(route: route).isUsable)
    }

    func testComputeGenerationRejectsOldSameRouteCruiseChanges() {
        var generation = BriefComputationGeneration()
        let old = generation.begin()
        let latest = generation.begin()
        XCTAssertFalse(generation.isCurrent(old))
        XCTAssertTrue(generation.isCurrent(latest))
        generation.invalidate() // e.g. navigating away before the task returned
        XCTAssertFalse(generation.isCurrent(latest))
    }

    func testExternalEntitiesAreNeverResolved() throws {
        let data = Data("""
        <?xml version="1.0"?><!DOCTYPE gpx [<!ENTITY x SYSTEM "file:///etc/passwd">]>
        <gpx version="1.1"><metadata><name>&x;</name></metadata><trk><trkseg>\(line(from: (36, -94), meters: 300))</trkseg></trk></gpx>
        """.utf8)
        let route = try? GPXReader.read(data, fallbackName: "safe")
        XCTAssertFalse(route?.name.contains("root") ?? false)
    }

    func testRouteIndexProjectsOntoTheNearestSegment() throws {
        let route = try GPXReader.read(gpx("<trk><trkseg>" + line(from: (36, -94), meters: 1000) + "</trkseg></trk>"), fallbackName: "f")
        let index = RouteIndex(route: route)
        let east = 12 / Geo.metersPerDegreeLongitude(36)
        let projection = try XCTUnwrap(index.project(latitude: 36 + 400 / Geo.metersPerDegreeLatitude, longitude: -94 + east))
        XCTAssertEqual(projection.offsetMeters, 12, accuracy: 0.5)
        XCTAssertEqual(projection.alongMeters, 400, accuracy: 1)
        XCTAssertNil(index.project(latitude: 37, longitude: -94))
    }

    // MARK: Forecast

    private func curve(_ id: String, radius: Double, road: String = "Test Rd") -> Curve {
        Curve(id: id, county: "Test", roadName: road, surface: .paved, radiusFeet: radius, deflectionDegrees: 60,
              qualityFlags: "", roadClass: "County", closedLoop: false, latitude: 0, longitude: 0,
              minLatitude: 0, maxLatitude: 0, minLongitude: 0, maxLongitude: 0, coordinates: [])
    }

    private func bend(_ id: String, radius: Double, at entry: Double, length: Double = 60, road: String = "Test Rd") -> RouteBend {
        RouteBend(curve: curve(id, radius: radius, road: road), entryMeters: entry, exitMeters: entry + length, forward: true)
    }

    /// Two bends with the same radius: one after open road, one right behind a much sharper bend.
    func testEquallySharpBendsAreForecastFromWhatComesBeforeThem() {
        let bends = [
            bend("open", radius: 222, at: 1500),
            bend("hairpin", radius: 92, at: 3000, length: 75),
            bend("behind", radius: 222, at: 3095, road: "Other Rd"),
        ]
        let brief = BendAhead.forecast(bends, routeName: "t", routeMeters: 4000, settings: BendAhead.Settings())
        let open = try! XCTUnwrap(brief.forecast(id: "open"))
        let behind = try! XCTUnwrap(brief.forecast(id: "behind"))
        XCTAssertEqual(open.adviceMPH, behind.adviceMPH, "same radius and surface give the same spoken advice")
        XCTAssertEqual(open.arrivalMPH, 55, accuracy: 0.01)
        XCTAssertLessThan(behind.arrivalMPH, 25)
        XCTAssertEqual(open.cue, .own)
        XCTAssertEqual(behind.cue, .quiet)
        XCTAssertTrue(open.priority)
        XCTAssertFalse(behind.priority)
        XCTAssertLessThan(open.rank, behind.rank)
        if case .afterBend(let gap, let previous, let advice) = behind.leadIn {
            XCTAssertEqual(gap, 20, accuracy: 0.01)
            XCTAssertEqual(previous, "hairpin")
            XCTAssertEqual(advice, brief.forecast(id: "hairpin")?.adviceMPH)
        } else {
            XCTFail("expected an after-bend lead-in, got \(behind.leadIn)")
        }
        XCTAssertEqual(open.leadIn, .routeStart(meters: 1500))
    }

    func testTheBriefSpeaksTheEnginesOwnAdviceNumber() {
        for radius in [60.0, 99, 150, 222, 300, 450, 600] {
            let brief = BendAhead.forecast([bend("b", radius: radius, at: 800)], routeName: "t", routeMeters: 2000,
                                           settings: BendAhead.Settings())
            XCTAssertEqual(brief.bends.first?.adviceMPH, advisorySpeedMPH(screeningRange(radiusFeet: radius, surface: .paved)))
        }
    }

    func testGroupingFollowsTheEnginesStretchRule() {
        let bends = [bend("a", radius: 150, at: 1000), bend("b", radius: 160, at: 1150), bend("c", radius: 400, at: 3000)]
        let brief = BendAhead.forecast(bends, routeName: "t", routeMeters: 4000, settings: BendAhead.Settings())
        XCTAssertEqual(brief.forecast(id: "a")?.cue, .leadsGroup(count: 2))
        XCTAssertEqual(brief.forecast(id: "b")?.cue, .coveredBy(id: "a"))
        XCTAssertEqual(brief.forecast(id: "c")?.cue, .own)
    }

    func testCruiseSettingIsClampedAndNeverLearned() {
        var settings = BendAhead.Settings()
        settings.cruiseMPH = 400
        let brief = BendAhead.forecast([bend("a", radius: 200, at: 2000)], routeName: "t", routeMeters: 3000, settings: settings)
        XCTAssertEqual(brief.bends.first?.arrivalMPH ?? 0, BendAhead.Settings.cruiseRange.upperBound, accuracy: 0.01)
    }

    func testAtMostThreePrioritiesAndOnlyWithARealPaceChange() {
        let bends = (0..<6).map { bend("b\($0)", radius: 150, at: Double($0) * 2000 + 1000) }
        let brief = BendAhead.forecast(bends, routeName: "t", routeMeters: 14000, settings: BendAhead.Settings())
        XCTAssertEqual(brief.priority.count, BendAhead.priorityCount)
        XCTAssertEqual(Set(brief.bends.map(\.rank)), Set(1...6))
        var slow = BendAhead.Settings()
        slow.cruiseMPH = 25
        let gentle = BendAhead.forecast([bend("g", radius: 600, at: 1000)], routeName: "t", routeMeters: 2000, settings: slow)
        XCTAssertTrue(gentle.priority.isEmpty)
    }

    // MARK: The two-bend demo on the bundled map

    func testDemoRouteShowsTwoEquallySharpBendsWithDifferentForecasts() throws {
        let store = try bundledStore()
        let brief = BendAhead.brief(route: try demoRoute(), store: store, settings: BendAhead.Settings())
        let open = try XCTUnwrap(brief.forecast(id: "007-6676-7198"))
        let behind = try XCTUnwrap(brief.forecast(id: "007-6676-7200"))
        XCTAssertEqual(open.curve.radiusFeet, behind.curve.radiusFeet, accuracy: 3)
        XCTAssertEqual(open.adviceMPH, behind.adviceMPH)
        XCTAssertEqual(open.cue, .own)
        XCTAssertFalse(behind.cue.expectsSpeech)
        XCTAssertTrue(open.priority)
        XCTAssertFalse(behind.priority)
        if case .openRoad(let gap) = open.leadIn { XCTAssertGreaterThan(gap, 1000) } else { XCTFail("\(open.leadIn)") }
        if case .afterBend(let gap, let previous, _) = behind.leadIn {
            XCTAssertLessThan(gap, 40)
            XCTAssertEqual(previous, "007-6676-7199")
        } else {
            XCTFail("\(behind.leadIn)")
        }
    }

    // MARK: Recap

    func testRecapCountsOneGroupedCueAndCreditsBothBends() {
        let bends = [bend("a", radius: 150, at: 1000), bend("b", radius: 160, at: 1150)]
        let brief = BendAhead.forecast(bends, routeName: "t", routeMeters: 2000, settings: BendAhead.Settings())
        XCTAssertEqual(brief.expectedCues, 1)
        var cues = CueLog()
        cues.note(prompt: .speak, spokenLine: "Curves ahead.", warned: ["a", "b"], played: true)
        let passes = bends.map { RecapPass(curveID: $0.id, spoke: $0.id == "a", effectiveMPH: 45, rangeLowMPH: 21) }
        let recap = TripRecap.make(brief: brief, passes: passes, cues: cues, passengerTrip: false)
        XCTAssertEqual(recap.forecastCues, brief.expectedCues)
        XCTAssertEqual(recap.actualCuedOnRoute, 1)
        XCTAssertEqual(recap.bends.map(\.outcome), [.cuedAsForecast, .cuedAsForecast])
    }

    func testRecapCountsRepeatCuesAndClassifiesEachGroupOnce() {
        let brief = BendAhead.forecast([bend("a", radius: 150, at: 1000)], routeName: "t", routeMeters: 2000,
                                      settings: BendAhead.Settings())
        var cues = CueLog()
        for _ in 0..<2 {
            cues.note(prompt: .speak, spokenLine: "Curve ahead.", warned: ["a"], played: true)
        }
        cues.note(prompt: .speak, spokenLine: "Curves ahead.", warned: ["other", "a"], played: true)
        cues.note(prompt: .speak, spokenLine: "Curves ahead.", warned: ["x", "y"], played: true)
        cues.note(prompt: .speak, spokenLine: "Sharp turn ahead.", warned: [], played: true)
        let recap = TripRecap.make(brief: brief, passes: [], cues: cues, passengerTrip: false)
        XCTAssertEqual(recap.actualCuedOnRoute, 3)
        XCTAssertEqual(recap.offRouteCues, 1)
        XCTAssertEqual(recap.cueCount, recap.actualCuedOnRoute + recap.offRouteCues + recap.sharpTurnCautions)
    }

    func testRecapCountsHonestMissesAndOffRouteCues() {
        let bends = [bend("a", radius: 150, at: 1000), bend("b", radius: 150, at: 3000),
                     bend("c", radius: 150, at: 5000), bend("d", radius: 600, at: 5100, road: "Side")]
        var brief = BendAhead.forecast(bends, routeName: "t", routeMeters: 6000, settings: BendAhead.Settings())
        brief.bends[3].cue = .quiet
        var cues = CueLog()
        cues.note(prompt: .speak, spokenLine: "Slow to 21 mph for the curve ahead.", warned: ["a"], played: true)
        cues.note(prompt: .speak, spokenLine: "Slow to 30 mph for the curve ahead.", warned: ["elsewhere"], played: true)
        cues.note(prompt: .speak, spokenLine: "Slow to 21 mph for the curve ahead.", warned: ["c"], played: false)
        cues.note(prompt: .speak, spokenLine: "Sharp turn ahead.", warned: [], played: true)
        let passes = [
            RecapPass(curveID: "a", spoke: true, effectiveMPH: 50, rangeLowMPH: 21),
            RecapPass(curveID: "b", spoke: false, effectiveMPH: 45, rangeLowMPH: 21),
            RecapPass(curveID: "d", spoke: false, effectiveMPH: 20, rangeLowMPH: 37),
        ]
        let recap = TripRecap.make(brief: brief, passes: passes, cues: cues, passengerTrip: false)
        let outcomes = Dictionary(uniqueKeysWithValues: recap.bends.map { ($0.id, $0.outcome) })
        XCTAssertEqual(outcomes["a"], .cuedAsForecast)
        XCTAssertEqual(outcomes["b"], .missed(passMPH: 45, thresholdMPH: 21, previousCuedID: "a"))
        XCTAssertEqual(outcomes["c"], .notReached, "a cue that was not played does not count")
        XCTAssertEqual(outcomes["d"], .quietAsForecast)
        XCTAssertEqual(recap.misses.map(\.id), ["b"])
        XCTAssertEqual(recap.differences.first?.id, "b", "misses are listed first")
        XCTAssertEqual(recap.offRouteCues, 1)
        XCTAssertEqual(recap.cueCount, 3)
        XCTAssertEqual(recap.sharpTurnCautions, 1)
        XCTAssertEqual(recap.priorityReached, 2)
        XCTAssertEqual(recap.priorityCued, 1)
    }

    func testRecapSaysSlowerWhenTheDriverWasAlreadyUnderTheTrigger() {
        let brief = BendAhead.forecast([bend("a", radius: 150, at: 1000)], routeName: "t", routeMeters: 2000, settings: BendAhead.Settings())
        let recap = TripRecap.make(brief: brief, passes: [RecapPass(curveID: "a", spoke: false, effectiveMPH: 18, rangeLowMPH: 21)],
                                   cues: CueLog(), passengerTrip: false)
        XCTAssertEqual(recap.bends.first?.outcome, .quietBecauseSlower(passMPH: 18, thresholdMPH: 21))
        XCTAssertTrue(recap.misses.isEmpty)
    }

    // MARK: Live alerts untouched

    /// The recap reads updates after `TripEngine.handle` returns. Driving the demo route with and without
    /// the collector must speak the same lines at the same fixes.
    func testCollectingTheRecapDoesNotChangeASingleSpokenLine() throws {
        let store = try bundledStore()
        let route = try demoRoute()
        func drive(collect: Bool) throws -> [String] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("recap-parity-\(UUID().uuidString).sqlite")
            defer { try? FileManager.default.removeItem(at: url) }
            let engine = TripEngine(store: store, passLog: try PassLog(databaseURL: url), speech: SilentPrompt())
            var cues = CueLog()
            if collect {
                engine.onHandled = { update, _ in
                    cues.note(prompt: update.prompt, spokenLine: update.spokenLine, warned: update.warnedCurves.map(\.curveID), played: true)
                }
            }
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
            var lines: [String] = []
            var along = 0.0
            var second = 0.0
            while along <= route.lengthMeters {
                let here = route.point(atMeters: along)
                let moment = start.addingTimeInterval(second)
                let update = engine.handle(
                    fix: LocationFix(latitude: here.latitude, longitude: here.longitude, speedMps: 15, speedAccuracyMps: 1,
                                     courseDegrees: BendAhead.courseDegrees(on: route, atMeters: along),
                                     horizontalAccuracyMeters: 5, timestamp: moment),
                    braking: false, now: moment)
                if update.prompt == .speak, let line = update.spokenLine { lines.append("\(Int(second)) \(line)") }
                along += 15
                second += 1
            }
            engine.endTrip()
            if collect { XCTAssertEqual(cues.cueCount, lines.count) }
            return lines
        }
        let plain = try drive(collect: false)
        XCTAssertFalse(plain.isEmpty)
        XCTAssertEqual(try drive(collect: true), plain)
    }
}

private final class SilentPrompt: PromptPlaying {
    func speakWarning(_ line: String) throws {}
}
