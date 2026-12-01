import XCTest

final class ReleaseSoakUITests: RydARUITestCase {
    func testUnsignedReleaseSurvivesTwoHoursOfSimulatorPlayback() throws {
        let seconds = Int(ProcessInfo.processInfo.environment["RYDAR_SOAK_SECONDS"] ?? "") ?? 0
        try XCTSkipUnless(seconds >= 60, "Run the manual simulator soak job")

        HostAgent.privacy("reset", service: "all")
        let route = DriveReplayUITests.routeInfo("old-wire-approach", speed: 10)
        HostAgent.setLocation(route.start.0, route.start.1)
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

        startTrip(as: "adult")
        require("pauseTrip", timeout: 45)
        snap("soak-start")
        let playback = HostAgent.call("/location/start", ["route": "soak-2h", "speed": "10", "interval": "1"])
        XCTAssertEqual(playback["ok"] as? Bool, true, "\(playback)")
        XCTAssertGreaterThan(playback["points"] as? Int ?? 0, seconds)
        defer { HostAgent.clearLocation() }
        let sampler = HostAgent.call("/soak/start")
        XCTAssertEqual(sampler["ok"] as? Bool, true, "\(sampler)")

        let start = ProcessInfo.processInfo.systemUptime
        var banners = 0
        var previousBanner: String?
        let banner = el("warningBanner")
        while ProcessInfo.processInfo.systemUptime - start < Double(seconds) {
            let label = banner.exists ? banner.label : nil
            if let label, label != previousBanner { banners += 1 }
            previousBanner = label
            pause(2)
        }

        let pauseControl = el("pauseTrip")
        XCTAssertTrue(pauseControl.exists, "Drive screen was gone after playback")
        XCTAssertEqual(pauseControl.label, "Pause", "The trip ended up paused")
        snap("soak-end")
        var summary = HostAgent.call("/soak/status")
        for _ in 0..<15 where summary["running"] as? Bool == true {
            pause(2)
            summary = HostAgent.call("/soak/status")
        }
        let evidence: [String: Any] = [
            "elapsed_s": ProcessInfo.processInfo.systemUptime - start,
            "visible_banner_appearances": banners,
            "spoken_warning_count": NSNull(),
            "spoken_warning_count_limit": "The Release app has no speech probe; banner appearances are not speech counts.",
        ]
        Repo.writeJSON(evidence, to: "build/ws18/soak/ui-summary.json")
        XCTAssertEqual(summary["passed"] as? Bool, true, "Process sampling failed or exceeded the footprint budget: \(summary)")
    }
}
