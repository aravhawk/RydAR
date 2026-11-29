import XCTest
@testable import RydAR

final class TraceTests: XCTestCase {
    func testTrace() throws {
        guard let out = ProcessInfo.processInfo.environment["TRACE_OUT"] else { return }
        let baseLat = 36.0, baseLon = -94.0
        func curve(_ id: String, north: Double, east: Double = 0, radius: Double, length: Double = 40, road: String = "Test Rd") -> Curve {
            var pts: [MapPoint] = []
            var c = north
            while c <= north + length + 0.01 {
                pts.append(MapPoint(longitude: baseLon + east / Geo.metersPerDegreeLongitude(baseLat), latitude: baseLat + c / Geo.metersPerDegreeLatitude))
                c += 10
            }
            return Curve(id: id, county: "Benton", roadName: road, surface: .paved, radiusFeet: radius, deflectionDegrees: 45, qualityFlags: "", roadClass: "County", roadDesign: "Single Carriageway", closedLoop: false, latitude: pts[0].latitude, longitude: pts[0].longitude, minLatitude: pts.first!.latitude, maxLatitude: pts.last!.latitude, minLongitude: pts[0].longitude, maxLongitude: pts[0].longitude, coordinates: pts)
        }
        var lines: [String] = []
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var scenario = 0
        for speed in [6.0, 10, 14, 18, 22, 28] {
            for radius in [60.0, 120, 200, 350] {
                for mode in [DriverMode.adult, .under18] {
                    for chained in [false, true] {
                        scenario += 1
                        var curves = [curve("a", north: 220, radius: radius)]
                        if chained { curves.append(curve("b", north: 300, radius: radius * 0.6)) }
                        var matcher = TripMatcher()
                        matcher.begin(driverMode: mode)
                        var north = 0.0
                        var i = 0
                        while north < 420 {
                            let now = t0.addingTimeInterval(Double(i))
                            let fix = LocationFix(latitude: baseLat + north / Geo.metersPerDegreeLatitude, longitude: baseLon, speedMps: speed, speedAccuracyMps: 0.3, courseDegrees: 0, horizontalAccuracyMeters: 5, timestamp: now)
                            let u = matcher.ingest(fix: fix, nearby: curves, braking: i % 7 == 3, now: now)
                            lines.append("\(scenario) \(i) \(String(describing: u.prompt)) \(u.spokenLine ?? "-") \(u.matchedCurveID ?? "-") \(u.matchConfidence) \(u.matchStreak) \(u.junctionAmbiguous) \(String(describing: u.lookAheadMeters)) \(String(describing: u.distanceMeters)) \(u.completed) \(String(describing: u.advisoryNotice)) \(String(describing: u.advisoryWarning)) \(String(describing: u.promptSpeedMPH))")
                            north += speed
                            i += 1
                        }
                    }
                }
            }
        }
        try lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }
}
