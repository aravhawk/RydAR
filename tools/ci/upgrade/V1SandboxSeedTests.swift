import Foundation
import XCTest
@testable import RydAR

final class V1SandboxSeedTests: XCTestCase {
    func testCreateHistoryInV1AppContainer() throws {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, "1.0.0")
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: "rydar.onboardingComplete")
        defaults.set(false, forKey: "rydar.uploadOptIn")
        defaults.set(UnitSystem.metric.rawValue, forKey: UnitSystem.key)
        TreadStore.save(.unsure)

        let route = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "old-wire-approach", withExtension: "gpx"))
        let parser = try XCTUnwrap(XMLParser(contentsOf: route))
        let collector = UpgradeWaypoints()
        parser.delegate = collector
        XCTAssertTrue(parser.parse())
        XCTAssertGreaterThan(collector.points.count, 30)

        let engine = try TripEngine.bundled()
        let start = Date()
        try engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
        defer { engine.endTrip() }
        var completed = 0
        for (index, point) in collector.points.enumerated() {
            let a = collector.points[min(index, collector.points.count - 2)]
            let b = collector.points[min(index + 1, collector.points.count - 1)]
            let heading = atan2((b.lon - a.lon) * cos(a.lat * .pi / 180), b.lat - a.lat) * 180 / .pi
            let moment = start.addingTimeInterval(Double(index))
            let fix = LocationFix(latitude: point.lat, longitude: point.lon, speedMps: 10,
                                  speedAccuracyMps: 1, courseDegrees: (heading + 360).truncatingRemainder(dividingBy: 360),
                                  horizontalAccuracyMeters: 5, timestamp: moment)
            completed += engine.handle(fix: fix, now: moment).completed.count
        }
        XCTAssertGreaterThan(completed, 0, "The production v1 engine did not complete a fixture pass")
    }
}

private final class UpgradeWaypoints: NSObject, XMLParserDelegate {
    var points: [(lat: Double, lon: Double)] = []

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        if name == "wpt", let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init) {
            points.append((lat, lon))
        }
    }
}
