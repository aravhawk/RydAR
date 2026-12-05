import Foundation

/// Sunrise and sunset for a place, worked out on the phone from the date, latitude, and longitude.
/// It uses the same solar position as `isDarkNow` and needs no network and no permission.
struct SunTimes: Equatable {
    var sunrise: Date?
    var sunset: Date?
    /// True when the sun stays up or stays down all day, as near the poles.
    var polar: Bool
}

/// The sunrise and sunset around the solar noon nearest `date`. The horizon is -0.833 degrees,
/// the same line the app already uses to call a trip dark.
func sunTimes(near date: Date, latitude: Double, longitude: Double) -> SunTimes {
    guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else {
        return SunTimes(sunrise: nil, sunset: nil, polar: false)
    }
    let offset = longitude / 15 * 3600
    let day = ((date.timeIntervalSince1970 + offset) / 86400).rounded(.down)
    let noon = Date(timeIntervalSince1970: day * 86400 - offset + 43200)
    let horizon = PersonalizationPolicy.darkSunElevationDegrees
    func elevation(_ time: Date) -> Double {
        solarElevationDegrees(date: time, latitude: latitude, longitude: longitude) - horizon
    }
    func crossing(from start: Date, to end: Date) -> Date? {
        var low = start
        var high = end
        let lowSign = elevation(low) >= 0
        guard lowSign != (elevation(high) >= 0) else { return nil }
        for _ in 0..<40 {
            let middle = Date(timeIntervalSince1970: (low.timeIntervalSince1970 + high.timeIntervalSince1970) / 2)
            if (elevation(middle) >= 0) == lowSign { low = middle } else { high = middle }
        }
        return high
    }
    func scan(from start: Date, step: TimeInterval, count: Int) -> Date? {
        var previous = start
        for index in 1...count {
            let next = start.addingTimeInterval(step * Double(index))
            if let found = crossing(from: previous, to: next) { return found }
            previous = next
        }
        return nil
    }
    let rise = scan(from: noon.addingTimeInterval(-12 * 3600), step: 600, count: 72)
    let set = scan(from: noon, step: 600, count: 72)
    return SunTimes(sunrise: rise, sunset: set, polar: rise == nil && set == nil)
}
