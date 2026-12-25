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
    private let ringBounds: [RingBounds]
    private let minLatitude: Double
    private let maxLatitude: Double
    private let minLongitude: Double
    private let maxLongitude: Double

    init(rings: [[MapPoint]]) {
        self.rings = rings.filter { $0.count >= 3 }
        ringBounds = self.rings.map(RingBounds.init)
        minLatitude = ringBounds.map(\.minLatitude).min() ?? 0
        maxLatitude = ringBounds.map(\.maxLatitude).max() ?? 0
        minLongitude = ringBounds.map(\.minLongitude).min() ?? 0
        maxLongitude = ringBounds.map(\.maxLongitude).max() ?? 0
    }

    private struct RingBounds {
        var minLatitude: Double
        var maxLatitude: Double
        var minLongitude: Double
        var maxLongitude: Double

        init(_ ring: [MapPoint]) {
            minLatitude = ring[0].latitude
            maxLatitude = minLatitude
            minLongitude = ring[0].longitude
            maxLongitude = minLongitude
            for point in ring.dropFirst() {
                minLatitude = min(minLatitude, point.latitude)
                maxLatitude = max(maxLatitude, point.latitude)
                minLongitude = min(minLongitude, point.longitude)
                maxLongitude = max(maxLongitude, point.longitude)
            }
        }

        func contains(latitude: Double, longitude: Double) -> Bool {
            latitude >= minLatitude && latitude <= maxLatitude && longitude >= minLongitude && longitude <= maxLongitude
        }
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
        let scale = Geo.metersPerDegreeLongitude(latitude)
        let padLongitude = marginMeters / max(1, scale)
        guard latitude >= minLatitude - padLatitude, latitude <= maxLatitude + padLatitude,
              longitude >= minLongitude - padLongitude, longitude <= maxLongitude + padLongitude else {
            return false
        }
        for (ring, bounds) in zip(rings, ringBounds) where bounds.contains(latitude: latitude, longitude: longitude) {
            if Self.ring(ring, contains: latitude, longitude) { return true }
        }
        guard marginMeters > 0 else { return false }
        // Only rings that intersect the margin box can have an edge in reach.
        for (ring, bounds) in zip(rings, ringBounds) {
            guard latitude >= bounds.minLatitude - padLatitude,
                  latitude <= bounds.maxLatitude + padLatitude else { continue }
            // Near a pole the clamped longitude padding can be smaller than the projected margin.
            if scale >= 1 {
                guard longitude >= bounds.minLongitude - padLongitude,
                      longitude <= bounds.maxLongitude + padLongitude else { continue }
            }
            if Self.hasEdge(in: ring, within: marginMeters, latitude: latitude, longitude: longitude, scale: scale) { return true }
        }
        return false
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

    private static func hasEdge(
        in ring: [MapPoint], within margin: Double, latitude: Double, longitude: Double, scale: Double
    ) -> Bool {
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
            if hypot(ax + t * dx, ay + t * dy) <= margin { return true }
            previous = point
        }
        return false
    }
}
