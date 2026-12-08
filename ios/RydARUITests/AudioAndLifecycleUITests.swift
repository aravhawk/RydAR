import XCTest

/// What a simulator can and cannot do about audio and the app lifecycle.
///
/// Can: post the same AVAudioSession interruption and route-change notifications the system posts (the debug
/// build injects them after a real engine warning), show the app's fallback banner and background/return.
/// Cannot: place a phone call, run Siri, or change a real audio route. The decision logic for those is covered by the
/// AudioSessionControlling fakes in AlertAudioTests; here the screen and the trip are checked end to end.
final class AudioAndLifecycleUITests: RydARUITestCase {
    private let oldWire = DriveReplayUITests.routeInfo("old-wire-approach", speed: 10)

    private func startAdultTrip(extra: [String] = []) {
        HostAgent.privacy("grant")
        HostAgent.setLocation(oldWire.start.0, oldWire.start.1)
        launch(extra: extra)
        startTrip(as: "adult")
        require("pauseTrip", timeout: 45)
    }

    func testAudioUnavailableShowsABannerWithTheWarningWords() throws {
        startAdultTrip(extra: ["-rydar.uiTestAudioFixture", "unavailable"])
        HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10"])
        let deadline = Date().addingTimeInterval(oldWire.seconds + 20)
        let banner = el("audioBanner")
        while Date() < deadline {
            if banner.exists, banner.label.contains("Audio unavailable"), banner.label.contains("Slow to 11 mph") {
                snap("audio-unavailable-banner")
                return
            }
            pause(0.5)
        }
        XCTFail("Expected the unavailable banner with the warning. Recent events: \(probe()["events"] ?? "none")")
    }

    func testInterruptionAndRouteLossDoNotEndTheTrip() throws {
        startAdultTrip(extra: ["-rydar.uiTestAudioFixture", "routeLoss"])
        HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10"])
        let deadline = Date().addingTimeInterval(oldWire.seconds + 20)
        var injected: [String] = []
        while Date() < deadline {
            let events = (probe()["events"] as? [[String: Any]]) ?? []
            injected = events.filter { $0["type"] as? String == "inject" }.compactMap { $0["name"] as? String }
            if injected.last == "routeLost" { break }
            pause(0.5)
        }
        XCTAssertEqual(injected, ["interruptBegan", "interruptEnded", "routeLost"])
        let before = fixCount()
        for _ in 0..<12 where fixCount() <= before { pause(1) }
        XCTAssertTrue(el("pauseTrip").waitForExistence(timeout: 10),
                      "The trip ended after an audio interruption or route loss. Header: \(el("driveHeader").exists ? el("driveHeader").label : "none"). Screen: \(app.debugDescription.prefix(1500))")
        XCTAssertGreaterThan(fixCount(), before, "Fixes stopped arriving after the interruption")
        snap("audio-interrupted-trip-alive")
        HostAgent.clearLocation()
    }

    /// Best effort: a warning is spoken, then an interruption begins 0.4 s later. When the synthesizer is still
    /// speaking the app should show "Audio interrupted." with the line. The result is recorded either way.
    func testInterruptionWhileSpeakingBanner() throws {
        startAdultTrip(extra: ["-rydar.uiTestInterruptOnWarning", "YES"])
        HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10"])
        var spoke = false
        var banner = false
        var text = ""
        let deadline = Date().addingTimeInterval(oldWire.seconds + 20)
        while Date() < deadline {
            let events = (probe()["events"] as? [[String: Any]]) ?? []
            if events.contains(where: { $0["type"] as? String == "curve" }) { spoke = true }
            if spoke, el("audioBanner").exists { banner = true; text = el("audioBanner").label; break }
            pause(0.7)
        }
        HostAgent.clearLocation()
        var record: [String: Any] = [:]
        record["warning_spoken"] = spoke
        record["interrupted_banner_shown"] = banner
        record["banner"] = text
        record["note"] = "AVSpeechSynthesizer may finish before the 0.4 s interruption on a simulator without audio hardware, so the banner is best effort."
        Repo.writeJSON(record, to: "build/ws18/observed/audio-interrupt-while-speaking.json")
        XCTAssertTrue(spoke, "No warning was spoken, so the interruption path was never reached")
    }

    func testHomeButtonAndReactivationKeepTheTripAlive() throws {
        startAdultTrip()
        HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10"])
        for _ in 0..<20 where fixCount() < 3 { pause(1) }
        let before = fixCount()
        XCTAssertGreaterThanOrEqual(before, 3)
        XCUIDevice.shared.press(.home)
        pause(8)
        app.activate()
        XCTAssertTrue(el("pauseTrip").waitForExistence(timeout: 20), "The drive screen is gone after returning from the Home screen")
        var after = fixCount()
        for _ in 0..<20 where after <= before { pause(1); after = fixCount() }
        XCTAssertGreaterThan(after, before, "Fixes did not resume after the app came back")
        snap("background-return")
        HostAgent.clearLocation()
        tap("pauseTrip")
        XCTAssertTrue(el("endTrip").waitForExistence(timeout: 10))
    }
}
