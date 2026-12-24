import Combine
import AVFoundation
import XCTest
@testable import RydAR

/// Drive Ready low-volume note. Unit tests of the rule and source checks of what it may not touch.
/// These run under xcodebuild on a simulator; they do not prove what a person hears on an iPhone.
final class ReadyVolumeTests: XCTestCase {
    private static let sourceRoot = URL(fileURLWithPath: #filePath)
        .resolvingSymlinksInPath()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("RydAR")

    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.sourceRoot.appendingPathComponent(name), encoding: .utf8)
    }

    func testUsesTheLiveEnginesQuietThresholdExactly() {
        let quiet = AlertAudioSession.quietVolume
        XCTAssertEqual(quiet, 0.15)
        XCTAssertTrue(ParkedVolumeAdvice.shows(volume: quiet.nextDown, ports: [.builtInSpeaker], enabled: true))
        XCTAssertFalse(ParkedVolumeAdvice.shows(volume: quiet, ports: [.builtInSpeaker], enabled: true))
        XCTAssertFalse(ParkedVolumeAdvice.shows(volume: 0.9, ports: [.builtInSpeaker], enabled: true))
        XCTAssertTrue(ParkedVolumeAdvice.shows(volume: 0, ports: [.headphones], enabled: true))
    }

    func testOnlyConfirmedSpeakerOrWiredRoutesCanShowIt() {
        for ports: [AVAudioSession.Port] in [[.builtInSpeaker], [.builtInReceiver], [.headphones], [.usbAudio], [.lineOut]] {
            XCTAssertTrue(ParkedVolumeAdvice.shows(volume: 0.05, ports: ports, enabled: true), "\(ports)")
        }
        let unknown: [[AVAudioSession.Port]] = [[], [.carAudio], [.bluetoothA2DP], [.bluetoothHFP], [.bluetoothLE],
                                                [.airPlay], [.HDMI], [.builtInSpeaker, .bluetoothA2DP],
                                                [.headphones, .builtInSpeaker], [AVAudioSession.Port(rawValue: "SomeFuturePort")]]
        for ports in unknown {
            XCTAssertNil(ParkedAudioRoute.confirmed(ports), "\(ports)")
            XCTAssertFalse(ParkedVolumeAdvice.shows(volume: 0.0, ports: ports, enabled: true), "no inference on \(ports)")
        }
    }

    func testUnreadableVolumeOrKillSwitchShowsNothing() {
        for volume: Float? in [nil, .nan, .infinity, -0.1, 1.5] {
            XCTAssertFalse(ParkedVolumeAdvice.shows(volume: volume, ports: [.builtInSpeaker], enabled: true))
        }
        XCTAssertFalse(ParkedVolumeAdvice.shows(volume: 0.0, ports: [.builtInSpeaker], enabled: false))
        let name = "rydar.readyvolume.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(ReadyVolumeFlag.isEnabled(defaults))
        defaults.set(false, forKey: ReadyVolumeFlag.defaultsKey)
        XCTAssertFalse(ReadyVolumeFlag.isEnabled(defaults))
    }

    @MainActor
    func testMonitorFollowsReadingsAndClearsWhenStopped() {
        var reading: (volume: Float?, ports: [AVAudioSession.Port]) = (0.05, [.builtInSpeaker])
        let monitor = ParkedVolumeMonitor(read: { reading })
        monitor.start(observeSystem: false)
        XCTAssertTrue(monitor.showsLowVolume)
        reading = (0.05, [.bluetoothA2DP])
        monitor.refresh()
        XCTAssertFalse(monitor.showsLowVolume, "an external route is not inferred")
        reading = (0.5, [.builtInSpeaker])
        monitor.refresh()
        XCTAssertFalse(monitor.showsLowVolume)
        reading = (0.05, [.builtInSpeaker])
        monitor.refresh()
        monitor.stop()
        XCTAssertFalse(monitor.showsLowVolume)
    }

    /// The note is read-only: no session activation, category, sound, speech, alert or trip state.
    func testTheNoteNeverTouchesTheAudioSessionOrTheAlertPath() throws {
        // Code only: the doc comment names the types it must not use.
        let text = try source("ReadyVolume.swift").split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        for forbidden in ["setActive(", "setCategory(", "AVSpeechSynthesizer", "AVAudioPlayer", "AudioServicesPlay",
                          "speakWarning", "playCurveTap", "SpeechPrompt(", "AlertAudioSession(", "AudioNotice.post",
                          "TripEngine", "TripMatcher", "onStart", "beginTrip", ".disabled("] {
            XCTAssertFalse(text.contains(forbidden), "ReadyVolume.swift must not use \(forbidden)")
        }
        XCTAssertTrue(text.contains("AlertAudioSession.quietVolume"), "reuse the engine's own threshold")
    }

    /// Home shows the note next to the other parked readiness lines and never gates Start trip with it.
    func testHomeNeverGatesStartTripOnVolume() throws {
        let home = try source("HomeScreen.swift")
        XCTAssertTrue(home.contains("ReadyLowVolumeNote(monitor: parkedVolume)"))
        let action = try XCTUnwrap(home.range(of: "private var tripAction: some View"))
        XCTAssertFalse(String(home[action.lowerBound...]).contains("parkedVolume"), "Start trip must not read the volume note")
        XCTAssertTrue(home.contains("parkedVolume.stop()"), "the monitor stops when Home goes away, so it never runs during a drive")
    }

    func testCopyIsCautiousAndTranslated() throws {
        let data = try Data(contentsOf: Self.sourceRoot.appendingPathComponent("Localizable.xcstrings"))
        let strings = try XCTUnwrap((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["strings"] as? [String: Any])
        for key in ["Phone volume is low. Spoken warnings may be hard to hear.", "Turn up the media volume while parked."] {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], key)
            let es = ((entry["localizations"] as? [String: Any])?["es"] as? [String: Any])?["stringUnit"] as? [String: Any]
            XCTAssertFalse((es?["value"] as? String ?? "").isEmpty, key)
        }
        let text = try source("ReadyVolume.swift")
        let literal = try NSRegularExpression(pattern: "Text\\(\"([^\"]*)\"")
        let shown = literal.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .map { (text as NSString).substring(with: $0.range(at: 1)).lowercased() }
        XCTAssertEqual(shown.count, 2)
        for line in shown {
            for falseSafe in ["fine", "will hear", "safe", "audible", "ready to drive", "loud enough"] {
                XCTAssertFalse(line.contains(falseSafe), "no false-safe copy: \(line)")
            }
        }
    }
}

extension ReadyVolumeTests {
    @MainActor
    func testUnchangedVolumeDoesNotRepublish() {
        var level: Float = 0.9
        let monitor = ParkedVolumeMonitor(read: { (level, [.builtInSpeaker]) })
        var emitted: [Bool] = []
        let token = monitor.$showsLowVolume.dropFirst().sink { emitted.append($0) }
        monitor.start(observeSystem: false)
        monitor.refresh()
        XCTAssertEqual(emitted, [])
        level = 0.05
        monitor.refresh()
        monitor.refresh()
        XCTAssertEqual(emitted, [true])
        monitor.stop()
        monitor.stop()
        XCTAssertEqual(emitted, [true, false])
        monitor.start(observeSystem: false)
        XCTAssertEqual(emitted, [true, false, true])
        withExtendedLifetime(token) {}
    }
}

extension ReadyVolumeTests {
    private func drain(_ queue: DispatchQueue) {
        queue.sync {}
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    /// Home's monitor reads on a background queue; the result still reaches the note, on the main thread.
    @MainActor
    func testOffMainReadingStillShowsAndClearsTheNote() {
        let queue = DispatchQueue(label: "test.parked-volume")
        var level: Float = 0.05
        let lock = NSLock()
        var readOnMain: [Bool] = []
        let monitor = ParkedVolumeMonitor(read: {
            lock.lock(); readOnMain.append(Thread.isMainThread); lock.unlock()
            return (level, [.builtInSpeaker])
        }, readQueue: queue)
        monitor.start(observeSystem: false)
        drain(queue)
        XCTAssertTrue(monitor.showsLowVolume)
        level = 0.9
        monitor.refresh()
        drain(queue)
        XCTAssertFalse(monitor.showsLowVolume)
        XCTAssertEqual(readOnMain, [false, false], "the system read must not run on the main thread")
    }

    /// A reading that lands after the monitor stopped (Home went away, or a trip started) is dropped.
    @MainActor
    func testOffMainReadingAfterStopIsDropped() {
        let queue = DispatchQueue(label: "test.parked-volume.stop")
        let gate = DispatchSemaphore(value: 0)
        let monitor = ParkedVolumeMonitor(read: { gate.wait(); return (0.05, [.builtInSpeaker]) }, readQueue: queue)
        monitor.start(observeSystem: false)
        monitor.stop()
        gate.signal()
        drain(queue)
        XCTAssertFalse(monitor.showsLowVolume)
    }

    func testHomeKeepsTheSystemReadOffTheMainThread() throws {
        let home = try source("HomeScreen.swift")
        XCTAssertTrue(home.contains("ParkedVolumeMonitor(readQueue:"), "Home must not read the audio session on the main thread")
    }
}


extension ReadyVolumeTests {
    @MainActor
    func testDuplicateStartAndOldObserverCannotPublishAcrossRestart() {
        var reads = 0
        var volume: Float = 0.8
        let monitor = ParkedVolumeMonitor(read: {
            reads += 1
            return (volume, [.builtInSpeaker])
        })
        monitor.start(observeSystem: false)
        monitor.start(observeSystem: false)
        XCTAssertEqual(reads, 1)
        monitor.stop()
        volume = 0.05
        monitor.refreshFromObservation(generation: 0)
        XCTAssertEqual(reads, 1)
        XCTAssertFalse(monitor.showsLowVolume)

        monitor.start(observeSystem: false)
        XCTAssertTrue(monitor.showsLowVolume)
        volume = 0.9
        monitor.refreshFromObservation(generation: 0)
        XCTAssertEqual(reads, 2)
        XCTAssertTrue(monitor.showsLowVolume)
        monitor.refreshFromObservation(generation: 1)
        XCTAssertEqual(reads, 3)
        XCTAssertFalse(monitor.showsLowVolume)
        monitor.stop()
    }
}
