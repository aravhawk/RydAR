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

    /// v3: the Curve Brief for the bundled demo route, read from the curve data on the phone. Compare this
    /// run's memory and clock with testMemoryCpuAndClockAcrossScreens on the same device.
    func testMemoryCpuAndClockThroughCurveBrief() throws {
        let app = XCUIApplication()
        app.launchArguments = arguments
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        app.launch()
        measure(metrics: [XCTMemoryMetric(application: app), XCTCPUMetric(application: app), XCTClockMetric()], options: options) {
            let open = app.descendants(matching: .any).matching(identifier: "openCurveBrief").firstMatch
            if open.waitForExistence(timeout: 20) { open.tap() }
            let demo = app.descendants(matching: .any).matching(identifier: "demoRoute").firstMatch
            if demo.waitForExistence(timeout: 10) { demo.tap() }
            _ = app.descendants(matching: .any).matching(identifier: "briefSummary").firstMatch.waitForExistence(timeout: 20)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }
}
