import XCTest

/// What a simulator can and cannot do about audio and the app lifecycle.
///
/// Can: post the same AVAudioSession interruption and route-change notifications the system posts (the debug
/// build's hidden buttons do it), show the app's fallback banner, send the app to the Home screen and bring it back.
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
        startAdultTrip()
        HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10"])
        for _ in 0..<20 where fixCount() < 2 { pause(1) }
        press("uiTest-audioUnavailable")
        let banner = require("audioBanner", timeout: 15)
        XCTAssertTrue(banner.label.contains("Audio unavailable"), "Banner said: \(banner.label)")
        XCTAssertTrue(banner.label.contains("Slow to 11 mph"), "The banner should carry the warning itself: \(banner.label)")
        snap("audio-unavailable-banner")
    }

    func testInterruptionAndRouteLossDoNotEndTheTrip() throws {
        startAdultTrip()
        HostAgent.call("/location/start", ["route": "old-wire-approach", "speed": "10"])
        var before = 0
        for _ in 0..<20 {
            pause(1)
            before = fixCount()
            if before >= 3 { break }
        }
        XCTAssertGreaterThanOrEqual(before, 3, "No fixes reached the trip")
        press("uiTest-interruptBegan")
        pause(1)
        press("uiTest-interruptEnded")
        pause(1)
        press("uiTest-routeLost")
        pause(6)
        XCTAssertTrue(el("pauseTrip").waitForExistence(timeout: 10),
                      "The trip ended after an audio interruption or route loss. Header: \(el("driveHeader").exists ? el("driveHeader").label : "none"). Screen: \(app.debugDescription.prefix(1500))")
        XCTAssertGreaterThan(fixCount(), before, "Fixes stopped arriving after the interruption")
        let events = (probe()["events"] as? [[String: Any]]) ?? []
        XCTAssertEqual(events.filter { $0["type"] as? String == "inject" }.count, 3)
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
