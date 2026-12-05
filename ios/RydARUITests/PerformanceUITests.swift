import XCTest

/// Launch time, peak memory and CPU measured on the simulator. These use only launch arguments the Release build also
/// reads, so the same file runs against a Release app. Simulator numbers compare builds with each other. They do not
/// predict an iPhone.
final class PerformanceUITests: XCTestCase {
    private var arguments: [String] {
        ["-rydar.onboardingComplete", "YES", "-rydar.tread", "Not sure", "-rydar.dashEnabled", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchTime() throws {
        let app = XCUIApplication()
        app.launchArguments = arguments
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
            app.terminate()
        }
    }

    func testMemoryCpuAndClockAcrossScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = arguments
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        app.launch()
        measure(metrics: [XCTMemoryMetric(application: app), XCTCPUMetric(application: app), XCTClockMetric()], options: options) {
            let open = app.descendants(matching: .any).matching(identifier: "openMap").firstMatch
            if open.waitForExistence(timeout: 20) { open.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            app.navigationBars.buttons.firstMatch.tap()
            let settings = app.descendants(matching: .any).matching(identifier: "settings").firstMatch
            if settings.waitForExistence(timeout: 10) { settings.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            app.navigationBars.buttons.firstMatch.tap()
        }
    }
}

/// Diagnostic for the hosted iOS 17.5 busy main thread after a push (tools/ci/run_ui_tests.sh probe mode). Skipped unless
/// RYDAR_BUSY_PROBE is set. It prints how long Tap takes (which includes the wait for the app to go idle).
final class BusyProbeUITests: XCTestCase {
    private let hooks = ["-rydar.uiTest", "YES", "-rydar.uiTestReset", "YES", "-rydar.uiTestSeed", "onboarded", "-rydar.dashEnabled", "NO",
                         "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    private let plain = ["-rydar.onboardingComplete", "YES", "-rydar.tread", "Not sure", "-rydar.dashEnabled", "NO",
                         "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RYDAR_BUSY_PROBE"] != nil)
        continueAfterFailure = false
    }

    private func push(_ identifier: String, arguments: [String], name: String) {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        let button = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 60))
        let start = Date()
        button.tap()
        print("BUSYPROBE \(name) tapSeconds=\(String(format: "%.1f", Date().timeIntervalSince(start)))")
        let shown = Date()
        let appeared = app.navigationBars.firstMatch.waitForExistence(timeout: 90)
        print("BUSYPROBE \(name) navBarAppeared=\(appeared) afterSeconds=\(String(format: "%.1f", Date().timeIntervalSince(shown)))")
    }

    func testSettingsWithHooks() { push("settings", arguments: hooks, name: "settings-hooks") }
    func testSettingsWithoutHooks() { push("settings", arguments: plain, name: "settings-plain") }
    func testMapWithHooks() { push("openMap", arguments: hooks, name: "map-hooks") }
    func testMapWithoutHooks() { push("openMap", arguments: plain, name: "map-plain") }

    private func variant(_ names: [String]) {
        push("settings", arguments: plain + names.flatMap { ["-rydar.exp." + $0, "YES"] }, name: "settings-\(names.joined(separator: "+"))")
    }

    func testVariantNoTint() { variant(["noTint"]) }
    func testVariantNoOverlay() { variant(["noOverlay"]) }
    func testVariantNoScheme() { variant(["noScheme"]) }
    func testVariantNoAlert() { variant(["noAlert"]) }
    func testVariantNoSheet() { variant(["noSheet"]) }
    func testVariantAll() { variant(["noTint", "noOverlay", "noScheme", "noAlert", "noSheet"]) }

    func testAppleSettingsControl() {
        let app = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        app.launch()
        let general = app.cells["General"].firstMatch
        XCTAssertTrue(general.waitForExistence(timeout: 60))
        let start = Date()
        general.tap()
        print("BUSYPROBE apple-settings tapSeconds=\(String(format: "%.1f", Date().timeIntervalSince(start)))")
        let shown = Date()
        let appeared = app.navigationBars["General"].waitForExistence(timeout: 90)
        print("BUSYPROBE apple-settings navBarAppeared=\(appeared) afterSeconds=\(String(format: "%.1f", Date().timeIntervalSince(shown)))")
    }
}
