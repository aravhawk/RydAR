import AVFoundation
import XCTest
@testable import RydAR

/// Gaps E6 and C1. A fake audio session stands in for phone calls, Siri and route changes.
private final class FakeSession: AudioSessionControlling {
    struct Call: Equatable {
        var category: AVAudioSession.Category
        var mode: AVAudioSession.Mode
        var options: AVAudioSession.CategoryOptions
    }
    var categoryCalls: [Call] = []
    var activations: [(active: Bool, options: AVAudioSession.SetActiveOptions)] = []
    /// How many setActive(true) calls fail before one works. Negative fails forever.
    var failures = 0
    var outputVolume: Float = 0.6
    var outputPorts: [AVAudioSession.Port] = [.builtInSpeaker]
    var onActivate: (() -> Void)?
    var onLastFailure: (() -> Void)?

    func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws {
        categoryCalls.append(Call(category: category, mode: mode, options: options))
    }

    func allowHapticsAndSystemSoundsDuringRecording() throws {}

    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
        activations.append((active, options))
        guard active else { return }
        if failures != 0 {
            if failures > 0 { failures -= 1 }
            if failures == 0 { onLastFailure?() }
            throw NSError(domain: NSOSStatusErrorDomain, code: 561015905)
        }
        onActivate?()
    }
}

final class AlertAudioTests: XCTestCase {
    private func makeAudio(_ session: FakeSession) -> AlertAudioSession {
        AlertAudioSession(session: session, sleep: { _ in })
    }

    // MARK: Option sets (ducking with navigation apps)

    func testAlertsStillDuckAndInterruptOtherSpeech() {
        XCTAssertEqual(SpeechPrompt.category, .playback)
        XCTAssertEqual(SpeechPrompt.mode, .voicePrompt)
        XCTAssertEqual(SpeechPrompt.options, [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        XCTAssertTrue(SpeechPrompt.options.contains(.duckOthers))
        XCTAssertTrue(SpeechPrompt.options.contains(.interruptSpokenAudioAndMixWithOthers))
    }

    func testBetweenAlertsTheSessionOnlyMixesSoMusicAndMapsReturnToFullVolume() {
        XCTAssertEqual(SpeechPrompt.idleOptions, [.mixWithOthers])
        XCTAssertFalse(SpeechPrompt.idleOptions.contains(.duckOthers))
        XCTAssertFalse(SpeechPrompt.idleOptions.contains(.interruptSpokenAudioAndMixWithOthers))
    }

    func testActivatingForAnAlertAppliesTheAlertOptionsThenActivates() {
        let session = FakeSession()
        XCTAssertTrue(makeAudio(session).activate(alert: true))
        XCTAssertEqual(session.categoryCalls, [.init(category: .playback, mode: .voicePrompt, options: SpeechPrompt.options)])
        XCTAssertEqual(session.activations.count, 1)
        XCTAssertTrue(session.activations[0].active)
    }

    func testActivatingBetweenAlertsAppliesTheMixingOptions() {
        let session = FakeSession()
        XCTAssertTrue(makeAudio(session).activate(alert: false))
        XCTAssertEqual(session.categoryCalls.map(\.options), [SpeechPrompt.idleOptions])
    }

    func testReleasingTheSessionNotifiesOtherAppsSoTheirAudioReturns() {
        let session = FakeSession()
        makeAudio(session).deactivate()
        XCTAssertEqual(session.activations.count, 1)
        XCTAssertFalse(session.activations[0].active)
        XCTAssertEqual(session.activations[0].options, [.notifyOthersOnDeactivation])
    }

    // MARK: Retry

    func testActivationRetriesAndSucceedsOnTheThirdTry() {
        let session = FakeSession()
        session.failures = 2
        var delays: [TimeInterval] = []
        let audio = AlertAudioSession(session: session, sleep: { delays.append($0) })
        XCTAssertTrue(audio.activate(alert: true))
        XCTAssertEqual(session.activations.count, 3)
        XCTAssertEqual(delays, [0.4, 0.8])
    }

    func testActivationReportsFailureAfterThreeTries() {
        let session = FakeSession()
        session.failures = -1
        var delays: [TimeInterval] = []
        let audio = AlertAudioSession(session: session, sleep: { delays.append($0) })
        XCTAssertFalse(audio.activate(alert: true))
        XCTAssertEqual(session.activations.count, AlertAudioSession.attempts)
        XCTAssertEqual(delays.count, AlertAudioSession.attempts - 1)
    }

    // MARK: Interruptions and route changes

    func testNothingHappensWhenNoTripHoldsTheSession() {
        let events: [AudioSessionEvent] = [.interruptionBegan, .interruptionEnded(shouldResume: true), .routeChanged(.oldDeviceUnavailable)]
        for event in events {
            XCTAssertEqual(AudioRecovery.after(event, holding: false, speaking: true), AudioRecovery())
        }
    }

    func testAnInterruptionDuringAnAlertFallsBackToHapticAndBanner() {
        let recovery = AudioRecovery.after(.interruptionBegan, holding: true, speaking: true)
        XCTAssertTrue(recovery.alertLost)
        XCTAssertFalse(AudioRecovery.after(.interruptionBegan, holding: true, speaking: false).alertLost)
    }

    func testTheSessionIsTakenBackWhenACallOrSiriEnds() {
        for resume in [false, true] {
            XCTAssertTrue(AudioRecovery.after(.interruptionEnded(shouldResume: resume), holding: true, speaking: false).reactivate)
        }
    }

    func testEveryRouteChangeThatCanDropOurSettingsReactivatesTheSession() {
        let reasons: [AudioRouteChangeReason] = [
            .newDeviceAvailable, .oldDeviceUnavailable, .categoryChange, .override, .routeConfigurationChange, .wakeFromSleep, .noSuitableRouteForCategory,
        ]
        for reason in reasons {
            XCTAssertTrue(AudioRecovery.after(.routeChanged(reason), holding: true, speaking: false).reactivate, "\(reason)")
        }
        XCTAssertTrue(AudioRecovery.after(.routeChanged(.noSuitableRouteForCategory), holding: true, speaking: true).alertLost)
        XCTAssertFalse(AudioRecovery.after(.routeChanged(.oldDeviceUnavailable), holding: true, speaking: true).alertLost)
    }

    func testNotificationsAreReadIntoEvents() {
        func note(_ name: Notification.Name, _ info: [AnyHashable: Any]) -> AudioSessionEvent? {
            AudioSessionEvent(Notification(name: name, object: nil, userInfo: info))
        }
        XCTAssertEqual(
            note(AVAudioSession.interruptionNotification, [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]),
            .interruptionBegan
        )
        XCTAssertEqual(
            note(AVAudioSession.interruptionNotification, [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue,
            ]),
            .interruptionEnded(shouldResume: true)
        )
        XCTAssertEqual(
            note(AVAudioSession.interruptionNotification, [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue]),
            .interruptionEnded(shouldResume: false)
        )
        XCTAssertEqual(
            note(AVAudioSession.routeChangeNotification, [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue]),
            .routeChanged(.oldDeviceUnavailable)
        )
        XCTAssertNil(note(.init("other"), [:]))
        XCTAssertNil(note(AVAudioSession.interruptionNotification, [:]))
    }

    // MARK: Routes (car audio, Bluetooth, headphones)

    func testRoutesAreNamedFromTheirPorts() {
        XCTAssertEqual(AudioRouteKind.kind(of: [.builtInSpeaker]), .builtIn)
        XCTAssertEqual(AudioRouteKind.kind(of: [.headphones]), .headphones)
        XCTAssertEqual(AudioRouteKind.kind(of: [.bluetoothA2DP]), .bluetooth)
        XCTAssertEqual(AudioRouteKind.kind(of: [.bluetoothHFP]), .bluetooth)
        XCTAssertEqual(AudioRouteKind.kind(of: [.carAudio]), .carAudio)
        XCTAssertEqual(AudioRouteKind.kind(of: [.airPlay]), .airPlay)
        XCTAssertEqual(AudioRouteKind.kind(of: []), .builtIn)
    }

    /// Alerts use the playback category with voice-prompt mode on every route, so the system sends them to
    /// whatever output the driver is already using, including a Bluetooth or wired car stereo.
    func testTheSameSessionSettingsAreUsedOnEveryRoute() {
        for ports in [[AVAudioSession.Port.builtInSpeaker], [.carAudio], [.bluetoothA2DP], [.headphones], [.airPlay]] {
            let session = FakeSession()
            session.outputPorts = ports
            XCTAssertTrue(makeAudio(session).activate(alert: true))
            XCTAssertEqual(session.categoryCalls.last, .init(category: .playback, mode: .voicePrompt, options: SpeechPrompt.options))
        }
    }

    func testAQuietPhoneOnTheSpeakerGetsAVolumeNoticeButACarStereoDoesNot() {
        let session = FakeSession()
        session.outputVolume = 0.05
        XCTAssertNotNil(makeAudio(session).volumeNotice())
        session.outputPorts = [.headphones]
        XCTAssertNotNil(makeAudio(session).volumeNotice())
        session.outputPorts = [.carAudio]
        XCTAssertNil(makeAudio(session).volumeNotice())
        session.outputPorts = [.bluetoothA2DP]
        XCTAssertNil(makeAudio(session).volumeNotice())
        session.outputPorts = [.builtInSpeaker]
        session.outputVolume = 0.5
        XCTAssertNil(makeAudio(session).volumeNotice())
    }

    func testVolumeNoticeRequiresAReadableLevelAndConfirmedPhoneRoute() {
        let session = FakeSession()
        let audio = makeAudio(session)
        session.outputVolume = 0.05
        for ports: [AVAudioSession.Port] in [[], [.HDMI], [.builtInSpeaker, .headphones],
                                             [AVAudioSession.Port(rawValue: "Unknown")]] {
            session.outputPorts = ports
            XCTAssertNil(audio.volumeNotice(), "\(ports)")
        }
        session.outputPorts = [.builtInSpeaker]
        session.outputVolume = -1
        XCTAssertNil(audio.volumeNotice())
        session.outputVolume = 0
        XCTAssertNotNil(audio.volumeNotice())
    }

    // MARK: Fallback

    @MainActor
    func testFailedTripActivationStillReportsTheCurrentFailure() {
        let session = FakeSession()
        session.failures = AlertAudioSession.attempts
        let center = NotificationCenter()
        let prompt = SpeechPrompt(audio: makeAudio(session), center: center)
        let posted = expectation(description: "current trip activation failure")
        let observer = center.addObserver(forName: .rydarAudioUnavailable, object: nil, queue: .main) { note in
            XCTAssertNotNil(note.userInfo?[AudioNotice.reasonKey] as? String)
            XCTAssertNil(note.userInfo?[AudioNotice.lineKey])
            posted.fulfill()
        }
        defer { center.removeObserver(observer); prompt.releaseAfterTrip() }
        prompt.holdForTrip()
        wait(for: [posted], timeout: 5)
    }

    @MainActor
    func testFailedTripActivationCannotPostIntoTheNextTrip() {
        checkFailureAcrossRestart(recovering: false)
    }

    @MainActor
    func testFailedRecoveryCannotPostIntoTheNextTrip() {
        checkFailureAcrossRestart(recovering: true)
    }

    @MainActor
    private func checkFailureAcrossRestart(recovering: Bool) {
        let session = FakeSession()
        let center = NotificationCenter()
        let prompt = SpeechPrompt(audio: makeAudio(session), center: center)
        defer { prompt.releaseAfterTrip() }
        if recovering {
            let started = expectation(description: "first trip activated")
            session.onActivate = { started.fulfill() }
            prompt.holdForTrip()
            wait(for: [started], timeout: 5)
        }

        let restarted = expectation(description: "next trip activated")
        let observer = center.addObserver(forName: .rydarAudioUnavailable, object: nil, queue: .main) { _ in
            XCTFail("An old activation failure reached the new trip")
        }
        defer { center.removeObserver(observer) }
        // Queue the restart just ahead of the failure callback. The next activation
        // runs on the same serial session queue, so its main-queue marker comes last.
        session.failures = AlertAudioSession.attempts
        session.onLastFailure = { [weak prompt] in
            DispatchQueue.main.async {
                prompt?.releaseAfterTrip()
                prompt?.holdForTrip()
            }
        }
        session.onActivate = { DispatchQueue.main.async { restarted.fulfill() } }
        if recovering {
            prompt.handle(.interruptionEnded(shouldResume: true))
        } else {
            prompt.holdForTrip()
        }
        wait(for: [restarted], timeout: 5)
    }

    func testTheBannerCarriesTheWarningWords() {
        XCTAssertEqual(AudioNotice.banner(line: "Curve ahead. 25 miles per hour.", reason: "Audio unavailable."), "Audio unavailable. Curve ahead. 25 miles per hour.")
        XCTAssertEqual(AudioNotice.banner(line: nil, reason: "Audio unavailable."), "Audio unavailable.")
    }

    func testAnAlertThatCannotBeActivatedFallsBackToABannerWithTheLine() {
        let session = FakeSession()
        session.failures = -1
        let center = NotificationCenter()
        let prompt = SpeechPrompt(audio: AlertAudioSession(session: session, sleep: { _ in }), center: center)
        let posted = expectation(description: "audio unavailable notice")
        var received: Notification?
        let token = center.addObserver(forName: .rydarAudioUnavailable, object: nil, queue: .main) {
            received = $0
            posted.fulfill()
        }
        defer { center.removeObserver(token) }
        try? prompt.speakWarning("Curve ahead. Slow to 25.")
        wait(for: [posted], timeout: 30)
        XCTAssertEqual(received?.userInfo?[AudioNotice.lineKey] as? String, "Curve ahead. Slow to 25.")
        XCTAssertNotNil(received?.userInfo?[AudioNotice.reasonKey] as? String)
    }

    func testTheSessionIsTakenBackAfterAnInterruptionEnds() {
        let session = FakeSession()
        let center = NotificationCenter()
        let prompt = SpeechPrompt(audio: AlertAudioSession(session: session, sleep: { _ in }), center: center)
        let first = expectation(description: "trip activation")
        session.onActivate = { first.fulfill() }
        prompt.holdForTrip()
        wait(for: [first], timeout: 30)
        let again = expectation(description: "reactivated")
        again.assertForOverFulfill = false
        session.onActivate = { again.fulfill() }
        prompt.handle(.interruptionEnded(shouldResume: false))
        wait(for: [again], timeout: 30)
        prompt.releaseAfterTrip()
    }

    func testPostedInterruptionsAndRouteChangesRestoreMixingBeforeTheNextAlert() {
        let session = FakeSession()
        let center = NotificationCenter()
        let prompt = SpeechPrompt(audio: makeAudio(session), center: center)
        defer { prompt.releaseAfterTrip() }

        func activates(_ description: String, doing action: () -> Void) {
            let activated = expectation(description: description)
            activated.assertForOverFulfill = false
            session.onActivate = { activated.fulfill() }
            action()
            wait(for: [activated], timeout: 5)
        }

        activates("trip begins") { prompt.holdForTrip() }
        XCTAssertEqual(session.categoryCalls.last?.options, [.mixWithOthers])
        for shouldResume in [false, true] {
            center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
            ])
            activates("interruption ends, shouldResume=\(shouldResume)") {
                center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
                    AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                    AVAudioSessionInterruptionOptionKey: shouldResume ? AVAudioSession.InterruptionOptions.shouldResume.rawValue : 0,
                ])
            }
            XCTAssertEqual(session.categoryCalls.last?.options, [.mixWithOthers])
        }
        activates("output route lost") {
            center.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
                AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.noSuitableRouteForCategory.rawValue,
            ])
        }
        XCTAssertEqual(session.categoryCalls.last?.options, [.mixWithOthers])
        activates("next warning") {
            do { try prompt.speakWarning("Curve ahead.") }
            catch { XCTFail("Speech rejected the next warning: \(error)") }
        }
        XCTAssertEqual(session.categoryCalls.last?.category, .playback)
        XCTAssertEqual(session.categoryCalls.last?.options, [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
    }
}
