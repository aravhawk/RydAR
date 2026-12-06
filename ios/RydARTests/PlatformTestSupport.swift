import Foundation
import XCTest
@testable import RydAR

/// Shared by the ws16 tests. This file and the pure-logic tests that use it also run on Linux in tools/replay.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum PlatformFixtures {
    static let baseLat = 36.0
    static let baseLon = -94.0

    static func date(hour: Int) -> Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 10
        parts.day = 24
        parts.hour = hour
        parts.minute = 0
        parts.second = 0
        return Calendar.current.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    static func curve(id: String, north: Double, length: Double = 40, radius: Double = 200) -> Curve {
        var points: [MapPoint] = []
        var cursor = north
        while cursor <= north + length + 0.01 {
            points.append(MapPoint(longitude: baseLon, latitude: baseLat + cursor / Geo.metersPerDegreeLatitude))
            cursor += 10
        }
        let latitudes = points.map(\.latitude)
        return Curve(
            id: id,
            county: "Benton",
            roadName: "Test Rd",
            surface: .paved,
            radiusFeet: radius,
            deflectionDegrees: 45,
            qualityFlags: "",
            roadClass: "County",
            roadDesign: "Single Carriageway",
            closedLoop: false,
            latitude: points[0].latitude,
            longitude: points[0].longitude,
            minLatitude: latitudes.min() ?? baseLat,
            maxLatitude: latitudes.max() ?? baseLat,
            minLongitude: baseLon,
            maxLongitude: baseLon,
            coordinates: points
        )
    }

    static func fix(north: Double = 0, speed: Double, at moment: Date) -> LocationFix {
        LocationFix(
            latitude: baseLat + north / Geo.metersPerDegreeLatitude,
            longitude: baseLon,
            speedMps: speed,
            speedAccuracyMps: 0.5,
            courseDegrees: 0,
            horizontalAccuracyMeters: 5,
            timestamp: moment
        )
    }

    /// What a parked phone reports: a precise position and no speed or course.
    static func parkedFix(north: Double = 0, at moment: Date) -> LocationFix {
        LocationFix(
            latitude: baseLat + north / Geo.metersPerDegreeLatitude,
            longitude: baseLon,
            speedMps: -1,
            speedAccuracyMps: -1,
            courseDegrees: -1,
            horizontalAccuracyMeters: 5,
            timestamp: moment
        )
    }
}

final class PlatformEmptyStore: CurveStore {
    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] { [] }
}

final class PlatformSpy: PromptPlaying {
    var spoken: [String] = []
    var taps = 0
    var holds = 0
    func speakWarning(_ line: String) throws { spoken.append(line) }
    func playCurveTap() { taps += 1 }
    func holdForTrip() { holds += 1 }
}

func makePlatformEngine() throws -> (engine: TripEngine, speech: PlatformSpy, log: PassLog) {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("platform-\(UUID().uuidString).sqlite")
    let log = try PassLog(databaseURL: url)
    let speech = PlatformSpy()
    let engine = TripEngine(store: PlatformEmptyStore(), passLog: log, speech: speech)
    engine.personalizationOverride = false
    return (engine, speech, log)
}
