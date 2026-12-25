import XCTest
import Foundation
@testable import RydAR

/// The whole-US file (RYDU). The mini fixture is 40 real curves of DC and RI with the export lines they were built from,
/// so every decoded field is checked against text that did not come from the encoder. The Delaware fixture is a real state
/// (13,334 curves) used to measure lookup latency and memory; the numbers are printed as "RYDU-MEASURE" lines in the test log.
/// The same file is compiled and run on Linux by tools/replay (swift test).
final class RydUStoreTests: XCTestCase {
    func testGammaWindowMatchesScalarIncludingTruncationAndCap() {
        func verify(_ input: [UInt8], count: Int) {
            input.withUnsafeBufferPointer { buffer in
                var reader = RydUBitReader(bytes: buffer)
                var position = 0
                func bit() -> Int {
                    defer { position += 1 }
                    let byte = position >> 3
                    guard byte < input.count else { return 0 }
                    return Int(input[byte] >> UInt8(7 - (position & 7))) & 1
                }
                for i in 0..<count {
                    var zeros = 0
                    while bit() == 0, zeros < 40 { zeros += 1 }
                    var value = 1
                    for _ in 0..<zeros { value = value << 1 | bit() }
                    let gamma = value - 1
                    let signed = i.isMultiple(of: 2)
                    let expected = signed ? (gamma & 1 == 0 ? gamma / 2 : -(gamma + 1) / 2) : gamma
                    let actual = signed ? reader.signed() : reader.gamma()
                    if actual != expected {
                        XCTFail("gamma mismatch after \(i) reads: \(input); expected \(expected), got \(actual)")
                        return
                    }
                }
            }
        }
        verify([], count: 4)
        for short in 0...UInt16.max {
            let first = UInt8(short >> 8)
            let second = UInt8(truncatingIfNeeded: short)
            verify([first, second], count: 3)
            verify([first, second, 0x37, 0xBC, 0x52, 0xE4, 0x7F, 0xAD], count: 9)
        }
        for byte in UInt8.min...UInt8.max { verify([byte], count: 3) }
        // Prefix lengths around the 40-zero cap, all bit alignments, and incomplete tails.
        for zeros in 35...44 {
            for offset in 0...7 {
                let prefix = Array(repeating: UInt8(1), count: offset)
                    + Array(repeating: UInt8(0), count: zeros) + [1]
                let bits = prefix + (0..<64).map { UInt8(($0 * 13 + $0 / 3) & 1) }
                var packed = [UInt8](repeating: 0, count: (bits.count + 7) / 8)
                for (i, bit) in bits.enumerated() { packed[i >> 3] |= bit << UInt8(7 - (i & 7)) }
                for end in 0...packed.count { verify(Array(packed.prefix(end)), count: 24) }
            }
        }
        var state: UInt64 = 0x72D0_5EED
        for index in 0..<1024 {
            var bytes: [UInt8] = []
            for _ in 0..<(index % 64 + 1) {
                state = state &* 6_364_136_223_846_793_005 &+ 1
                bytes.append(UInt8(truncatingIfNeeded: state >> 32))
            }
            verify(bytes, count: 32)
        }
    }

    private struct Line {
        var id: String
        var county: String
        var name: String
        var paved: Bool
        var radiusCode: Int
        var radiusExact: Double?
        var exactRadius: Double
        var deflection: Int
        var x: [Int]
        var y: [Int]
    }

    private func expectedLines() -> [Line] {
        RydUFixtures.miniExpected.split(separator: "\n").map { raw in
            let f = raw.components(separatedBy: "\t")
            let numbers = f[11].split(separator: " ").compactMap { Int($0) }
            return Line(
                id: "\(f[0])-\(f[1])-\(f[2])", county: f[4], name: f[5], paved: f[6] == "1", radiusCode: Int(f[7])!,
                radiusExact: Int(f[7])! == 0 ? Double(f[10]) : nil, exactRadius: Double(f[10])!, deflection: Int(f[8])!,
                x: stride(from: 0, to: numbers.count, by: 2).map { numbers[$0] },
                y: stride(from: 1, to: numbers.count, by: 2).map { numbers[$0] }
            )
        }
    }

    private func store(_ data: Data) throws -> RydUStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rydu-\(UUID().uuidString).rydu")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try RydUStore(fileURL: url)
    }

    private func expectedCurve(_ line: Line) -> Curve {
        let lats = line.y.map { Double($0) / 1e5 }
        let lons = line.x.map { Double($0) / 1e5 }
        return Curve(
            id: line.id, county: line.county, roadName: line.name, surface: line.paved ? .paved : .unpaved,
            radiusFeet: line.radiusExact ?? Double(line.radiusCode) * 0.01, deflectionDegrees: Double(line.deflection),
            qualityFlags: "", roadClass: "", closedLoop: false, latitude: lats[0], longitude: lons[0],
            minLatitude: lats.min()!, maxLatitude: lats.max()!, minLongitude: lons.min()!, maxLongitude: lons.max()!,
            coordinates: zip(lons, lats).map { MapPoint(longitude: $0, latitude: $1) }
        )
    }

    func testFlagIsOnByDefaultAndMayBeOverridden() {
        let defaults = UserDefaults(suiteName: "rydu-flag-\(UUID().uuidString)")!
        XCTAssertTrue(OfflineUSFlag.defaultEnabled)
        XCTAssertTrue(OfflineUSFlag.isEnabled(defaults))
        defaults.set(false, forKey: OfflineUSFlag.defaultsKey)
        XCTAssertFalse(OfflineUSFlag.isEnabled(defaults))
    }

    func testOfflineNationalLookupUsesLegacyFirstUnionJustOutsideTheArkansasOutline() throws {
        struct NearbyStore: CurveStore {
            let candidates: [Curve]
            func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] {
                candidates
            }
        }
        var legacy = expectedCurve(expectedLines()[0])
        var offline = legacy
        legacy.id = "007-1-0"
        offline.id = "neighbor"
        let region = try XCTUnwrap(CoverageRegion.from(flatRings: [[-94, 34, -93, 34, -93, 35, -94, 35]]))
        var duplicate = offline
        duplicate.id = legacy.id
        duplicate.radiusFeet += 1
        let national = NearbyStore(candidates: [offline])
        let stores = OfflineNationalCurveStore(arkansas: NearbyStore(candidates: [legacy]), national: national, arkansasRegion: region)
        XCTAssertEqual(stores.curves(nearLatitude: 34.5, longitude: -93.5, radiusMeters: 700), [legacy])
        XCTAssertEqual(stores.curves(nearLatitude: 34.5, longitude: -92.999, radiusMeters: 700), [legacy, offline])
        XCTAssertEqual(stores.curves(nearLatitude: 34.5, longitude: -92, radiusMeters: 700), [offline])

        let overlap = OfflineNationalCurveStore(arkansas: NearbyStore(candidates: [legacy]),
                                              national: NearbyStore(candidates: [offline, duplicate]), arkansasRegion: region)
        XCTAssertEqual(overlap.curves(nearLatitude: 34.5, longitude: -92.999, radiusMeters: 700), [legacy, offline])

        let empty = OfflineNationalCurveStore(arkansas: NearbyStore(candidates: []), national: national, arkansasRegion: region)
        XCTAssertTrue(empty.curves(nearLatitude: 34.5, longitude: -93.5, radiusMeters: 700).isEmpty)
        XCTAssertEqual(empty.curves(nearLatitude: 34.5, longitude: -92.999, radiusMeters: 700), [offline])
    }

    func testNearLookupUsesBoundingBoxOrderRatherThanBlockOrder() throws {
        let reader = try store(RydUFixtures.miniExactRadius)
        let candidates = reader.curves(nearLatitude: 38.9, longitude: -77.04, radiusMeters: 200_000)
        XCTAssertGreaterThan(candidates.count, 1)
        for (a, b) in zip(candidates, candidates.dropFirst()) {
            let left = (a.minLatitude, a.maxLatitude, a.minLongitude, a.maxLongitude)
            let right = (b.minLatitude, b.maxLatitude, b.minLongitude, b.maxLongitude)
            if left == right {
                XCTAssertEqual(a.id.compare(b.id, options: [.numeric, .literal]), .orderedAscending)
            } else {
                XCTAssertTrue(left < right)
            }
        }
    }

    func testEveryCurveDecodesToItsExportLineExactly() throws {
        let reader = try store(RydUFixtures.mini)
        let lines = expectedLines()
        XCTAssertEqual(reader.curveCount, 40)
        XCTAssertEqual(lines.count, 40)
        for line in lines {
            let curve = try XCTUnwrap(reader.curve(id: line.id), line.id)
            let expected = expectedCurve(line)
            XCTAssertEqual(curve.coordinates.count, expected.coordinates.count, line.id)
            for (a, b) in zip(curve.coordinates, expected.coordinates) {
                XCTAssertEqual(a.latitude.bitPattern, b.latitude.bitPattern, line.id)
                XCTAssertEqual(a.longitude.bitPattern, b.longitude.bitPattern, line.id)
            }
            XCTAssertEqual(curve.county, expected.county)
            XCTAssertEqual(curve.roadName, expected.roadName)
            XCTAssertEqual(curve.surface, expected.surface)
            XCTAssertEqual(curve.radiusFeet, expected.radiusFeet)
            XCTAssertEqual(curve.deflectionDegrees, expected.deflectionDegrees)
            XCTAssertEqual(curve.minLatitude, expected.minLatitude)
            XCTAssertEqual(curve.maxLongitude, expected.maxLongitude)
            XCTAssertTrue(canWarn(on: curve))
            XCTAssertGreaterThanOrEqual(curve.radiusFeet, 50)
            let onLine = Geo.distanceToCurve(latitude: curve.latitude, longitude: curve.longitude, curve: curve)
            XCTAssertLessThan(onLine, 0.5, "the marker lies on the stored line: \(line.id)")
        }
        XCTAssertNil(reader.curve(id: "11001-18-99999999"))
        XCTAssertNil(reader.curve(id: "not an id"))
    }

    func testExactRadiusFileReturnsEveryRadiusBitForBit() throws {
        let reader = try store(RydUFixtures.miniExactRadius)
        let plain = try store(RydUFixtures.mini)
        for line in expectedLines() {
            let curve = try XCTUnwrap(reader.curve(id: line.id), line.id)
            XCTAssertEqual(curve.radiusFeet.bitPattern, line.exactRadius.bitPattern, line.id)
            let coded = try XCTUnwrap(plain.curve(id: line.id), line.id)
            XCTAssertEqual(curve.coordinates.count, coded.coordinates.count)
            XCTAssertEqual(curve.roadName, coded.roadName)
            XCTAssertEqual(curve.deflectionDegrees, coded.deflectionDegrees)
            XCTAssertLessThan(abs(curve.radiusFeet - coded.radiusFeet), 0.0100001)
        }
    }

    func testCurveByIDReturnsTheSameCurveBeforeAndAfterTheBlockWasSeen() throws {
        let reader = try store(RydUFixtures.mini)
        let lines = expectedLines()
        let cold = try lines.map { try XCTUnwrap(reader.curve(id: $0.id), $0.id) }
        let fresh = try store(RydUFixtures.mini)
        for line in lines {
            _ = fresh.curves(nearLatitude: Double(line.y[0]) / 1e5, longitude: Double(line.x[0]) / 1e5, radiusMeters: 400)
        }
        for (line, before) in zip(lines, cold) {
            let after = try XCTUnwrap(fresh.curve(id: line.id), line.id)
            XCTAssertEqual(after.id, before.id)
            XCTAssertEqual(after.radiusFeet, before.radiusFeet)
            XCTAssertEqual(after.coordinates.count, before.coordinates.count)
            XCTAssertEqual(after.roadName, before.roadName)
        }
        XCTAssertNil(fresh.curve(id: "11001-18-99999999"))
    }

    func testSpokenAdvisoriesFromTheStoredRadiusEqualThoseFromTheSourceRadius() throws {
        let reader = try store(RydUFixtures.mini)
        for line in expectedLines() {
            let curve = try XCTUnwrap(reader.curve(id: line.id))
            for tread in [TreadChoice.unsure, .low, .bars] {
                for surface in [RoadSurface.paved, .unpaved] {
                    XCTAssertEqual(
                        advisorySpeedMPH(screeningRange(radiusFeet: curve.radiusFeet, surface: surface, tread: tread)),
                        advisorySpeedMPH(screeningRange(radiusFeet: (line.radiusExact ?? Double(line.radiusCode) * 0.01), surface: surface, tread: tread))
                    )
                }
            }
            XCTAssertEqual(radiusBand(feet: curve.radiusFeet), radiusBand(feet: line.radiusExact ?? Double(line.radiusCode) * 0.01))
        }
    }

    func testViewportReturnsExactlyTheCurvesWhoseBoxMeetsIt() throws {
        let reader = try store(RydUFixtures.mini)
        let curves = expectedLines().map(expectedCurve)
        let box = (minLat: 38.80, maxLat: 39.00, minLon: -77.2, maxLon: -76.9)
        let found = reader.curves(minLatitude: box.minLat, maxLatitude: box.maxLat, minLongitude: box.minLon, maxLongitude: box.maxLon, limit: 1000, includeCoordinates: true)
        let expected = curves.filter {
            $0.minLatitude <= box.maxLat && $0.maxLatitude >= box.minLat && $0.minLongitude <= box.maxLon && $0.maxLongitude >= box.minLon
        }
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(Set(found.map(\.id)), Set(expected.map(\.id)))
        XCTAssertEqual(found.count, expected.count)
        XCTAssertEqual(found.map(\.id), found.sorted { ($0.minLatitude, $0.id) < ($1.minLatitude, $1.id) }.map(\.id))
        XCTAssertEqual(reader.curves(minLatitude: box.minLat, maxLatitude: box.maxLat, minLongitude: box.minLon, maxLongitude: box.maxLon, limit: 2, includeCoordinates: false).count, 2)
        XCTAssertTrue(reader.curves(minLatitude: 10, maxLatitude: 11, minLongitude: 10, maxLongitude: 11, limit: 10, includeCoordinates: true).isEmpty)
        XCTAssertEqual(reader.curves(minLatitude: 30, maxLatitude: 45, minLongitude: -80, maxLongitude: -70, limit: 1000, includeCoordinates: false).count, 40)
    }

    func testNearQueryEqualsABruteForceScanOfTheSourceLines() throws {
        let reader = try store(RydUFixtures.mini)
        let curves = expectedLines().map(expectedCurve)
        for probe in curves.prefix(25) {
            for radius in [60.0, 250.0, 550.0] {
                let lat = probe.coordinates[probe.coordinates.count / 2].latitude + 0.0006
                let lon = probe.coordinates[probe.coordinates.count / 2].longitude - 0.0004
                let found = reader.curves(nearLatitude: lat, longitude: lon, radiusMeters: radius)
                let expected = curves.filter { Geo.distanceToCurve(latitude: lat, longitude: lon, curve: $0) <= radius }
                XCTAssertEqual(Set(found.map(\.id)), Set(expected.map(\.id)), "\(probe.id) \(radius)")
            }
        }
        XCTAssertTrue(reader.curves(nearLatitude: .nan, longitude: 0, radiusMeters: 100).isEmpty)
        XCTAssertTrue(reader.curves(nearLatitude: 38.9, longitude: -77, radiusMeters: 0).isEmpty)
    }

    #if DEBUG
    /// The page index only skips pages no block could meet: every query must return exactly what checking every block does.
    /// Uses the Delaware fixture (many pages); with RYDAR_US_RYDU set, also the full national file.
    func testPageIndexReturnsExactlyWhatCheckingEveryBlockReturns() throws {
        var stores = [try store(RydUFixtures.delaware)]
        if let path = ProcessInfo.processInfo.environment["RYDAR_US_RYDU"] { stores.append(try RydUStore(fileURL: URL(fileURLWithPath: path))) }
        var state: UInt64 = 7
        func unit() -> Double { state = state &* 6364136223846793005 &+ 1442695040888963407; return Double(state >> 11) / Double(1 << 53) }
        for store in stores {
            let seeds = store.curves(minLatitude: 18, maxLatitude: 72, minLongitude: -180, maxLongitude: -64, limit: 4000, includeCoordinates: false)
            XCTAssertFalse(seeds.isEmpty)
            var checked = 0
            for (i, seed) in seeds.enumerated() where i % max(1, seeds.count / 400) == 0 {
                let half = [0.0, 0.0005, 0.01, 0.2][i % 4] + unit() * 0.001
                let boxes = [(seed.minLatitude, seed.maxLatitude, seed.minLongitude, seed.maxLongitude),   // exactly a curve's own box
                             (seed.latitude - half, seed.latitude + half, seed.longitude - half, seed.longitude + half)]
                for (a, b, c, d) in boxes {
                    let paged = store.curves(minLatitude: a, maxLatitude: b, minLongitude: c, maxLongitude: d, limit: 500, includeCoordinates: true)
                    let every = store.curvesCheckingEveryBlock(minLatitude: a, maxLatitude: b, minLongitude: c, maxLongitude: d, limit: 500, includeCoordinates: true)
                    XCTAssertEqual(paged, every, "box \(a) \(b) \(c) \(d)")
                    checked += 1
                }
            }
            for (a, b, c, d) in [(30.0, 31.0, -40.0, -39.0), (0.0, 0.0, 0.0, 0.0), (38.4, 39.9, -75.8, -75.0)] {
                XCTAssertEqual(store.curves(minLatitude: a, maxLatitude: b, minLongitude: c, maxLongitude: d, limit: 10_000, includeCoordinates: true),
                               store.curvesCheckingEveryBlock(minLatitude: a, maxLatitude: b, minLongitude: c, maxLongitude: d, limit: 10_000, includeCoordinates: true))
            }
            XCTAssertGreaterThan(checked, 20)
        }
    }

    #endif

    func testCountiesCoverageAndSearch() throws {
        let reader = try store(RydUFixtures.mini)
        let counties = reader.counties()
        XCTAssertEqual(counties.map(\.count).reduce(0, +), 40)
        XCTAssertEqual(Set(counties.map(\.name)), Set(expectedLines().map(\.county)))
        let region = try XCTUnwrap(reader.coverage())
        XCTAssertTrue(region.covers(latitude: 38.9, longitude: -77.03))
        XCTAssertFalse(region.covers(latitude: 35.47, longitude: -97.52))
        let named = try XCTUnwrap(expectedLines().first { !$0.name.isEmpty })
        let word = try XCTUnwrap(named.name.split(separator: " ").max { $0.count < $1.count }).lowercased()
        let hits = reader.searchRoads(word, limit: 50)
        XCTAssertFalse(hits.isEmpty)
        XCTAssertTrue(hits.allSatisfy { $0.roadName.lowercased().contains(word) })
        XCTAssertTrue(reader.searchRoads("zzzzqqqq", limit: 5).isEmpty)
        XCTAssertTrue(reader.searchRoads("a", limit: 5).isEmpty)
    }

    func testSearchTokenMatchesFoundationForSubstringsAndUnicode() {
        let words = ["", "aaab", "morrow", "southeast", "école", "cafe\u{301}", "straße", "東京", "a\0b"]
        for text in ["", "aab", "row", "south", "east", "southeast", "southeastern", "é", "e\u{301}", "ole", "東", "\0b"] {
            let token = RydUStore.SearchToken(text)
            for word in words {
                XCTAssertEqual(token.matches(word), word.contains(text), "\(text) in \(word)")
            }
        }
    }

    func testSearchKeepsFullPhraseAndLimitAfterMatchingWordRanks() throws {
        let reader = try store(RydUFixtures.mini)
        let hits = reader.searchRoads("  SYLVA%NIA ave_  ", limit: 10)
        XCTAssertEqual(Set(hits.map(\.id)), ["11001-18-1607", "11001-18-1717"])
        XCTAssertEqual(reader.searchRoads("sylvania ave", limit: 1), Array(hits.prefix(1)))
        XCTAssertTrue(reader.searchRoads("sylvania drive", limit: 10).isEmpty)
        XCTAssertTrue(reader.searchRoads("sylvania ave", limit: 0).isEmpty)
    }

    func testRejectsFilesThatAreNotRydUOrAreCut() throws {
        let good = RydUFixtures.mini
        XCTAssertThrowsError(try store(Data()))
        XCTAssertThrowsError(try store(Data(count: 300)))
        var wrongMagic = good
        wrongMagic[0] = 0x58
        XCTAssertThrowsError(try store(wrongMagic))
        var future = good
        future[4] = 2
        XCTAssertThrowsError(try store(future))
        XCTAssertThrowsError(try store(good.prefix(good.count / 2)))
        XCTAssertThrowsError(try store(Data("RYDC".utf8) + Data(count: 200)))
    }

    func testDelawareMeasurements() throws {
        let data = RydUFixtures.delaware
        let before = residentKilobytes()
        let openStart = Date()
        let reader = try store(data)
        let openMs = Date().timeIntervalSince(openStart) * 1000
        let afterOpen = residentKilobytes()
        XCTAssertEqual(reader.curveCount, 13_334)

        let box = reader.counties()
        XCTAssertFalse(box.isEmpty)
        let probes = reader.curves(minLatitude: 38.4, maxLatitude: 39.9, minLongitude: -76.0, maxLongitude: -75.0, limit: 400, includeCoordinates: false).map { ($0.latitude, $0.longitude) }
        XCTAssertGreaterThan(probes.count, 100)

        func timeQueries(_ points: [(Double, Double)]) -> [Double] {
            points.map { point in
                let start = Date()
                _ = reader.curves(nearLatitude: point.0, longitude: point.1, radiusMeters: 550)
                return Date().timeIntervalSince(start) * 1000
            }
        }
        func percentile(_ values: [Double], _ p: Double) -> Double {
            let sorted = values.sorted()
            return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p))]
        }
        let cold = timeQueries(probes)
        let warm = timeQueries(probes)
        let start = Date()
        let everything = reader.curves(minLatitude: 38.0, maxLatitude: 40.0, minLongitude: -76.0, maxLongitude: -75.0, limit: 100_000, includeCoordinates: true)
        let decodeAllMs = Date().timeIntervalSince(start) * 1000
        let afterQueries = residentKilobytes()
        XCTAssertEqual(everything.count, 13_334)
        XCTAssertTrue(everything.allSatisfy { canWarn(on: $0) })
        let byID = Date()
        for curve in everything.prefix(50) { XCTAssertNotNil(reader.curve(id: curve.id)) }
        let byIDMs = Date().timeIntervalSince(byID) * 1000 / 50

        print("RYDU-MEASURE file_bytes=\(data.count) curves=13334 bytes_per_curve=\(String(format: "%.2f", Double(data.count) / 13_334))")
        print("RYDU-MEASURE open_ms=\(String(format: "%.2f", openMs))")
        print("RYDU-MEASURE near550_cold_ms p50=\(String(format: "%.3f", percentile(cold, 0.5))) p95=\(String(format: "%.3f", percentile(cold, 0.95))) max=\(String(format: "%.3f", cold.max() ?? 0))")
        print("RYDU-MEASURE near550_warm_ms p50=\(String(format: "%.3f", percentile(warm, 0.5))) p95=\(String(format: "%.3f", percentile(warm, 0.95))) max=\(String(format: "%.3f", warm.max() ?? 0))")
        print("RYDU-MEASURE decode_all_13334_curves_ms=\(String(format: "%.1f", decodeAllMs)) curve_by_id_ms=\(String(format: "%.2f", byIDMs))")
        print("RYDU-MEASURE rss_kb before=\(before) after_open=\(afterOpen) after_queries=\(afterQueries)")
        XCTAssertLessThan(percentile(warm, 0.95), 50)
    }

    private func residentKilobytes() -> Int {
        #if canImport(Darwin)
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Int(info.resident_size / 1024) : 0
        #else
        guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return 0 }
        for line in status.split(separator: "\n") where line.hasPrefix("VmRSS:") {
            return Int(line.split(separator: " ").dropFirst().first ?? "0") ?? 0
        }
        return 0
        #endif
    }
}

extension RydUStoreTests {
    func testIsolatedSiblingPreservesConcurrentFixtureQueries() throws {
        for data in [RydUFixtures.mini, RydUFixtures.miniExactRadius] {
            let ui = try store(data), reference = try store(data), engine = ui.isolatedSibling()
            XCTAssertFalse(ui === engine)
            let road = reference.searchRoads("road", limit: 40)
            let all = reference.curves(minLatitude: -90, maxLatitude: 90, minLongitude: -180, maxLongitude: 180, limit: 40, includeCoordinates: true)
            XCTAssertEqual(all.count, 40)
            let first = try XCTUnwrap(all.first)
            let nearby = reference.curves(nearLatitude: first.latitude, longitude: first.longitude, radiusMeters: 250)
            let lock = NSLock()
            var failures = 0
            DispatchQueue.concurrentPerform(iterations: 64) { index in
                let matches: Bool
                if index % 2 == 0 {
                    ui.warmSearchIndex()
                    matches = ui.searchRoads("road", limit: 40) == road &&
                        ui.curve(id: first.id) == first
                } else {
                    matches = engine.curves(nearLatitude: first.latitude, longitude: first.longitude, radiusMeters: 250) == nearby &&
                        engine.curves(minLatitude: -90, maxLatitude: 90, minLongitude: -180, maxLongitude: 180, limit: 40, includeCoordinates: true) == all
                }
                if !matches { lock.lock(); failures += 1; lock.unlock() }
            }
            XCTAssertEqual(failures, 0)
        }
    }

    func testBundledFactoryCreatesIndependentNationalSibling() throws {
        let name = "rydar.optimized.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: OfflineUSFlag.defaultsKey)
        let first = try XCTUnwrap(BundledCurveStore.open(defaults: defaults, packs: nil) as? OfflineNationalCurveStore)
        let second = try XCTUnwrap(BundledCurveStore.open(defaults: defaults, packs: nil, sharingNationalIndexFrom: first) as? OfflineNationalCurveStore)
        let a = try XCTUnwrap(first.national as? RydUStore), b = try XCTUnwrap(second.national as? RydUStore)
        XCTAssertFalse(a === b)
        XCTAssertEqual(a.curveCount, b.curveCount)
        XCTAssertEqual(first.counties(), second.counties())
        for (lat, lon) in [(38.9,-77.04), (36.319,-94.23), (40.71,-74.0)] {
            XCTAssertEqual(first.curves(nearLatitude: lat, longitude: lon, radiusMeters: 450), second.curves(nearLatitude: lat, longitude: lon, radiusMeters: 450))
        }
    }
}
