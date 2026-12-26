import XCTest
import Foundation
@testable import RydAR

/// Compares the compact road file with the shipping SQLite file on real Arkansas data, and checks
/// the reader's guard rails. The same file is compiled and run on Linux by tools/replay
/// (set RYDAR_CURVES_SQLITE and RYDAR_CURVES_RYDC there); under xcodebuild it reads the bundle.
final class CompactCurveStoreTests: XCTestCase {
    private func sqliteStore() throws -> SQLiteCurveStore {
        if let path = ProcessInfo.processInfo.environment["RYDAR_CURVES_SQLITE"] {
            return try SQLiteCurveStore(databaseURL: URL(fileURLWithPath: path))
        }
        return try SQLiteCurveStore.openBundled()
    }

    private func compactStore() throws -> CompactCurveStore {
        if let path = ProcessInfo.processInfo.environment["RYDAR_CURVES_RYDC"] {
            return try CompactCurveStore(fileURL: URL(fileURLWithPath: path))
        }
        return try CompactCurveStore.openBundled()
    }

    /// A few hundred real curves around Bentonville, in the SQLite file's own order.
    private func benchmarkCurves() throws -> [Curve] {
        let found = try sqliteStore().curves(
            minLatitude: 36.30, maxLatitude: 36.40, minLongitude: -94.25, maxLongitude: -94.10,
            limit: 300, includeCoordinates: true
        )
        let warnable = found.filter { canWarn(on: $0) }
        XCTAssertGreaterThan(warnable.count, 100)
        return warnable
    }

    private func distance(from vertex: MapPoint, to line: [MapPoint]) -> Double {
        let probe = Curve(
            id: "", county: "", roadName: "", surface: .paved, radiusFeet: 100, deflectionDegrees: 0,
            qualityFlags: "", roadClass: "", closedLoop: false,
            latitude: vertex.latitude, longitude: vertex.longitude,
            minLatitude: 0, maxLatitude: 0, minLongitude: 0, maxLongitude: 0, coordinates: line
        )
        return Geo.distanceToCurve(latitude: vertex.latitude, longitude: vertex.longitude, curve: probe)
    }

    func testFlagIsOffByDefaultSoShippingBehaviorIsUnchanged() {
        UserDefaults.standard.removeObject(forKey: CompactCurveStore.defaultsKey)
        XCTAssertFalse(CompactCurveStore.isEnabled)
    }

    func testOldWireCurveMatchesTheFixtureSentence() throws {
        let curve = try XCTUnwrap(compactStore().curve(id: "007-2-3"))
        XCTAssertEqual(curve.county, "Benton")
        XCTAssertEqual(curve.roadName, "N Old Wire Rd")
        XCTAssertEqual(curve.surface, .unpaved)
        let line = spokenCurveWarning(
            advisoryMPH: advisorySpeedMPH(screeningRange(radiusFeet: curve.radiusFeet, surface: curve.surface))
        )
        XCTAssertEqual(line, "Slow to 11 mph for the curve ahead.")
        XCTAssertTrue(canWarn(on: curve))
    }

    func testEveryCurveMatchesSQLiteFieldsAndSpokenAdvisories() throws {
        let compact = try compactStore()
        for original in try benchmarkCurves() {
            let rebuilt = try XCTUnwrap(compact.curve(id: original.id), original.id)
            XCTAssertEqual(rebuilt.county, original.county)
            XCTAssertEqual(rebuilt.roadName, original.roadName)
            XCTAssertEqual(rebuilt.surface, original.surface)
            XCTAssertEqual(rebuilt.radiusFeet, original.radiusFeet, accuracy: 0.0051)
            XCTAssertEqual(String(format: "%.0f", rebuilt.deflectionDegrees), String(format: "%.0f", original.deflectionDegrees))
            XCTAssertEqual(radiusText(feet: rebuilt.radiusFeet), radiusText(feet: original.radiusFeet))
            XCTAssertTrue(canWarn(on: rebuilt))
            for tread in [TreadChoice.unsure, .low, .bars] {
                for surface in [RoadSurface.paved, .unpaved] {
                    XCTAssertEqual(
                        advisorySpeedMPH(screeningRange(radiusFeet: rebuilt.radiusFeet, surface: surface, tread: tread)),
                        advisorySpeedMPH(screeningRange(radiusFeet: original.radiusFeet, surface: surface, tread: tread)),
                        original.id
                    )
                }
            }
            XCTAssertEqual(radiusBand(feet: rebuilt.radiusFeet), radiusBand(feet: original.radiusFeet))
        }
    }

    func testRebuiltLinesStayWithinTolerance() throws {
        let compact = try compactStore()
        var worst = 0.0
        for original in try benchmarkCurves() {
            let rebuilt = try XCTUnwrap(compact.curve(id: original.id))
            XCTAssertGreaterThanOrEqual(rebuilt.coordinates.count, 2)
            for vertex in original.coordinates {
                worst = max(worst, distance(from: vertex, to: rebuilt.coordinates))
            }
            for vertex in rebuilt.coordinates {
                worst = max(worst, distance(from: vertex, to: original.coordinates))
            }
        }
        XCTAssertLessThan(worst, 1.0)
    }

    func testNeighborhoodQueriesAgreeWithSQLite() throws {
        let sqlite = try sqliteStore()
        let compact = try compactStore()
        var differing = 0
        var total = 0
        for original in try benchmarkCurves().prefix(60) {
            let a = Set(sqlite.curves(nearLatitude: original.latitude, longitude: original.longitude, radiusMeters: 550)
                .filter { canWarn(on: $0) }.map(\.id))
            let b = Set(compact.curves(nearLatitude: original.latitude, longitude: original.longitude, radiusMeters: 550).map(\.id))
            XCTAssertGreaterThan(b.count, 0)
            differing += a.symmetricDifference(b).count
            total += a.count
        }
        // Lines are rebuilt to within 0.5 m, so a curve sitting 550 m from the query point can
        // fall on the other side of the circle. That is the only way the sets differ.
        XCTAssertLessThanOrEqual(Double(differing), 0.005 * Double(total))
    }

    func testViewportCountiesAndSearchAgreeWithSQLite() throws {
        let sqlite = try sqliteStore()
        let compact = try compactStore()
        let a = sqlite.counties()
        let b = compact.counties()
        XCTAssertEqual(a.map(\.name), b.map(\.name))
        // The pack leaves out curves canWarn rejects (private roads, ramps, odd designs), which the
        // SQL count still includes, so each county can only shrink, and only by a few percent.
        for (x, y) in zip(a, b) {
            XCTAssertLessThanOrEqual(y.count, x.count)
            XCTAssertGreaterThan(Double(y.count), 0.75 * Double(x.count), x.name)
        }
        for (x, y) in zip(a, b) {
            XCTAssertEqual(x.minLatitude, y.minLatitude, accuracy: 0.0005)
            XCTAssertEqual(x.maxLongitude, y.maxLongitude, accuracy: 0.0005)
        }
        let viewport = compact.curves(
            minLatitude: 36.30, maxLatitude: 36.32, minLongitude: -94.20, maxLongitude: -94.18,
            limit: 5_000, includeCoordinates: false
        )
        XCTAssertFalse(viewport.isEmpty)
        XCTAssertTrue(viewport.allSatisfy { $0.coordinates.isEmpty })
        let expected = Set(sqlite.curves(
            minLatitude: 36.30, maxLatitude: 36.32, minLongitude: -94.20, maxLongitude: -94.18,
            limit: 5_000, includeCoordinates: false
        ).filter { canWarn(on: $0) }.map(\.id))
        XCTAssertLessThanOrEqual(Set(viewport.map(\.id)).symmetricDifference(expected).count, max(2, expected.count / 50))
        let wire = compact.searchRoads("old wire", limit: 200)
        XCTAssertEqual(Set(wire.map(\.id)), Set(sqlite.searchRoads("old wire", limit: 200).map(\.id)))
        XCTAssertTrue(compact.searchRoads("x", limit: 5).isEmpty)
        XCTAssertNil(compact.curve(id: "not-an-id"))
        XCTAssertNil(compact.curve(id: "007-999999-999999"))
    }

    func testUnrepresentableTileBoundsReturnNoCurves() throws {
        let store = try compactStore()
        XCTAssertTrue(store.curves(nearLatitude: 36.3, longitude: -94.2, radiusMeters: .infinity).isEmpty)
        XCTAssertTrue(store.curves(
            minLatitude: 36.3, maxLatitude: 36.4, minLongitude: -94.2, maxLongitude: 1e300,
            limit: 8, includeCoordinates: false
        ).isEmpty)
    }

    func testViewportLimitIncludesCurvesReachingBackFromTheNextTileRow() throws {
        // This curve starts north of 35.62 but dips south of every match in the preceding row.
        let first = try compactStore().curves(
            minLatitude: 35.6194, maxLatitude: 35.69, minLongitude: -94.46, maxLongitude: -94.36,
            limit: 1, includeCoordinates: false
        )
        XCTAssertEqual(first.map(\.id), ["033-48230-63621"])
    }

    func testRejectsMissingAndDamagedFiles() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString).rydc")
        XCTAssertThrowsError(try CompactCurveStore(fileURL: missing))
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("junk-\(UUID().uuidString).rydc")
        defer { try? FileManager.default.removeItem(at: junk) }
        try Data(repeating: 0x41, count: 4_096).write(to: junk)
        XCTAssertThrowsError(try CompactCurveStore(fileURL: junk))
        var truncated = try Data(contentsOf: URL(fileURLWithPath: ProcessInfo.processInfo.environment["RYDAR_CURVES_RYDC"] ?? (CompactCurveStore.bundleURL()?.path ?? "")))
        truncated = truncated.prefix(truncated.count / 2)
        try truncated.write(to: junk)
        // A cut file either refuses to open or answers without trapping.
        if let store = try? CompactCurveStore(fileURL: junk) {
            _ = store.curves(nearLatitude: 36.3, longitude: -94.2, radiusMeters: 550)
            _ = store.curve(id: "007-2-3")
        }
    }

    func testNearbyLookupLatency() throws {
        let compact = try compactStore()
        let points = try benchmarkCurves().prefix(100)
        measure {
            for curve in points {
                _ = compact.curves(nearLatitude: curve.latitude, longitude: curve.longitude, radiusMeters: 550)
            }
        }
    }

    func testSQLiteNearbyLookupLatencyForComparison() throws {
        let sqlite = try sqliteStore()
        let points = try benchmarkCurves().prefix(100)
        measure {
            for curve in points {
                _ = sqlite.curves(nearLatitude: curve.latitude, longitude: curve.longitude, radiusMeters: 550)
            }
        }
    }
}
