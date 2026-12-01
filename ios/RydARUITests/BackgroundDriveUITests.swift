import XCTest

final class BackgroundDriveUITests: RydARUITestCase {
    func testOldWireAdultRequestsTheGoldenWarningFromTheBackground() throws {
        let golden = try XCTUnwrap(Repo.readJSON("fixtures/old-wire-approach.expect.json"))
        let warnings = try drive("old-wire-approach", mode: "adult", speed: 10, full: true)
        XCTAssertEqual(warnings.compactMap { $0["line"] as? String }, [try XCTUnwrap(golden["spoken_line"] as? String)])
        XCTAssertEqual(warnings.compactMap { $0["curve"] as? String }, [try XCTUnwrap(golden["curve_id"] as? String)])
    }

    func testOldWireTeenRequestsTheGoldenWarningFromTheBackground() throws {
        let golden = try XCTUnwrap(Repo.readJSON("fixtures/old-wire-approach.expect.json"))
        let warnings = try drive("old-wire-approach", mode: "under18", speed: 10, full: true, coverSheet: true)
        XCTAssertEqual(warnings.compactMap { $0["line"] as? String }, [try XCTUnwrap(golden["spoken_line"] as? String)])
    }

    func testOldWirePassengerRemainsSilentInTheBackground() throws {
        XCTAssertTrue(try drive("old-wire-approach", mode: "passenger", speed: 10, full: true).isEmpty)
    }

    func testHadenRoadKeepsReceivingFixesFromTheBackground() throws { _ = try drive("haden-rd", speed: 15) }
    func testDCMorrowKeepsReceivingFixesFromTheBackground() throws { _ = try drive("dc-morrow-drive-northwest", national: true) }
    func testDCSycamoreKeepsReceivingFixesFromTheBackground() throws { _ = try drive("dc-sycamore-street", national: true) }
    func testRIBillingtonKeepsReceivingFixesFromTheBackground() throws { _ = try drive("ri-billington-avenue", national: true) }
    func testRIPoppinJohnKeepsReceivingFixesFromTheBackground() throws { _ = try drive("ri-poppin-john-lane", national: true) }
    func testDCGallowayKeepsReceivingFixesFromTheBackground() throws { _ = try drive("system/dc-galloway-street-northeast", national: true) }
    func testDCCookKeepsReceivingFixesFromTheBackground() throws { _ = try drive("system/dc-cook-drive-southeast", national: true) }
    func testRICaddyRockKeepsReceivingFixesFromTheBackground() throws { _ = try drive("system/ri-caddy-rock-road", national: true) }
    func testRISandPondKeepsReceivingFixesFromTheBackground() throws { _ = try drive("system/ri-sand-pond-road", national: true) }
    func testCorpusAlaskaKeepsReceivingFixesFromTheBackground() throws { try driveCorpus("ak-turnagain-arm-forward") }
    func testCorpusHawaiiKeepsReceivingFixesFromTheBackground() throws { try driveCorpus("hi-tantalus-forward") }
    func testCorpusOklahomaKeepsReceivingFixesFromTheBackground() throws { try driveCorpus("ok-talimena-forward") }

    private func driveCorpus(_ route: String) throws {
        try XCTSkipUnless(FileManager.default.isReadableFile(atPath: Repo.url("build/ws18/gpx/\(route).gpx").path),
                          "Generate the WS23-A corpus with corpus_routes.py --gpx-only --out build/ws18")
        _ = try drive(route, arkansasStart: true)
    }

    private func drive(_ route: String, mode: String = "adult", speed: Double = 12, national: Bool = false,
                       full: Bool = false, coverSheet: Bool = false, arkansasStart: Bool = false) throws -> [[String: Any]] {
        let info = DriveReplayUITests.routeInfo(arkansasStart ? "old-wire-approach" : route, speed: speed)
        XCTAssertGreaterThan(info.seconds, 8)
        XCTAssertEqual(HostAgent.call("/privacy", ["action": "grant", "bundle": Env.bundleID])["ok"] as? Bool, true)
        HostAgent.setLocation(info.start.0, info.start.1)
        launch(extra: national ? ["-rydar.offlineUS", "YES"] : [])
        startTrip(as: mode)
        require("pauseTrip")
        let name = "system-background-\(route.replacingOccurrences(of: "/", with: "-"))-\(mode)"
        let opened = HostAgent.call("/events/open", ["name": name])
        let log = URL(fileURLWithPath: try XCTUnwrap(opened["path"] as? String))

        XCUIDevice.shared.press(.home)
        let backgrounded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.isBackgrounded }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [backgrounded], timeout: 10), .completed)
        if coverSheet {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.002))
            let middle = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.65))
            top.press(forDuration: 0.05, thenDragTo: middle)
            snap("system-lock-screen-approximation")
            XCTAssertTrue(isBackgrounded)
        }
        let started = HostAgent.call("/location/start", ["route": route, "speed": "\(speed)", "interval": "1"])
        XCTAssertEqual(started["ok"] as? Bool, true, "\(started)")
        let startTime = try XCTUnwrap(HostAgent.call("/ping")["uptime"] as? Double)
        pause(full ? info.seconds + 5 : 10)
        XCTAssertTrue(isBackgrounded)
        let endTime = try XCTUnwrap(HostAgent.call("/ping")["uptime"] as? Double)
        let data = try String(contentsOf: log, encoding: .utf8)
        let events: [[String: Any]] = data.split(separator: "\n").compactMap { line in
            guard let payload = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let time = payload["host_t"] as? Double, time >= startTime + 1, time <= endTime else { return nil }
            return payload
        }
        let fixes = events.filter { $0["type"] as? String == "fix" }
        let movingFixes = fixes.filter { ($0["mph"] as? Double ?? 0) > 1 }
        XCTAssertGreaterThanOrEqual(movingFixes.count, 3, "\(route) did not deliver moving fixes while backgrounded")
        let warnings = events.filter { $0["type"] as? String == "curve" }.sorted { ($0["t"] as? Double ?? 0) < ($1["t"] as? Double ?? 0) }
        if coverSheet { XCUIDevice.shared.press(.home) }
        app.activate()
        require("pauseTrip")
        XCTAssertEqual(app.state, .runningForeground)
        print("WS23-B2 background route=\(route) mode=\(mode) seconds=\(endTime-startTime) movingFixes=\(movingFixes.count) warningRequests=\(warnings.count)")
        Repo.writeJSON(["route": route, "mode": mode, "backgroundSeconds": endTime - startTime,
                        "movingFixes": movingFixes.count, "warningRequests": warnings],
                       to: "build/ws18/observed/\(name).json")
        return warnings
    }

    private var isBackgrounded: Bool {
        let state = app.state
        return state == .runningBackground || state == .runningBackgroundSuspended
    }
}
