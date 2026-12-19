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
        let seconds = take == "brief" ? (playback["seconds"] as? Double ?? 180) : 2930 / 15.0
        let deadline = Date().addingTimeInterval(seconds + 20)
        while Date() < deadline {
            if take == "brief", HostAgent.call("/location/status")["legs_done"] as? Bool == true { break }
            pause(2)
        }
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
