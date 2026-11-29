import XCTest
import Foundation
@testable import RydAR

/// D2 on real data: how many curves the caution covers, and what it does to drives over real
/// Arkansas hairpins and over ordinary curves. Set RYDAR_WS15_REPORT to write the table as markdown.
final class SharpTurnReplayTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_792_000_000)

    private func fixes(along curve: Curve, reversed: Bool, speed: Double) -> [LocationFix] {
        var coordinates = curve.coordinates
        if reversed { coordinates.reverse() }
        let lat0 = coordinates[0].latitude
        let lon0 = coordinates[0].longitude
        let scale = Geo.metersPerDegreeLongitude(lat0)
        var local = coordinates.map { (east: ($0.longitude - lon0) * scale, north: ($0.latitude - lat0) * Geo.metersPerDegreeLatitude) }
        func unit(_ a: (east: Double, north: Double), _ b: (east: Double, north: Double)) -> (east: Double, north: Double) {
            let length = max(1e-6, hypot(b.east - a.east, b.north - a.north))
            return ((b.east - a.east) / length, (b.north - a.north) / length)
        }
        let head = unit(local[0], local[1])
        let tail = unit(local[local.count - 2], local[local.count - 1])
        local.insert((-head.east * 450, -head.north * 450), at: 0)
        let end = local[local.count - 1]
        local.append((end.east + tail.east * 150, end.north + tail.north * 150))
        var distances = [0.0]
        for index in 1..<local.count {
            distances.append(distances[index - 1] + hypot(local[index].east - local[index - 1].east, local[index].north - local[index - 1].north))
        }
        var out: [LocationFix] = []
        var travelled = 0.0
        var second = 0
        while travelled < (distances.last ?? 0) {
            var segment = 1
            while segment < distances.count - 1, distances[segment] < travelled { segment += 1 }
            let a = local[segment - 1]
            let b = local[segment]
            let span = max(1e-6, distances[segment] - distances[segment - 1])
            let t = min(1, max(0, (travelled - distances[segment - 1]) / span))
            let east = a.east + (b.east - a.east) * t
            let north = a.north + (b.north - a.north) * t
            var course = atan2(b.east - a.east, b.north - a.north) * 180 / .pi
            if course < 0 { course += 360 }
            out.append(LocationFix(
                latitude: lat0 + north / Geo.metersPerDegreeLatitude, longitude: lon0 + east / scale,
                speedMps: speed, speedAccuracyMps: 1, courseDegrees: course, horizontalAccuracyMeters: 5,
                timestamp: origin.addingTimeInterval(Double(second))
            ))
            travelled += speed
            second += 1
        }
        return out
    }

    private func drive(_ path: [LocationFix], store: SQLiteCurveStore, sharp: Bool) -> [TripUpdate] {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        matcher.sharpTurnEnabled = sharp
        return path.map { fix in
            let nearby = store.curves(nearLatitude: fix.latitude, longitude: fix.longitude, radiusMeters: 450)
                .filter { Geo.distanceToCurve(latitude: fix.latitude, longitude: fix.longitude, curve: $0) <= 450 }
            return matcher.ingest(fix: fix, nearby: nearby, now: fix.timestamp)
        }
    }

    func testSharpTurnCautionOnRealArkansasData() throws {
        let store = try XCTUnwrap(SQLiteCurveStore(databaseURL: try StudyEndToEndTests.curvesURL()))
        let windows: [(Double, Double)] = [(36.1, -94.0), (35.4, -93.2), (34.8, -92.6), (33.9, -93.0), (35.9, -91.0), (34.5, -91.5)]
        var hairpins: [Curve] = []
        var ordinary: [Curve] = []
        var seenCandidates = 0
        for (lat, lon) in windows {
            let found = store.curves(nearLatitude: lat, longitude: lon, radiusMeters: 15_000)
            let candidates = found.filter(SharpTurnCaution.qualifies)
            seenCandidates += candidates.count
            hairpins += candidates.filter { $0.coordinates.count >= 3 }.prefix(25)
            ordinary += found.filter { canWarn(on: $0) && $0.coordinates.count >= 4 }.prefix(40)
        }
        XCTAssertGreaterThan(hairpins.count, 40)
        XCTAssertGreaterThan(ordinary.count, 150)

        var hairpinDrives = 0
        var cautioned = 0
        var cautionDistances: [Double] = []
        for curve in hairpins {
            for reversed in [false, true] {
                let path = fixes(along: curve, reversed: reversed, speed: 15)
                guard path.count > 5 else { continue }
                hairpinDrives += 1
                let off = drive(path, store: store, sharp: false)
                let on = drive(path, store: store, sharp: true)
                XCTAssertTrue(zip(off, on).allSatisfy { $0.0.prompt == $0.1.prompt || $0.1.sharpTurnCaution })
                if let index = on.firstIndex(where: { $0.sharpTurnCaution }) {
                    cautioned += 1
                    cautionDistances.append(Geo.distanceToCurve(latitude: path[index].latitude, longitude: path[index].longitude, curve: curve))
                }
            }
        }
        var ordinaryDrives = 0
        var differingFixes = 0
        var differingThatAreCaution = 0
        var drivesWithCaution = 0
        for curve in ordinary {
            let path = fixes(along: curve, reversed: false, speed: 18)
            guard path.count > 5 else { continue }
            ordinaryDrives += 1
            let off = drive(path, store: store, sharp: false)
            let on = drive(path, store: store, sharp: true)
            var any = false
            for (a, b) in zip(off, on) where a.prompt != b.prompt || a.spokenLine != b.spokenLine || a.matchedCurveID != b.matchedCurveID || a.screeningRange != b.screeningRange {
                differingFixes += 1
                if b.sharpTurnCaution { differingThatAreCaution += 1; any = true }
            }
            if any { drivesWithCaution += 1 }
        }
        cautionDistances.sort()
        let median = cautionDistances.isEmpty ? 0 : cautionDistances[cautionDistances.count / 2]
        let table = """
        | measure | value |
        |---|---|
        | Arkansas curves in the six sampled windows that qualify for the caution | \(seenCandidates) |
        | real hairpin drives replayed (both ways, 15 m/s, clean GPS) | \(hairpinDrives) |
        | drives that got the caution | \(cautioned) |
        | drives with no caution (already inside the minimum warning distance, or a neighbour took the lock) | \(hairpinDrives - cautioned) |
        | median distance to the hairpin when the caution spoke | \(String(format: "%.0f", median)) m |
        | ordinary-curve drives replayed (18 m/s) | \(ordinaryDrives) |
        | fixes where flag on and flag off differ on those drives | \(differingFixes) |
        | of those, fixes that are the sharp-turn caution | \(differingThatAreCaution) |
        | ordinary drives that picked up a caution from a hairpin beside the route | \(drivesWithCaution) |
        """
        print("SHARP-TURN-REPLAY\n" + table)
        if let path = ProcessInfo.processInfo.environment["RYDAR_WS15_REPORT"], let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data("### Sharp-turn caution on real Arkansas data\n\n\(table)\n\n".utf8))
            try? handle.close()
        }
        XCTAssertEqual(differingFixes, differingThatAreCaution, "flag on changes nothing about ordinary curves except by adding the caution")
        XCTAssertGreaterThan(cautioned, hairpinDrives / 2)
    }
}
