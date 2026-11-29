import Foundation

/// A set of closed outlines (one ring per county, or one per state piece) that a phone can test a
/// position against. Checked on the phone. No location leaves the device for this.
///
/// The outlines are simplified to about 100 m, so the edges carry a margin: a trip may start
/// within `startMarginMeters` of the line, and the drive screen only says it is outside coverage
/// once the car is `outsideMarginMeters` past it.
struct CoverageRegion {
    static let startMarginMeters = 2_000.0
    static let outsideMarginMeters = 1_000.0

    /// One closed ring per piece, as (longitude, latitude) points.
    let rings: [[MapPoint]]
    private let minLatitude: Double
    private let maxLatitude: Double
    private let minLongitude: Double
    private let maxLongitude: Double

    init(rings: [[MapPoint]]) {
        self.rings = rings.filter { $0.count >= 3 }
        let points = self.rings.flatMap { $0 }
        minLatitude = points.map(\.latitude).min() ?? 0
        maxLatitude = points.map(\.latitude).max() ?? 0
        minLongitude = points.map(\.longitude).min() ?? 0
        maxLongitude = points.map(\.longitude).max() ?? 0
    }

    /// Reads `{"rings": [[lon, lat, lon, lat, ...], ...]}`. Nil when no ring survives.
    static func decode(_ data: Data) -> CoverageRegion? {
        struct File: Decodable { var rings: [[Double]] }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return from(flatRings: file.rings)
    }

    /// Flat `[lon, lat, lon, lat, ...]` rings, the shape of the bundled county file and of a pack's outline.
    static func from(flatRings: [[Double]]) -> CoverageRegion? {
        let rings = flatRings.map { flat in
            stride(from: 0, to: flat.count - 1, by: 2).map {
                MapPoint(longitude: flat[$0], latitude: flat[$0 + 1])
            }
        }
        let region = CoverageRegion(rings: rings)
        return region.rings.isEmpty ? nil : region
    }

    /// Both regions' rings in one region. A point is covered when either covers it.
    func merged(with other: CoverageRegion) -> CoverageRegion {
        CoverageRegion(rings: rings + other.rings)
    }

    /// Inside a ring, or within `marginMeters` of one.
    func covers(latitude: Double, longitude: Double, marginMeters: Double = 0) -> Bool {
        guard latitude.isFinite, longitude.isFinite else { return false }
        let padLatitude = marginMeters / Geo.metersPerDegreeLatitude
        let padLongitude = marginMeters / max(1, Geo.metersPerDegreeLongitude(latitude))
        guard latitude >= minLatitude - padLatitude, latitude <= maxLatitude + padLatitude,
              longitude >= minLongitude - padLongitude, longitude <= maxLongitude + padLongitude else {
            return false
        }
        if rings.contains(where: { Self.ring($0, contains: latitude, longitude) }) { return true }
        guard marginMeters > 0 else { return false }
        return nearestEdgeMeters(latitude: latitude, longitude: longitude) <= marginMeters
    }

    /// Even-odd ray cast. Points exactly on a shared line count for one side or the other.
    private static func ring(_ ring: [MapPoint], contains latitude: Double, _ longitude: Double) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let a = ring[i]
            let b = ring[j]
            if (a.latitude > latitude) != (b.latitude > latitude) {
                let crossing = (b.longitude - a.longitude) * (latitude - a.latitude)
                    / (b.latitude - a.latitude) + a.longitude
                if longitude < crossing { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    private func nearestEdgeMeters(latitude: Double, longitude: Double) -> Double {
        let scale = Geo.metersPerDegreeLongitude(latitude)
        var best = Double.greatestFiniteMagnitude
        for ring in rings {
            var previous = ring[ring.count - 1]
            for point in ring {
                let ax = (previous.longitude - longitude) * scale
                let ay = (previous.latitude - latitude) * Geo.metersPerDegreeLatitude
                let bx = (point.longitude - longitude) * scale
                let by = (point.latitude - latitude) * Geo.metersPerDegreeLatitude
                let dx = bx - ax
                let dy = by - ay
                let length = dx * dx + dy * dy
                let t = length > 0 ? min(1, max(0, -(ax * dx + ay * dy) / length)) : 0
                best = min(best, hypot(ax + t * dx, ay + t * dy))
                previous = point
            }
        }
        return best
    }
}
