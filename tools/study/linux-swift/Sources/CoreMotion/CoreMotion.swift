import Foundation
public struct CMAcceleration { public var x = 0.0, y = 0.0, z = 0.0 }
public struct CMDeviceMotion { public var userAcceleration = CMAcceleration() }
public enum CMAttitudeReferenceFrame { case xArbitraryZVertical }
open class CMMotionManager {
  public init() {}
  public var deviceMotionUpdateInterval = 0.0
  public var isDeviceMotionAvailable: Bool { false }
  public var isDeviceMotionActive: Bool { false }
  public func startDeviceMotionUpdates(using: CMAttitudeReferenceFrame, to: OperationQueue, withHandler: @escaping (CMDeviceMotion?, Error?) -> Void) {}
  public func stopDeviceMotionUpdates() {}
}
