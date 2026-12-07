import XCTest

/// Simulated drives. Each test plays a GPX through the simulator's location (the real Core Location path, driven by
/// `simctl location start` on the host agent) while the app runs a trip, then compares what the app spoke with the
/// engine's own answer for the same route (build/ws18/reference/<route>.json, written by GPXReferenceTests).
final class DriveReplayUITests: RydARUITestCase {
    struct Warning {
        let line: String
        let curve: String
        let distance: Double
        let latitude: Double
        let longitude: Double
        let mph: Double
    }

    static func gpxPath(_ route: String) -> String {
        FileManager.default.fileExists(atPath: Repo.url("fixtures/\(route).gpx").path) ? "fixtures/\(route).gpx" : (FileManager.default.fileExists(atPath: Repo.url("fixtures/system/\(route).gpx").path) ? "fixtures/system/\(route).gpx" : "fixtures/synthetic/\(route).gpx")
    }

    /// First waypoint and the seconds the route takes at `speed`.
    static func routeInfo(_ route: String, speed: Double) -> (start: (Double, Double), seconds: Double) {
        let text = (try? String(contentsOf: Repo.url(gpxPath(route)), encoding: .utf8)) ?? ""
        var points: [(Double, Double)] = []
        for chunk in text.components(separatedBy: "<wpt ").dropFirst() {
            guard let lat = chunk.components(separatedBy: "lat=\"").dropFirst().first?.components(separatedBy: "\"").first,
                  let lon = chunk.components(separatedBy: "lon=\"").dropFirst().first?.components(separatedBy: "\"").first,
                  let a = Double(lat), let b = Double(lon) else { continue }
            points.append((a, b))
        }
        var meters = 0.0
        for index in 1..<max(points.count, 1) {
            let dy = (points[index].0 - points[index - 1].0) * 111_320
            let dx = (points[index].1 - points[index - 1].1) * 111_320 * cos(points[index].0 * .pi / 180)
            meters += (dx * dx + dy * dy).squareRoot()
        }
        return (points.first ?? (0, 0), meters / speed)
    }

    private func number(_ any: Any?) -> Double { (any as? NSNumber)?.doubleValue ?? .nan }

    /// Plays one route and returns the warnings the app spoke, in order, plus the screen labels it showed.
    @discardableResult
    func drive(route: String, speed: Double, mode: String = "adult", flags: [String] = [], reset: Bool = true, prepare: (() -> Void)? = nil,
               verifyEndpoint: Bool = false) -> (warnings: [Warning], notices: [String], labels: Set<String>, fixes: Int) {
        let info = Self.routeInfo(route, speed: speed)
        HostAgent.privacy("grant")
        HostAgent.setLocation(info.start.0, info.start.1)
        launch(reset: reset, extra: flags)
        prepare?()
        startTrip(as: mode)
        require("pauseTrip", timeout: 45)
        pause(2)

        HostAgent.call("/events/open", ["name": "\(route)-\(mode)"])
        let interval = 1.0
        let played = HostAgent.call("/location/start", ["route": route, "speed": "\(speed)", "interval": "\(interval)"])
        XCTAssertEqual(played["ok"] as? Bool, true, "simctl could not play \(route): \(played)")
        let pointCount = played["points"] as? Int ?? 0
        let endpoint = played["last"] as? [Double] ?? []
        XCTAssertGreaterThan(pointCount, 1, "No waypoint count returned for \(route)")
        XCTAssertEqual(endpoint.count, 2, "No end coordinate returned for \(route)")

        var seen = Set<String>()
        var curve: [[String: Any]] = []
        var notices: [String] = []
        var labels = Set<String>()
        let playbackBudget = verifyEndpoint ? max(info.seconds, Double(pointCount) * interval) + 30 : info.seconds + 20
        let deadline = Date().addingTimeInterval(playbackBudget)
        var lastFix = 0
        var endDistance = Double.infinity
        while Date() < deadline {
            let state = probe()
            lastFix = state["fixes"] as? Int ?? lastFix
            for event in state["events"] as? [[String: Any]] ?? [] {
                let key = "\(event["type"] ?? "")|\(event["t"] ?? "")|\(event["line"] ?? "")"
                guard seen.insert(key).inserted else { continue }
                if event["type"] as? String == "curve" { curve.append(event) }
                if event["type"] as? String == "notice", let line = event["line"] as? String { notices.append(line) }
            }
            let readout = el("driveReadout")
            if readout.exists, !readout.label.isEmpty { labels.insert(readout.label) }
            if verifyEndpoint, endpoint.count == 2, let last = state["last"] as? [String: Any] {
                let north = (number(last["lat"]) - endpoint[0]) * 111_320
                let east = (number(last["lon"]) - endpoint[1]) * 111_320 * cos(endpoint[0] * .pi / 180)
                let distance = hypot(north, east)
                if distance.isFinite { endDistance = min(endDistance, distance) }
            }
            if endDistance <= 15 { break }
            pause(0.7)
        }
        HostAgent.clearLocation()

        var warnings: [Warning] = []
        for event in curve {
            let line: String = event["line"] as? String ?? ""
            let curveID: String = event["curve"] as? String ?? ""
            warnings.append(Warning(line: line, curve: curveID, distance: number(event["distanceM"]),
                                    latitude: number(event["lat"]), longitude: number(event["lon"]), mph: number(event["mph"])))
        }
        snap("drive-\(route)-\(mode)-end")
        var record: [String: Any] = [:]
        record["route"] = route
        record["mode"] = mode
        record["speed_mps"] = speed
        record["fixes"] = lastFix
        record["seconds"] = info.seconds
        record["playback_budget_seconds"] = playbackBudget
        if endDistance.isFinite { record["closest_to_endpoint_m"] = endDistance }
        record["warnings"] = curve
        record["notices"] = notices
        record["labels"] = Array(labels).sorted()
        Repo.writeJSON(record, to: "build/ws18/observed/\(route)-\(mode).json")
        if verifyEndpoint {
            XCTAssertLessThanOrEqual(endDistance, 15, "Incomplete simulator playback for \(route): never got within 15 m of its end. Closest: \(endDistance) m, \(lastFix) fixes")
        }
        XCTAssertGreaterThan(lastFix, Int(info.seconds / 2), "The app handled only \(lastFix) fixes for a \(Int(info.seconds)) s route")
        return (warnings, notices, labels, lastFix)
    }

    func finishTrip() {
        let pauseButton = app.buttons["pauseTrip"]
        guard pauseButton.exists else { return }
        let end = app.buttons["endTrip"]
        for _ in 0..<3 where !end.exists {
            if pauseButton.label == "Pause" {
                scrollIntoView(pauseButton)
                pauseButton.tap()
            }
            if end.waitForExistence(timeout: 3) { break }
        }
        XCTAssertTrue(end.waitForExistence(timeout: 5), "End trip did not appear after Pause; pause button: \(pauseButton.label)")
        end.tap()
        tap("debriefDone", timeout: 30)
    }

    private func referenceIndices(_ reference: [String], in observed: [String]) -> [Int]? {
        var indices: [Int] = []
        for (index, line) in observed.enumerated() where indices.count < reference.count {
            if line == reference[indices.count] { indices.append(index) }
        }
        return indices.count == reference.count ? indices : nil
    }

    func testHostedComparisonAllowsOnlyAdditionsToTheReference() {
        let first = "Slow to 14 mph for the curve ahead."
        let second = "Curves ahead for the next 550 feet, keep it under 17 mph."
        let third = "Slow to 19 mph for the curve ahead."
        let reference = [first, second, third]
        XCTAssertEqual(referenceIndices(reference, in: [first, "Sharp turn ahead. Slow down.", second, third]), [0, 2, 3])
        XCTAssertNil(referenceIndices(reference, in: [first, third]))
        XCTAssertNil(referenceIndices(reference, in: [first, second.replacingOccurrences(of: "17 mph", with: "18 mph"), third]))
        XCTAssertNil(referenceIndices(reference, in: [first, second.replacingOccurrences(of: "550 feet", with: "600 feet"), third]))
        XCTAssertNil(referenceIndices(reference, in: [second, first, third]))
    }

    /// Each reference cue must still occur in order, verbatim, and at nearly the same place.
    func compare(_ route: String, _ observed: [Warning], speed: Double) {
        guard let reference = Repo.readJSON("build/ws18/reference/\(route).json"),
              let expected = reference["warnings"] as? [[String: Any]] else {
            return XCTFail("No reference for \(route). Run GPXReferenceTests first so build/ws18/reference exists.")
        }
        let lines = expected.compactMap { $0["line"] as? String }
        let observedLines = observed.map(\.line)
        guard lines.count == expected.count, let indices = referenceIndices(lines, in: observedLines) else {
            return XCTFail("\(route): missing, changed, or out-of-order reference cue. Expected: \(lines). Observed: \(observedLines)")
        }
        let matched = Set(indices)
        let additional = observed.indices.filter { !matched.contains($0) }.map { index in
            let warning = observed[index]
            return ["index": index + 1, "line": warning.line, "curve": warning.curve] as [String: Any]
        }
        if !additional.isEmpty {
            print("RYDAR-DRIVE-ADDITIONS \(route): \(additional)")
            Repo.writeJSON(["route": route, "additional": additional], to: "build/ws18/observed/\(route)-additional-cues.json")
        }
        let tolerance = 12 * speed
        for (index, pair) in zip(indices.map { observed[$0] }, expected).enumerated() {
            let wanted = number(pair.1["distanceM"])
            XCTAssertEqual(pair.0.distance, wanted, accuracy: tolerance, "\(route) warning \(index + 1): distance to curve \(pair.0.distance) m vs reference \(wanted) m")
            if let id = pair.1["curve"] as? String { XCTAssertEqual(pair.0.curve, id, "\(route) warning \(index + 1): curve id") }
            let mph = number(pair.1["mph"])
            XCTAssertEqual(pair.0.mph, mph, accuracy: 4, "\(route) warning \(index + 1): measured speed at the warning")
        }
    }

    // MARK: Arkansas fixtures

    func testOldWireApproachAsDriver() throws {
        let result = drive(route: "old-wire-approach", speed: 10)
        let expect = try XCTUnwrap(Repo.readJSON("fixtures/old-wire-approach.expect.json"))
        XCTAssertEqual(result.warnings.first?.line, try XCTUnwrap(expect["spoken_line"] as? String))
        XCTAssertEqual(result.warnings.first?.curve, expect["curve_id"] as? String)
        compare("old-wire-approach", result.warnings, speed: 10)
        XCTAssertTrue(result.labels.contains { $0.contains("mph") }, "The drive screen never showed an advisory speed: \(result.labels)")
        finishTrip()
    }

    func testOldWireApproachAsTeenHearsTheSameLine() throws {
        let result = drive(route: "old-wire-approach", speed: 10, mode: "under18")
        let expect = try XCTUnwrap(Repo.readJSON("fixtures/old-wire-approach.expect.json"))
        XCTAssertEqual(result.warnings.first?.line, try XCTUnwrap(expect["spoken_line"] as? String))
        finishTrip()
    }

    func testOldWireApproachAsPassengerIsSilent() throws {
        let result = drive(route: "old-wire-approach", speed: 10, mode: "passenger")
        XCTAssertTrue(result.warnings.isEmpty, "Passenger mode must not speak: \(result.warnings.map(\.line))")
        finishTrip()
    }

    func testHadenRoadFourCurves() throws {
        let result = drive(route: "haden-rd", speed: 15, verifyEndpoint: true)
        XCTAssertEqual(result.warnings.compactMap { WarningTranscript.advisoryMPH($0.line) }.sorted(), [10, 12, 13, 17],
                       "Haden Rd has four curves. The advisory speeds the app spoke should be 10, 12, 13 and 17 mph: \(result.warnings.map(\.line))")
        finishTrip()
    }

    // MARK: Other states (shipping national resource)

    private let whole = ["-rydar.offlineUS", "YES"]

    func testWashingtonDCMorrowDrive() throws {
        let result = drive(route: "dc-morrow-drive-northwest", speed: 12, flags: whole)
        compare("dc-morrow-drive-northwest", result.warnings, speed: 12)
        XCTAssertGreaterThanOrEqual(result.warnings.count, 1)
        finishTrip()
    }

    func testWashingtonDCSycamoreStreet() throws {
        let result = drive(route: "dc-sycamore-street", speed: 12, flags: whole)
        compare("dc-sycamore-street", result.warnings, speed: 12)
        XCTAssertGreaterThanOrEqual(result.warnings.count, 1)
        finishTrip()
    }

    func testRhodeIslandSandPondRoad() throws {
        let result = drive(route: "ri-sand-pond-road", speed: 12, flags: whole)
        compare("ri-sand-pond-road", result.warnings, speed: 12)
        XCTAssertGreaterThanOrEqual(result.warnings.count, 1)
        finishTrip()
    }

    func testRhodeIslandPoppinJohnLane() throws {
        let result = drive(route: "ri-poppin-john-lane", speed: 12, flags: whole)
        compare("ri-poppin-john-lane", result.warnings, speed: 12)
        XCTAssertGreaterThanOrEqual(result.warnings.count, 1)
        finishTrip()
    }

    /// Download the Oklahoma pack from the local server, then drive its curve: the pack is used for real.
    func testOklahomaDownloadedPackThenDrive() throws {
        let info = Self.routeInfo("ok-north-shartel-avenue", speed: 12)
        HostAgent.privacy("grant")
        HostAgent.setLocation(info.start.0, info.start.1)
        launch(extra: PacksAndOfflineUITests.manifestArguments)
        require("statePackPrompt", timeout: 90)
        tap("downloadStatePack")
        waitForStartTrip()
        app.terminate()

        let result = drive(route: "ok-north-shartel-avenue", speed: 12, flags: PacksAndOfflineUITests.manifestArguments, reset: false)
        let reference = try XCTUnwrap(Repo.readJSON("build/ws18/reference/ok-north-shartel-avenue.json"))
        let expected = try XCTUnwrap(reference["warnings"] as? [[String: Any]])
        XCTAssertEqual(expected.compactMap { $0["line"] as? String }.compactMap(WarningTranscript.advisoryMPH), [15, 16])
        let first = try XCTUnwrap(result.warnings.first, "No Oklahoma warning was spoken")
        let speeds = result.warnings.compactMap { WarningTranscript.advisoryMPH($0.line) }
        XCTAssertEqual(speeds.count, result.warnings.count)
        XCTAssertTrue(speeds.allSatisfy { $0 <= 16 })
        XCTAssertEqual(speeds.first, 15)
        XCTAssertEqual(first.curve, expected.first?["curve"] as? String)
        XCTAssertEqual(first.mph, number(expected.first?["mph"]), accuracy: 4)

        // This fixture approaches both curves southbound; latitude orders the first cues
        // independent of the number and cadence of simulator fixes. Allow only rounding noise.
        let roundingDegrees = 0.00002
        let firstReference = number(try XCTUnwrap(expected.first)["lat"])
        XCTAssertGreaterThanOrEqual(first.latitude + roundingDegrees, firstReference, "Initial Oklahoma warning arrived late")
        if let groupRange = WarningTranscript.groupedRangeMeters(first.line) {
            XCTAssertEqual(speeds, [15])
            let geometry = try XCTUnwrap(reference["warnedCurveGeometry"] as? [String: [[Double]]])
            XCTAssertEqual(geometry.count, 2, "The reference must cover both Oklahoma bends")
            for (id, points) in geometry {
                let reach = try XCTUnwrap(points.map {
                    let north = ($0[0] - first.latitude) * 111_320
                    let east = ($0[1] - first.longitude) * 111_320 * cos(first.latitude * .pi / 180)
                    return hypot(north, east)
                }.max())
                XCTAssertGreaterThanOrEqual(groupRange + 1, reach, "Grouped cue does not cover \(id)")
            }
        } else {
            XCTAssertEqual(speeds, [15, 16])
            compare("ok-north-shartel-avenue", result.warnings, speed: 12)
            let second = try XCTUnwrap(result.warnings.dropFirst().first)
            let secondReference = number(try XCTUnwrap(expected.dropFirst().first)["lat"])
            XCTAssertGreaterThanOrEqual(second.latitude + roundingDegrees, secondReference, "Second Oklahoma warning arrived late")
        }
        finishTrip()
    }
}
