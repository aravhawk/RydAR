import XCTest
@testable import RydAR

private struct Ws14Generator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

private final class SpyPrompt: PromptPlaying {
    var taps = 0
    var spoken: [String] = []
    func speakWarning(_ line: String) throws { spoken.append(line) }
    func playCurveTap() { taps += 1 }
}

final class WarningStyleTests: XCTestCase {
    private func allEnvironments() -> [WarningEnvironment] {
        [true, false].flatMap { visible in
            [true, false].map { WarningEnvironment(screenVisible: visible, hapticAvailable: $0) }
        }
    }

    func testStandardStyleKeepsVoiceAndVibration() {
        let delivery = WarningDeliveryPlan.channels(
            style: .speechAndHaptic,
            environment: WarningEnvironment(screenVisible: false, hapticAvailable: true)
        )
        XCTAssertTrue(delivery.speech)
        XCTAssertTrue(delivery.haptic)
    }

    func testEveryStyleInEveryEnvironmentReachesTheDriver() {
        for style in WarningStyle.allCases {
            for environment in allEnvironments() {
                let delivery = WarningDeliveryPlan.channels(style: style, environment: environment)
                XCTAssertTrue(
                    WarningDeliveryPlan.reaches(delivery),
                    "\(style) \(environment) would silence a warning"
                )
            }
        }
    }

    func testPropertyNoRandomSettingSilencesAWarning() {
        var generator = Ws14Generator(state: 20_260_314)
        for _ in 0..<5_000 {
            let style = WarningStyle.allCases.randomElement(using: &generator)!
            let environment = WarningEnvironment(
                screenVisible: Bool.random(using: &generator),
                hapticAvailable: Bool.random(using: &generator)
            )
            let delivery = WarningDeliveryPlan.channels(style: style, environment: environment)
            XCTAssertTrue(delivery.speech || delivery.haptic || (delivery.banner && environment.screenVisible))
            XCTAssertEqual(delivery.banner, environment.screenVisible)
            if !environment.hapticAvailable { XCTAssertFalse(delivery.haptic) }
        }
    }

    func testPropertyVoiceAndVibrationStylesNeverLoseAChannelTheStandardHas() {
        var generator = Ws14Generator(state: 77)
        for _ in 0..<2_000 {
            let environment = WarningEnvironment(
                screenVisible: Bool.random(using: &generator),
                hapticAvailable: Bool.random(using: &generator)
            )
            let standard = WarningDeliveryPlan.channels(style: .speechAndHaptic, environment: environment)
            let all = WarningDeliveryPlan.channels(style: .all, environment: environment)
            XCTAssertTrue(all.speech || !standard.speech)
            XCTAssertTrue(all.haptic || !standard.haptic)
            XCTAssertTrue(all.banner || !standard.banner)
        }
    }

    func testVisualOnlyFallsBackToVibrationWhenTheScreenCannotBeSeen() {
        let teenOrBackground = WarningEnvironment(screenVisible: false, hapticAvailable: true)
        let delivery = WarningDeliveryPlan.channels(style: .visualOnly, environment: teenOrBackground)
        XCTAssertTrue(delivery.haptic)
        XCTAssertFalse(delivery.speech)
        XCTAssertFalse(delivery.banner)
    }

    func testVisualOnlyOnAVisibleScreenUsesTheBannerAlone() {
        let delivery = WarningDeliveryPlan.channels(
            style: .visualOnly,
            environment: WarningEnvironment(screenVisible: true, hapticAvailable: true)
        )
        XCTAssertEqual(delivery, WarningDelivery(speech: false, haptic: false, banner: true))
    }

    func testHapticOnlyOnADeviceThatCannotVibrateStillSpeaks() {
        let delivery = WarningDeliveryPlan.channels(
            style: .hapticOnly,
            environment: WarningEnvironment(screenVisible: false, hapticAvailable: false)
        )
        XCTAssertTrue(delivery.speech)
    }

    func testStoredStyleDefaultsToStandardAndIgnoresJunk() {
        let suite = UserDefaults(suiteName: "ws14.warning.style")!
        suite.removePersistentDomain(forName: "ws14.warning.style")
        XCTAssertEqual(WarningStyle.stored(suite), .speechAndHaptic)
        suite.set("nonsense", forKey: WarningStyle.key)
        XCTAssertEqual(WarningStyle.stored(suite), .speechAndHaptic)
        suite.set(WarningStyle.hapticOnly.rawValue, forKey: WarningStyle.key)
        XCTAssertEqual(WarningStyle.stored(suite), .hapticOnly)
    }

    // MARK: the wrapper the engine talks to

    private func run(
        style: WarningStyle,
        environment: WarningEnvironment,
        line: String = "Slow to 25 mph for the curve ahead."
    ) -> (spy: SpyPrompt, alerts: [WarningAlert]) {
        let spy = SpyPrompt()
        let relay = WarningAlertRelay()
        var alerts: [WarningAlert] = []
        relay.handler = { alerts.append($0) }
        let prompt = StyledPrompt(inner: spy, style: { style }, environment: { environment }, relay: relay)
        prompt.playCurveTap()
        try? prompt.speakWarning(line)
        return (spy, alerts)
    }

    func testEveryEngineWarningReachesAtLeastOneChannelThroughTheWrapper() {
        for style in WarningStyle.allCases {
            for environment in allEnvironments() {
                let result = run(style: style, environment: environment)
                let bannerSeen = result.alerts.contains { $0.delivery.banner } && environment.screenVisible
                XCTAssertTrue(
                    result.spy.taps > 0 || !result.spy.spoken.isEmpty || bannerSeen,
                    "\(style) \(environment) dropped the warning"
                )
            }
        }
    }

    func testTheWrapperNeverChangesTheSpokenLine() {
        let line = "Curves ahead for the next half mile, keep it under 20 mph."
        let result = run(style: .all, environment: WarningEnvironment(screenVisible: true, hapticAvailable: true), line: line)
        XCTAssertEqual(result.spy.spoken, [line])
        XCTAssertEqual(result.alerts.map(\.line), [line])
    }

    func testHapticOnlyDoesNotSpeakButVibratesAndPostsTheBanner() {
        let result = run(style: .hapticOnly, environment: WarningEnvironment(screenVisible: true, hapticAvailable: true))
        XCTAssertEqual(result.spy.taps, 1)
        XCTAssertTrue(result.spy.spoken.isEmpty)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts[0].delivery.banner)
    }

    func testVisualOnlyOnTheDriveScreenPostsABannerWithoutVibratingOrSpeaking() {
        let result = run(style: .visualOnly, environment: WarningEnvironment(screenVisible: true, hapticAvailable: true))
        XCTAssertEqual(result.spy.taps, 0)
        XCTAssertTrue(result.spy.spoken.isEmpty)
        XCTAssertEqual(result.alerts.count, 1)
    }

    func testVisualOnlyWithTheScreenOffVibrates() {
        let result = run(style: .visualOnly, environment: WarningEnvironment(screenVisible: false, hapticAvailable: true))
        XCTAssertEqual(result.spy.taps, 1)
        XCTAssertTrue(result.spy.spoken.isEmpty)
    }

    @MainActor
    func testVisualOnlyVibratesIfScreenDisappearsBetweenTapAndBanner() throws {
        let spy = SpyPrompt()
        var environment = WarningEnvironment(screenVisible: true, hapticAvailable: true)
        let prompt = StyledPrompt(
            inner: spy,
            style: { .visualOnly },
            environment: { environment },
            relay: WarningAlertRelay()
        )
        prompt.playCurveTap()
        environment.screenVisible = false
        try prompt.speakWarning("Sharp turn ahead.")
        XCTAssertEqual(spy.taps, 1)
        XCTAssertTrue(spy.spoken.isEmpty)
    }

    func testStandardStyleSpeaksAndVibratesExactlyOncePerWarning() {
        let result = run(style: .speechAndHaptic, environment: WarningEnvironment(screenVisible: true, hapticAvailable: true))
        XCTAssertEqual(result.spy.taps, 1)
        XCTAssertEqual(result.spy.spoken.count, 1)
    }

    func testTripLifecycleCallsPassThrough() {
        final class Lifecycle: PromptPlaying {
            var calls: [String] = []
            func speakWarning(_ line: String) throws {}
            func holdForTrip() { calls.append("hold") }
            func prepareHaptics() { calls.append("prepare") }
            func releaseAfterTrip() { calls.append("release") }
        }
        let inner = Lifecycle()
        let prompt = StyledPrompt(inner: inner)
        prompt.holdForTrip()
        prompt.prepareHaptics()
        prompt.releaseAfterTrip()
        XCTAssertEqual(inner.calls, ["hold", "prepare", "release"])
    }

    // MARK: VoiceOver

    func testVoiceOverStaysQuietWhenTheWarningIsSpoken() {
        let alert = WarningAlert(line: "Slow to 25 mph", delivery: WarningDelivery(speech: true, haptic: true, banner: true))
        XCTAssertNil(voiceOverAnnouncement(for: alert, voiceOverRunning: true))
    }

    func testVoiceOverAnnouncesWhenTheVoiceIsOff() {
        let alert = WarningAlert(line: "Slow to 25 mph", delivery: WarningDelivery(speech: false, haptic: true, banner: true))
        XCTAssertEqual(voiceOverAnnouncement(for: alert, voiceOverRunning: true), "Slow to 25 mph")
        XCTAssertNil(voiceOverAnnouncement(for: alert, voiceOverRunning: false))
    }

    func testTheRelayCarriesAlertsToItsHandler() {
        let relay = WarningAlertRelay()
        var received: [String] = []
        relay.handler = { received.append($0.line) }
        relay.post(WarningAlert(line: "a", delivery: WarningDelivery(speech: true, haptic: true, banner: false)))
        XCTAssertEqual(received, ["a"])
    }
}
