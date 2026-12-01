import XCTest

final class DriveUnitsUITests: RydARUITestCase {
    private let route = "old-wire-approach"

    func testEnglishImperialWarningAndDistance() {
        verify(language: "en", metric: false, speedUnit: "mph", distance: "^Next curve in \\d+(?:\\.\\d+)? (?:ft|mi)\\b",
               spoken: "Slow to 11 mph for the curve ahead.")
    }

    func testSpanishMetricWarningAndDistanceAfterRelaunch() {
        verify(language: "es", metric: true, speedUnit: "km/h", distance: "^Próxima curva en \\d+(?:[.,]\\d+)? (?:m|km)\\b",
               spoken: "Reduzca a 17 kilómetros por hora para la curva que viene.")
    }

    private func verify(language: String, metric: Bool, speedUnit: String, distance: String, spoken: String) {
        let fixture = DriveReplayUITests.routeInfo(route, speed: 10)
        HostAgent.privacy("grant")
        HostAgent.setLocation(fixture.start.0, fixture.start.1)
        launch(language: language)
        tap("settings")
        if language == "es" {
            XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 10))
        }
        let setting = reveal("metricUnits")
        if setting.value as? String != (metric ? "1" : "0") { flip("metricUnits") }
        XCTAssertEqual(setting.value as? String, metric ? "1" : "0")
        app.terminate()

        launch(onboarded: false, reset: false, language: language)
        startTrip(as: "adult")
        require("pauseTrip", timeout: 45)
        pause(2)
        let tag = "\(language)-\(metric ? "metric" : "imperial")"
        HostAgent.call("/events/open", ["name": tag])
        let playback = HostAgent.call("/location/start", ["route": route, "speed": "10", "interval": "1"])
        XCTAssertEqual(playback["ok"] as? Bool, true, "\(playback)")
        defer { HostAgent.clearLocation() }

        let deadline = Date().addingTimeInterval(fixture.seconds + 25)
        var labels = Set<String>()
        var warning: String?
        var curve: String?
        let matchesReadout: (String) -> Bool = { label in
            label.contains(spoken) && label.hasSuffix(" " + speedUnit) &&
                label.range(of: distance, options: .regularExpression) != nil
        }
        while Date() < deadline {
            let readout = el("driveReadout")
            if readout.exists { labels.insert(readout.label) }
            let events = probe()["events"] as? [[String: Any]] ?? []
            if let event = events.first(where: { $0["type"] as? String == "curve" }) {
                warning = event["line"] as? String
                curve = event["curve"] as? String
            }
            if let warning, warning != spoken || labels.contains(where: matchesReadout) {
                snap(tag)
                break
            }
            pause(0.7)
        }

        Repo.writeJSON(["labels": labels.sorted(), "warning": warning ?? "", "curve": curve ?? ""],
                       to: "build/ws18/observed/units-\(tag).json")
        XCTAssertEqual(warning, spoken)
        XCTAssertEqual(curve, "007-2-3")
        XCTAssertTrue(labels.contains(where: matchesReadout),
                      "No readout with the exact advisory, range in \(speedUnit), and expected distance units: \(labels)")
    }
}
