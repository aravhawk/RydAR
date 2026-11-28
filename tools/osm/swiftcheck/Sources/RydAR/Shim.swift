import Foundation

// Stand-ins for two app types the coverage code uses (Curve.swift, TripEngine.swift).
struct MapPoint: Equatable {
    var longitude: Double
    var latitude: Double
}

enum Geo {
    static let metersPerDegreeLatitude = 111_320.0

    static func metersPerDegreeLongitude(_ latitude: Double) -> Double {
        metersPerDegreeLatitude * cos(latitude * .pi / 180)
    }
}
