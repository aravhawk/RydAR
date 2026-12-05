import Foundation

public enum CMAttitudeReferenceFrame: Int { case xArbitraryZVertical }

public struct CMAcceleration { public var x = 0.0, y = 0.0, z = 0.0 }

public class CMDeviceMotion { public var userAcceleration = CMAcceleration() }

public class CMMotionManager {
    public var deviceMotionUpdateInterval: TimeInterval = 0
    public var isDeviceMotionAvailable: Bool { false }
    public var isDeviceMotionActive: Bool { false }
    public init() {}
    public func startDeviceMotionUpdates(using frame: CMAttitudeReferenceFrame, to queue: OperationQueue,
                                         withHandler handler: @escaping (CMDeviceMotion?, Error?) -> Void) {}
    public func stopDeviceMotionUpdates() {}
}
