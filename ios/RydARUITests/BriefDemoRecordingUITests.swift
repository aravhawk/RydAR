import XCTest

/// The v3 two-bend demo, tapped through end to end so a screen recording needs no hands.
/// Skipped unless RYDAR_DEMO is "brief" or "steady". Run it with fixtures/brief-demo/record-sim.sh, which starts the
/// host agent, the recording, and the checks. Every assertion here is about the demo being honest: if the brief or
/// the recap does not show what the script promises, the take fails instead of being kept.
final class BriefDemoRecordingUITests: RydARUITestCase {
    private let take = ProcessInfo.processInfo.environment["RYDAR_DEMO"] ?? ""
    private let hold = TimeInterval(ProcessInfo.processInfo.environment["RYDAR_DEMO_HOLD"] ?? "") ?? 3
    private static let start = (36.409330031, -93.920976341)
    private static let bendA = "007-6676-7198"
    private static let bendB = "007-6676-7200"

    private static func routeEnd() -> (Double, Double) {
        let text = (try? String(contentsOf: Repo.url("ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx"), encoding: .utf8)) ?? ""
        let regex = try! NSRegularExpression(pattern: "<wpt lat=\"([-0-9.]+)\" lon=\"([-0-9.]+)\"")
        guard let last = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
              let lat = Double((text as NSString).substring(with: last.range(at: 1))),
              let lon = Double((text as NSString).substring(with: last.range(at: 2))) else { return (0, 0) }
        return (lat, lon)
    }

    private static func meters(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let dy = (lat1 - lat2) * 111_320
        let dx = (lon1 - lon2) * 111_320 * cos((lat1 + lat2) / 2 * .pi / 180)
        return (dx * dx + dy * dy).squareRoot()
    }

    func testTwoBendDemo() throws {
        try XCTSkipUnless(["brief", "steady"].contains(take), "Run fixtures/brief-demo/record-sim.sh")
        HostAgent.privacy("grant")
        HostAgent.privacy("grant", service: "motion")
        HostAgent.setLocation(Self.start.0, Self.start.1)
        launch(extra: ["-rydar.alertLevel", "standard", "-rydar.units", "imperial", "-rydar.roadWet", "NO"])
        HostAgent.call("/events/open", ["name": "brief-demo-\(take)"])
        require("openCurveBrief", timeout: 60)
        pause(hold)

        // Curve Brief on the demo route.
        tap("openCurveBrief")
        require("briefDownloadLine")
        pause(hold)
        tap("demoRoute")
        require("briefSummary", timeout: 60)
        pause(hold)
        let bendA = reveal("bend-\(Self.bendA)")
        XCTAssertTrue(bendA.label.contains("Expect a cue: slow to 20 mph"), "Bend A row: \(bendA.label)")
        pause(hold * 2)
        let bendB = reveal("bend-\(Self.bendB)")
        XCTAssertTrue(bendB.label.contains("Likely quiet"), "Bend B row: \(bendB.label)")
        XCTAssertTrue(bendB.label.contains("20 mph"), "Bend B row: \(bendB.label)")
        pause(hold * 2)
        tap("useBrief")

        // Home, briefed, then the v2 trip.
        require("briefReady", timeout: 30)
        pause(hold)
        startTrip(as: "adult")
        require("pauseTrip", timeout: 60)
        let playback = take == "brief"
            ? HostAgent.call("/location/legs", ["file": Repo.url("fixtures/brief-demo/legs.json").path])
            : HostAgent.call("/location/start", ["route": Repo.url("ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx").path,
                                                 "speed": "15", "interval": "1"])
        XCTAssertEqual(playback["ok"] as? Bool, true, "\(playback)")
        defer { HostAgent.clearLocation() }
        // Wait for the simulated car to reach the route end, not for a planned time: a hosted simulator can move
        // the position at about half the requested speed (run 51006877311).
        let end = take == "brief" ? (36.4245933, -93.903193) : Self.routeEnd()
        let planned = take == "brief" ? (playback["seconds"] as? Double ?? 180) : 2930 / 15.0
        let deadline = Date().addingTimeInterval(planned * 3 + 60)
        var arrived = false
        while Date() < deadline {
            let status = HostAgent.call("/location/status")
            if let fix = status["last_fix"] as? [Double], fix.count == 2,
               Self.meters(fix[0], fix[1], end.0, end.1) <= 25, take == "steady" || status["legs_done"] as? Bool == true {
                arrived = true
                break
            }
            pause(2)
        }
        XCTAssertTrue(arrived, "The simulated drive did not reach the route end in \(Int(planned * 3 + 60)) s")
        XCTAssertEqual(HostAgent.call("/location/status")["leg_timeouts"] as? Int ?? 0, 0, "A leg never arrived; see the leg events")
        pause(8)
        snap("brief-demo-\(take)-drive-end")

        // End the trip the way a driver does: Pause, then I'm parked · end trip.
        tap("pauseTrip")
        tap("endTrip")
        require("recapHeld", timeout: 30)
        pause(hold)
        let rowB = reveal("recap-\(Self.bendB)")
        let expected = take == "brief" ? "Quiet, as forecast" : "Cued, not forecast"
        XCTAssertTrue(rowB.label.contains(expected), "Bend B recap row: \(rowB.label)")
        let rowA = reveal("recap-\(Self.bendA)")
        XCTAssertTrue(rowA.label.contains("Cued, as forecast"), "Bend A recap row: \(rowA.label)")
        pause(hold * 2)
        snap("brief-demo-\(take)-recap")
        tap("recapContinue")
        require("debriefDone", timeout: 30)
        pause(hold)
        tap("debriefDone")
        require("openCurveBrief", timeout: 30)
        pause(hold)
    }
}
