import XCTest
import Foundation

/// WS18 UI test support. These tests need tools/ci/sim_host_agent.py running on the Mac, because an XCUITest cannot
/// call simctl. tools/ci/run_ui_tests.sh starts it and passes its address as TEST_RUNNER_RYDAR_AGENT.
enum Env {
    static let agent = ProcessInfo.processInfo.environment["RYDAR_AGENT"] ?? "http://127.0.0.1:8765"
    static let packServer = ProcessInfo.processInfo.environment["RYDAR_PACKS"] ?? "https://127.0.0.1:8766"
    static let study = ProcessInfo.processInfo.environment["RYDAR_STUDY"] == "1"
    static let tag = ProcessInfo.processInfo.environment["RYDAR_TAG"] ?? "local"
    static let bundleID = "org.rydar.app"
}

enum Repo {
    static let root: URL = {
        var directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while directory.path != "/", !FileManager.default.fileExists(atPath: directory.appendingPathComponent("fixtures").path) {
            directory.deleteLastPathComponent()
        }
        return directory
    }()

    static func url(_ relative: String) -> URL { root.appendingPathComponent(relative) }

    static func writeJSON(_ object: Any, to relative: String) {
        let url = Repo.url(relative)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: url)
        }
    }

    static func readJSON(_ relative: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url(relative)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

enum HostAgent {
    @discardableResult
    static func call(_ path: String, _ query: [String: String] = [:], method: String = "GET", body: Data? = nil) -> [String: Any] {
        guard var components = URLComponents(string: Env.agent + path) else { return ["ok": false, "error": "bad url"] }
        if !query.isEmpty { components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = components.url else { return ["ok": false, "error": "bad url"] }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 60
        let done = DispatchSemaphore(value: 0)
        var result: [String: Any] = ["ok": false, "error": "no response"]
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                result = object
            } else if let error {
                result = ["ok": false, "error": "\(error)"]
            }
            done.signal()
        }.resume()
        done.wait()
        return result
    }

    static func setLocation(_ latitude: Double, _ longitude: Double) {
        call("/location/set", ["lat": "\(latitude)", "lon": "\(longitude)"])
    }
    static func clearLocation() { call("/location/clear") }
    static func privacy(_ action: String, service: String = "location") {
        call("/privacy", ["action": action, "service": service, "bundle": Env.bundleID])
    }
}

class RydARUITestCase: XCTestCase {
    var app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Location permission") { alert in
            return RydARUITestCase.tapAllow(in: alert)
        }
        let ping = HostAgent.call("/ping")
        XCTAssertEqual(ping["ok"] as? Bool, true, "The host agent is not reachable at \(Env.agent): \(ping). Start tools/ci/sim_host_agent.py.")
        HostAgent.clearLocation()
        HostAgent.call("/ui", ["appearance": "light", "content_size": "large"])
    }

    override func tearDownWithError() throws {
        HostAgent.clearLocation()
        HostAgent.call("/ui", ["appearance": "light", "content_size": "large"])
    }

    /// Launches the debug build with the test hooks on. `reset` clears defaults and installed packs first.
    func launch(onboarded: Bool = true, reset: Bool = true, language: String = "en", extra: [String] = []) {
        app = XCUIApplication()
        var arguments = [
            "-rydar.uiTest", "YES", "-rydar.uiTestAgent", Env.agent, "-rydar.uiTestReset", reset ? "YES" : "NO",
            "-rydar.dashEnabled", "NO",
            "-AppleLanguages", "(\(language))", "-AppleLocale", language == "es" ? "es_US" : "en_US",
        ]
        if onboarded { arguments += ["-rydar.uiTestSeed", "onboarded"] }
        app.launchArguments = arguments + extra
        app.launch()
    }

    func el(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @discardableResult
    func require(_ identifier: String, timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = el(identifier)
        if !element.waitForExistence(timeout: timeout) {
            let texts = app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: " | ")
            XCTFail("\(identifier) never appeared. Static texts: \(texts). Screen:\n\(app.debugDescription.prefix(2000))", file: file, line: line)
        }
        return element
    }

    /// Lazy lists draw only the rows near the screen, so a row below the fold does not exist yet. Scrolls until it does.
    @discardableResult
    func reveal(_ identifier: String, timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = el(identifier)
        var swipes = 0
        while !element.exists && swipes < 40 {
            if element.waitForExistence(timeout: swipes == 0 ? 3 : 0.5) { break }
            scrollPage(up: true)
            swipes += 1
        }
        swipes = 0
        while !element.exists && swipes < 14 {
            if element.waitForExistence(timeout: 0.5) { break }
            scrollPage(up: false)
            swipes += 1
        }
        if !element.exists { return require(identifier, timeout: timeout, file: file, line: line) }
        return element
    }

    func tap(_ identifier: String, timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line) {
        let element = reveal(identifier, timeout: timeout, file: file, line: line)
        scrollIntoView(element)
        element.tap()
    }

    /// Waits for an enabled Start trip button. A rider who has not answered the location request yet taps Continue and answers
    /// the system prompt, so this does too. A timeout names what the Home screen said instead.
    @discardableResult
    func waitForStartTrip(timeout: TimeInterval = 90, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let start = el("startTrip")
        let deadline = Date().addingTimeInterval(timeout)
        var asked = false
        while Date() < deadline {
            if start.exists, start.isEnabled { return start }
            let allow = el("tripLocationContinue")
            if !asked, allow.exists, allow.isHittable {
                asked = true
                allow.tap()
                _ = allowLocationPrompt()
            }
            pause(1)
        }
        let readiness = el("tripReadiness")
        XCTFail("Start trip never became enabled. startTrip exists \(start.exists), readiness text: \(readiness.exists ? readiness.label : "none")",
                file: file, line: line)
        return start
    }

    func scrollIntoView(_ element: XCUIElement, attempts: Int = 14) {
        var tries = 0
        while (!element.exists || !element.isHittable) && tries < attempts {
            scrollPage(up: !element.exists || element.frame.midY > app.frame.midY)
            tries += 1
        }
    }

    private func scrollPage(up: Bool) {
        let collection = app.collectionViews.firstMatch
        let scroll = app.scrollViews.firstMatch
        let viewport = collection.exists ? collection : (scroll.exists ? scroll : app)
        let top = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let bottom = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.70))
        if up {
            bottom.press(forDuration: 0.05, thenDragTo: top)
        } else {
            top.press(forDuration: 0.05, thenDragTo: bottom)
        }
    }

    /// Flips a switch by tapping its trailing edge. The middle of a settings row is the label, which does not toggle.
    func flip(_ identifier: String) {
        let element = el(identifier)
        if !element.exists { tap(identifier, timeout: 30); return }
        scrollIntoView(element)
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func scrollToTop() {
        for _ in 0..<6 { scrollPage(up: false) }
    }

    func revealAboveOnboardingBar(_ element: XCUIElement, until done: () -> Bool = { false }) -> Bool {
        let continueButton = el("finishOnboarding")
        for attempt in 0...40 {
            if done() { return false }
            let window = app.frame
            let bottom = continueButton.exists ? continueButton.frame.minY - 24 : window.maxY - 200
            let top = window.minY + 80
            let frame = element.exists ? element.frame : .zero
            if !frame.isEmpty, frame.midY >= top, frame.midY < bottom, element.isHittable {
                return true
            }
            guard attempt < 40 else { break }
            let target = (top + bottom) / 2
            let delta = frame.isEmpty ? 0.20 : min(0.20, max(0.06, abs(frame.midY - target) / window.height / 2))
            let startY = 0.45 + (frame.isEmpty || frame.midY >= target ? delta / 2 : -delta / 2)
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90 - startY))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        return false
    }

    /// The onboarding location step. The system prompt can already be up when the screen appears, so answer it first.
    func allowLocationInOnboarding(language: String = "en") {
        if allowLocationPrompt(timeout: 3) { return }
        let allow = el("locationContinue")
        let granted = app.staticTexts[language == "es" ? "La ubicación está activada" : "Location is on"]
        var acceptedSystemPrompt = false
        let revealed = revealAboveOnboardingBar(allow) {
            if granted.exists { return true }
            acceptedSystemPrompt = allowLocationPrompt(timeout: 0.1)
            return acceptedSystemPrompt
        }
        if granted.exists || acceptedSystemPrompt { return }
        guard revealed else {
            XCTFail("Onboarding location control did not clear the floating Continue bar")
            return
        }
        allow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        _ = allowLocationPrompt(timeout: 8)
    }

    /// Answers the system location alert with its refusal. False when no alert came up or none of its buttons refuses.
    func denyLocationPrompt(timeout: TimeInterval = 15) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else { return false }
        for label in ["Don’t Allow", "Don't Allow", "No permitir"] {
            let button = alert.buttons.matching(identifier: label).firstMatch
            if button.exists {
                button.tap()
                return true
            }
        }
        return false
    }

    func allowLocationPrompt(timeout: TimeInterval = 15) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else { return false }
        if !Self.tapAllow(in: alert) { alert.buttons.element(boundBy: 1).tap() }
        return true
    }

    /// Taps the first Allow-style button of a permission alert. Querying by label alone can match the same button
    /// twice (location and camera prompts, small screens, iOS 26), which XCTest reports as a failure, so every query
    /// goes through firstMatch.
    static func tapAllow(in alert: XCUIElement) -> Bool {
        let labels = ["Allow While Using App", "Allow Once", "Allow", "Permitir al usar la app", "Permitir una vez"]
        for label in labels {
            let button = alert.buttons.matching(identifier: label).firstMatch
            if button.exists {
                button.tap()
                return true
            }
        }
        return false
    }

    func snap(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        HostAgent.call("/screenshot", ["name": "\(Env.tag)/\(name)"])
    }

    // MARK: probe

    var probeElement: XCUIElement { el("uiTestProbe") }

    func probe() -> [String: Any] {
        guard probeElement.exists, let text = probeElement.value as? String,
              let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return object
    }

    func fixCount() -> Int { probe()["fixes"] as? Int ?? 0 }

    func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// The Help map curves step that follows setup. Taps Not now unless the test says to share.
    func answerHelpMapCurves(share: Bool = false, timeout: TimeInterval = 30) {
        require("helpMapCurvesShare", timeout: timeout)
        tap(share ? "helpMapCurvesShare" : "helpMapCurvesNotNow")
    }

    /// Opens the trip: Start trip, a driver choice, Start. Returns once the drive screen is up.
    func startTrip(as mode: String) {
        waitForStartTrip().tap()
        tap("driver-\(mode)")
        tap("confirmDriver")
    }
}
