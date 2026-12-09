import Foundation

struct MapPoint: Equatable {
    var longitude: Double
    var latitude: Double
}

struct Curve: Identifiable, Equatable {
    var id: String
    var county: String
    var roadName: String
    var surface: RoadSurface
    var radiusFeet: Double
    var deflectionDegrees: Double
    var qualityFlags: String
    var roadClass: String
    /// `rd_design` from the curve file. Empty when a caller does not know it.
    var roadDesign: String = ""
    var closedLoop: Bool
    var latitude: Double
    var longitude: Double
    var minLatitude: Double
    var maxLatitude: Double
    var minLongitude: Double
    var maxLongitude: Double
    var coordinates: [MapPoint]
}

struct CurveCounty: Equatable, Identifiable {
    var name: String
    var minLatitude: Double
    var maxLatitude: Double
    var minLongitude: Double
    var maxLongitude: Double
    var count: Int
    /// The state, when the store can tell. Counties of different states can share a name.
    var state: String? = nil
    var id: String { state.map { "\($0)/\(name)" } ?? name }
    var label: String { state.map { "\(name), \($0)" } ?? name }
}

protocol CurveStore {
    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve]
    func curves(minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double, limit: Int, includeCoordinates: Bool) -> [Curve]
    func counties() -> [CurveCounty]
    func searchRoads(_ query: String, limit: Int) -> [Curve]
    func curve(id: String) -> Curve?
    func warmSearchIndex()
}

extension CurveStore {
    func warmSearchIndex() {}
    func curves(minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double, limit: Int, includeCoordinates: Bool) -> [Curve] { [] }
    func counties() -> [CurveCounty] { [] }
    func searchRoads(_ query: String, limit: Int) -> [Curve] { [] }
    func curve(id: String) -> Curve? { nil }

    /// Surface filtering stays here so a name query does not fill its limit with the hidden surface.
    func searchRoads(_ query: String, limit: Int, includePaved: Bool, includeUnpaved: Bool) -> [Curve] {
        guard limit > 0, includePaved || includeUnpaved else { return [] }
        let fetchLimit = min(max(limit * (includePaved && includeUnpaved ? 4 : 20), limit), 200)
        return Array(searchRoads(query, limit: fetchLimit).filter { curve in
            guard canWarn(on: curve) else { return false }
            return curve.surface == .paved ? includePaved : includeUnpaved
        }.prefix(limit))
    }
}
