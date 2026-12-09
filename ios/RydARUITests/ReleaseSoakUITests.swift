import XCTest

final class ReleaseSoakUITests: RydARUITestCase {
    func testUnsignedReleaseSurvivesTwoHoursOfSimulatorPlayback() throws {
        let seconds = Int(ProcessInfo.processInfo.environment["RYDAR_SOAK_SECONDS"] ?? "") ?? 0
        try XCTSkipUnless(seconds >= 60, "Run the manual simulator soak job")
        let corpus = ProcessInfo.processInfo.environment["RYDAR_SOAK_CORPUS"] == "1"
        let memoryExperiment = ProcessInfo.processInfo.environment["RYDAR_WS24_MODE"] != nil
        let segments: [[String: Any]]
        let speed: Int
        if corpus {
            let plan = try XCTUnwrap(Repo.readJSON("build/ws18/gpx/soak-plan.json"))
            segments = try XCTUnwrap(plan["segments"] as? [[String: Any]])
            XCTAssertFalse(segments.isEmpty)
            XCTAssertEqual(plan["seconds"] as? Int, seconds)
            speed = try XCTUnwrap(plan["speed_mps"] as? Int)
        } else {
            let start = DriveReplayUITests.routeInfo("old-wire-approach", speed: 10).start
            segments = [["route": "soak-2h", "start_s": 0, "end_s": seconds, "first": [start.0, start.1]]]
            speed = 10
        }

        HostAgent.privacy("reset", service: "all")
        let first = try XCTUnwrap(segments.first?["first"] as? [Double])
        HostAgent.setLocation(first[0], first[1])
        launch(onboarded: false)

        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 45))
        allowLocationInOnboarding()
        let tread = el("tread-New")
        XCTAssertTrue(revealAboveOnboardingBar(tread), "Could not position the tire choice above Continue")
        tread.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let finish = require("finishOnboarding")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: finish)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        finish.tap()
        answerHelpMapCurves()

        startTrip(as: "adult")
        require("pauseTrip", timeout: 45)
        if memoryExperiment {
            let armed = HostAgent.call("/soak/arm")
            XCTAssertEqual(armed["ok"] as? Bool, true, "\(armed)")
        }
        snap("soak-start")
        defer { HostAgent.clearLocation() }
        let start = ProcessInfo.processInfo.systemUptime
        var banners = 0
        var previousBanner: String?
        var segmentStarts: [[String: Any]] = []
        let banner = el("warningBanner")
        var next = 0
        var screenshotAt: Double?
        while ProcessInfo.processInfo.systemUptime - start < Double(seconds) {
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            if next < segments.count, elapsed >= Double(try XCTUnwrap(segments[next]["start_s"] as? Int)) {
                if next > 0 {
                    checkPlayback()
                }
                let segment = segments[next]
                let route = try XCTUnwrap(segment["route"] as? String)
                let plannedStart = try XCTUnwrap(segment["start_s"] as? Int)
                let duration = try XCTUnwrap(segment["end_s"] as? Int) - plannedStart
                XCTAssertLessThan(elapsed - Double(plannedStart), 30, "Segment \(route) started late")
                let playback = HostAgent.call("/location/start", ["route": route, "speed": "\(speed)", "interval": "1"])
                XCTAssertEqual(playback["ok"] as? Bool, true, "\(playback)")
                XCTAssertGreaterThan(playback["points"] as? Int ?? 0, duration)
                segmentStarts.append(["route": route, "scheduled_s": plannedStart, "elapsed_s": elapsed])
                if next == 0 {
                    let sampler = HostAgent.call("/soak/start")
                    XCTAssertEqual(sampler["ok"] as? Bool, true, "\(sampler)")
                }
                if corpus { screenshotAt = elapsed + 15 }
                next += 1
            }
            if let when = screenshotAt, elapsed >= when {
                XCTAssertEqual(app.state, .runningForeground)
                let map = require("driveMap", timeout: 15)
                XCTAssertTrue(app.frame.intersects(map.frame), "Map was outside the visible drive screen")
                snap("soak-map-\(next)")
                screenshotAt = nil
            }
            let label = banner.exists ? banner.label : nil
            if let label, label != previousBanner { banners += 1 }
            previousBanner = label
            pause(2)
        }

        let pauseControl = el("pauseTrip")
        XCTAssertEqual(next, segments.count, "Did not play each planned region")
        checkPlayback()
        XCTAssertTrue(pauseControl.exists, "Drive screen was gone after playback")
        XCTAssertEqual(pauseControl.label, "Pause", "The trip ended up paused")
        if memoryExperiment {
            XCTAssertEqual(app.state, .runningForeground)
            let map = require("driveMap", timeout: 15)
            XCTAssertTrue(app.frame.intersects(map.frame), "Map wasn't visible at the end of playback")
        }
        snap("soak-end")
        var summary = HostAgent.call("/soak/status")
        for _ in 0..<15 where summary["running"] as? Bool == true {
            pause(2)
            summary = HostAgent.call("/soak/status")
        }
        let evidence: [String: Any] = [
            "elapsed_s": ProcessInfo.processInfo.systemUptime - start,
            "visible_banner_appearances": banners,
            "segments": segmentStarts,
            "accepted_fix_count": NSNull(),
            "spoken_warning_count": NSNull(),
            "spoken_warning_count_limit": "The Release app has no speech probe; banner appearances are not speech counts.",
        ]
        Repo.writeJSON(evidence, to: "build/ws18/soak/ui-summary.json")
        XCTAssertEqual(summary["passed"] as? Bool, true, "Process sampling failed or exceeded the footprint budget: \(summary)")
    }

    private func checkPlayback(file: StaticString = #filePath, line: UInt = #line) {
        let status = HostAgent.call("/location/status")
        XCTAssertEqual(status["started"] as? Bool, true, "\(status)", file: file, line: line)
        if let code = status["exit_code"] as? Int {
            XCTAssertEqual(code, 0, "simctl playback command failed: \(status)", file: file, line: line)
        }
    }
}
