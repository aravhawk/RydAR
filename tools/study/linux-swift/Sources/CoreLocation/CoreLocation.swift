import Foundation
public struct CLLocationCoordinate2D { public var latitude: Double; public var longitude: Double
  public init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude } }
public let kCLLocationAccuracyBestForNavigation = 0.0
public let kCLDistanceFilterNone = 0.0
public enum CLAuthorizationStatus { case notDetermined, restricted, denied, authorizedAlways, authorizedWhenInUse }
public enum CLAccuracyAuthorization { case fullAccuracy, reducedAccuracy }
public enum CLActivityType { case automotiveNavigation }
open class CLLocation {
  public let coordinate: CLLocationCoordinate2D; public let speed: Double; public let speedAccuracy: Double
  public let course: Double; public let horizontalAccuracy: Double; public let timestamp: Date
  public init(coordinate: CLLocationCoordinate2D, altitude: Double, horizontalAccuracy: Double, verticalAccuracy: Double, course: Double, speed: Double, timestamp: Date) {
    self.coordinate = coordinate; self.speed = speed; self.speedAccuracy = 0; self.course = course; self.horizontalAccuracy = horizontalAccuracy; self.timestamp = timestamp }
  public func distance(from: CLLocation) -> Double { 0 }
}
public protocol CLLocationManagerDelegate: AnyObject {
  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation])
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager)
}
public extension CLLocationManagerDelegate {
  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {}
}
open class CLLocationManager {
  public init() {}
  public weak var delegate: CLLocationManagerDelegate?
  public var pausesLocationUpdatesAutomatically = false
  public var desiredAccuracy = 0.0
  public var activityType: CLActivityType = .automotiveNavigation
  public var distanceFilter = 0.0
  public var allowsBackgroundLocationUpdates = false
  public var showsBackgroundLocationIndicator = false
  public var authorizationStatus: CLAuthorizationStatus = .authorizedWhenInUse
  public var accuracyAuthorization: CLAccuracyAuthorization = .fullAccuracy
  public func requestWhenInUseAuthorization() {}
  public func requestTemporaryFullAccuracyAuthorization(withPurposeKey: String) {}
  public func startUpdatingLocation() {}
  public func stopUpdatingLocation() {}
}
