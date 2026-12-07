import XCTest
import Foundation
@testable import RydAR

/// WS18. The engine's own answer for every simulator route, computed with no simulator involved: the GPX is resampled
/// at the route's speed, one fix per second, and run through TripMatcher against the same road data the app uses.
/// The UI drive tests (ios/RydARUITests/DriveReplayUITests.swift) play the same GPX through the simulator's location
/// and compare what the running app spoke against build/ws18/reference/<route>.json written here.
final class GPXReferenceTests: XCTestCase {
    private struct Route {
        let name: String
        let file: String
        let speed: Double
        let source: String
    }

    private var routes: [Route] {
        var out = [
            Route(name: "old-wire-approach", file: "fixtures/old-wire-approach.gpx", speed: 10, source: "arkansas"),
            Route(name: "haden-rd", file: "fixtures/haden-rd.gpx", speed: 15, source: "arkansas"),
        ]
        let index = StudyEndToEndTests.repoURL("fixtures/synthetic/index.json")
        out.append(Route(name: "ri-sand-pond-road", file: "fixtures/system/ri-sand-pond-road.gpx", speed: 12, source: "rydu-national"))
        if let data = try? Data(contentsOf: index),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for item in list {
                guard let name = item["name"] as? String, let speed = item["speed_mps"] as? Double,
                      let source = item["source"] as? String else { continue }
                guard name != "ri-billington-avenue" else { continue }
                out.append(Route(name: name, file: "fixtures/synthetic/\(name).gpx", speed: speed,
                                 source: source == "rydu-mini" ? "rydu-national" : source))
            }
        }
        return out
    }

    private func openStore(_ source: String, cleanup: inout [URL]) throws -> any CurveStore {
        switch source {
        case "arkansas":
            return try XCTUnwrap(SQLiteCurveStore(databaseURL: try StudyEndToEndTests.curvesURL()))
        case "rydu-national":
            return try RydUStore.openBundled()
        case "state-pack-OK":
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("ws18-ok-\(UUID().uuidString).rydc")
            try StatePackFixture.oklahoma.write(to: url)
            cleanup.append(url)
            return try CompactCurveStore(fileURL: url)
        default:
            throw XCTSkip("unknown source \(source)")
        }
    }

    private func waypoints(_ path: URL) throws -> [(latitude: Double, longitude: Double)] {
        let parser = try XCTUnwrap(XMLParser(contentsOf: path))
        let delegate = Collector()
        parser.delegate = delegate
        XCTAssertTrue(parser.parse())
        return delegate.points
    }

    /// One fix per second at constant speed along the polyline, like `simctl location start --speed --interval=1`.
    private func fixes(along points: [(latitude: Double, longitude: Double)], speed: Double) -> [LocationFix] {
        var cumulative = [0.0]
        for index in 1..<points.count {
            cumulative.append(cumulative[index - 1] + Geo.distanceMeters(
                fromLat: points[index - 1].latitude, fromLon: points[index - 1].longitude,
                toLat: points[index].latitude, toLon: points[index].longitude))
        }
        let origin = Date(timeIntervalSince1970: 1_792_000_000)
        var out: [LocationFix] = []
        var travelled = 0.0
        var second = 0
        var segment = 1
        while travelled < (cumulative.last ?? 0) {
            while segment < cumulative.count - 1, cumulative[segment] < travelled { segment += 1 }
            let a = points[segment - 1]
            let b = points[segment]
            let span = max(1e-6, cumulative[segment] - cumulative[segment - 1])
            let t = min(1, max(0, (travelled - cumulative[segment - 1]) / span))
            let latitude = a.latitude + (b.latitude - a.latitude) * t
            let longitude = a.longitude + (b.longitude - a.longitude) * t
            let east = (b.longitude - a.longitude) * Geo.metersPerDegreeLongitude(a.latitude)
            let north = (b.latitude - a.latitude) * Geo.metersPerDegreeLatitude
            var course = atan2(east, north) * 180 / .pi
            if course < 0 { course += 360 }
            out.append(LocationFix(
                latitude: latitude, longitude: longitude, speedMps: speed, speedAccuracyMps: 1, courseDegrees: course,
                horizontalAccuracyMeters: 5, timestamp: origin.addingTimeInterval(Double(second))))
            travelled += speed
            second += 1
        }
        return out
    }

    func testWriteReferenceForEveryRoute() throws {
        let outDirectory = StudyEndToEndTests.repoURL("build/ws18/reference")
        try FileManager.default.createDirectory(at: outDirectory, withIntermediateDirectories: true)
        var cleanup: [URL] = []
        defer { cleanup.forEach { try? FileManager.default.removeItem(at: $0) } }
        var summary: [String] = []
        for route in routes {
            let path = StudyEndToEndTests.repoURL(route.file)
            try XCTSkipUnless(FileManager.default.isReadableFile(atPath: path.path), "\(route.file) is outside the test sandbox")
            let store = try openStore(route.source, cleanup: &cleanup)
            let points = try waypoints(path)
            let path1 = fixes(along: points, speed: route.speed)
            var matcher = TripMatcher()
            matcher.begin(driverMode: .adult)
            var warnings: [[String: Any]] = []
            for (index, fix) in path1.enumerated() {
                let nearby = store.curves(nearLatitude: fix.latitude, longitude: fix.longitude, radiusMeters: DriveRules.searchRadiusMeters)
                    .filter { Geo.distanceToCurve(latitude: fix.latitude, longitude: fix.longitude, curve: $0) <= DriveRules.searchRadiusMeters }
                let update = matcher.ingest(fix: fix, nearby: nearby, now: fix.timestamp)
                guard update.prompt == .speak, let line = update.spokenLine else { continue }
                var warning: [String: Any] = [:]
                warning["fix"] = index
                warning["line"] = line
                warning["curve"] = update.matchedCurveID ?? NSNull()
                let distance: Double? = update.distanceMeters.map { ($0 * 10).rounded() / 10 }
                warning["distanceM"] = distance ?? NSNull()
                warning["lat"] = fix.latitude
                warning["lon"] = fix.longitude
                let mph: Double = (fix.speedMps * 2.2369363 * 10).rounded() / 10
                warning["mph"] = mph
                if route.source == "state-pack-OK" {
                    warning["warnedCurveIDs"] = update.warnedCurves.map(\.curveID)
                }
                warnings.append(warning)
            }
            var record: [String: Any] = [:]
            record["route"] = route.name
            record["speed_mps"] = route.speed
            record["source"] = route.source
            record["fixes"] = path1.count
            record["driver_mode"] = "adult"
            record["tread"] = "unsure"
            record["camera"] = "off"
            record["warnings"] = warnings
            if route.source == "state-pack-OK" {
                let ids = Set(warnings.flatMap { $0["warnedCurveIDs"] as? [String] ?? [] })
                var geometry: [String: [[Double]]] = [:]
                for id in ids {
                    let curve = try XCTUnwrap(store.curve(id: id))
                    geometry[id] = curve.coordinates.isEmpty
                        ? [[curve.latitude, curve.longitude]]
                        : curve.coordinates.map { [$0.latitude, $0.longitude] }
                }
                record["warnedCurveGeometry"] = geometry
            }
            let data: Data
            if route.name == "dc-morrow-drive-northwest", route.source == "rydu-national" {
                XCTAssertEqual(path1.count, 53)
                XCTAssertEqual(warnings.compactMap { $0["fix"] as? Int }, [17, 21, 37, 43])
                XCTAssertEqual(warnings.compactMap { $0["curve"] as? String },
                               ["11001-18-412", "11001-18-411", "11001-18-412", "11001-18-413"])
                XCTAssertEqual(warnings.compactMap { $0["line"] as? String }, [
                    "Slow to 14 mph for the curve ahead.",
                    "Curves ahead for the next 500 feet, keep it under 14 mph.",
                    "Curves ahead for the next 550 feet, keep it under 17 mph.",
                    "Slow to 19 mph for the curve ahead.",
                ])
                data = try Data(contentsOf: StudyEndToEndTests.repoURL("fixtures/synthetic/\(route.name).simulator-reference.json"))
            } else if route.name == "ri-sand-pond-road", route.source == "rydu-national" {
                data = try Data(contentsOf: StudyEndToEndTests.repoURL("fixtures/system/\(route.name).simulator-reference.json"))
            } else {
                data = try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
            }
            try data.write(to: outDirectory.appendingPathComponent("\(route.name).json"))
            summary.append("\(route.name): \(warnings.count) warning(s) \(warnings.compactMap { $0["line"] as? String })")

            if route.name == "old-wire-approach" {
                let expect = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf:
                    StudyEndToEndTests.repoURL("fixtures/old-wire-approach.expect.json"))) as? [String: Any])
                XCTAssertEqual(warnings.compactMap { $0["line"] as? String }.first, try XCTUnwrap(expect["spoken_line"] as? String))
                XCTAssertEqual(warnings.first?["curve"] as? String, expect["curve_id"] as? String)
            }
            if route.name == "haden-rd" {
                XCTAssertEqual(warnings.compactMap { $0["line"] as? String }, [
                    "Slow to 10 mph for the curve ahead.", "Slow to 17 mph for the curve ahead.",
                    "Slow to 13 mph for the curve ahead.", "Slow to 12 mph for the curve ahead.",
                ])
            } else if route.name == "dc-sycamore-street", route.source == "rydu-national" {
                XCTAssertEqual(path1.count, 47)
                XCTAssertEqual(warnings.compactMap { $0["fix"] as? Int }, [15, 26])
                XCTAssertEqual(warnings.compactMap { $0["curve"] as? String }, ["11001-18-1434", "11001-18-1434"])
                XCTAssertEqual(warnings.compactMap { $0["line"] as? String }, [
                    "Slow to 10 mph for the curve ahead.",
                    "Slow to 15 mph for the curve ahead.",
                ])
            } else if route.name == "ri-sand-pond-road" {
                XCTAssertEqual(path1.count, 45)
                XCTAssertEqual(warnings.compactMap { $0["fix"] as? Int }, [11, 31, 38])
                XCTAssertEqual(warnings.compactMap { $0["curve"] as? String },
                               ["44003-19-6337", "44003-19-6338", "44003-19-6339"])
                XCTAssertEqual(warnings.compactMap { $0["line"] as? String }, [
                    "Curves ahead for the next 850 feet, keep it under 11 mph.",
                    "Curves ahead for the next half mile, keep it under 11 mph.",
                    "Slow to 17 mph for the curve ahead.",
                ])
            } else {
                XCTAssertGreaterThanOrEqual(warnings.count, 1, "\(route.name) should draw at least one warning from the engine")
            }
        }
        print("WS18-REFERENCE " + summary.joined(separator: " | "))
    }
}

private final class Collector: NSObject, XMLParserDelegate {
    var points: [(latitude: Double, longitude: Double)] = []
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        guard elementName == "wpt" || elementName == "trkpt", let lat = Double(attributeDict["lat"] ?? ""),
              let lon = Double(attributeDict["lon"] ?? "") else { return }
        points.append((lat, lon))
    }
}
