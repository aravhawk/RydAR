import Foundation

public struct CLLocationCoordinate2D: Equatable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public class CLLocation {
    public let coordinate: CLLocationCoordinate2D
    public let horizontalAccuracy: Double
    public let speed: Double
    public let speedAccuracy: Double
    public let course: Double
    public let timestamp: Date

    public init(coordinate: CLLocationCoordinate2D, altitude: Double = 0, horizontalAccuracy: Double,
                verticalAccuracy: Double = 0, course: Double, speed: Double, timestamp: Date,
                speedAccuracy: Double = 0) {
        self.coordinate = coordinate
        self.horizontalAccuracy = horizontalAccuracy
        self.course = course
        self.speed = speed
        self.timestamp = timestamp
        self.speedAccuracy = speedAccuracy
    }

    public func distance(from other: CLLocation) -> Double {
        let lat1 = coordinate.latitude * .pi / 180
        let lat2 = other.coordinate.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (other.coordinate.longitude - coordinate.longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 6_371_000 * 2 * atan2(a.squareRoot(), (1 - a).squareRoot())
    }
}

public enum CLAuthorizationStatus: Int {
    case notDetermined, restricted, denied, authorizedAlways, authorizedWhenInUse
}

public enum CLAccuracyAuthorization: Int {
    case fullAccuracy, reducedAccuracy
}

public enum CLActivityType: Int {
    case other, automotiveNavigation
}

public let kCLLocationAccuracyBestForNavigation: Double = -2
public let kCLDistanceFilterNone: Double = -1

public protocol CLLocationManagerDelegate: AnyObject {}

public class CLLocationManager {
    public weak var delegate: CLLocationManagerDelegate?
    public var pausesLocationUpdatesAutomatically = true
    public var desiredAccuracy: Double = 0
    public var activityType: CLActivityType = .other
    public var distanceFilter: Double = 0
    public var allowsBackgroundLocationUpdates = false
    public var showsBackgroundLocationIndicator = false
    public var authorizationStatus: CLAuthorizationStatus = .authorizedWhenInUse
    public var accuracyAuthorization: CLAccuracyAuthorization = .fullAccuracy
    public init() {}
    public func requestWhenInUseAuthorization() {}
    public func requestTemporaryFullAccuracyAuthorization(withPurposeKey key: String) {}
    public func startUpdatingLocation() {}
    public func stopUpdatingLocation() {}
}
