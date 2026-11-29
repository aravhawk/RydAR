import AVFoundation
import ImageIO
import UIKit

/// Which way the phone is held, so the road crop is cut from the right part of a camera frame.
/// Frames arrive in the sensor's own landscape orientation.
enum DashOrientation {
    /// What Core Image needs so the road under the car is at the bottom of the frame.
    /// Face up, face down, and unknown keep the last known pose.
    static func imageOrientation(for device: UIDeviceOrientation) -> CGImagePropertyOrientation? {
        switch device {
        case .portrait: return .right
        case .portraitUpsideDown: return .left
        case .landscapeLeft: return .up
        case .landscapeRight: return .down
        default: return nil
        }
    }
}

/// Follows device orientation for the length of a camera run. The pose is read on the capture queue.
final class DashOrientationTracker {
    static let shared = DashOrientationTracker()

    private let lock = NSLock()
    private var current: CGImagePropertyOrientation = .right
    private var observer: NSObjectProtocol?

    var orientation: CGImagePropertyOrientation {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func begin() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.begin() }
            return
        }
        guard observer == nil else { return }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        update(UIDevice.current.orientation)
        observer = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.update(UIDevice.current.orientation)
        }
    }

    func end() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.end() }
            return
        }
        guard let observer else { return }
        NotificationCenter.default.removeObserver(observer)
        self.observer = nil
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
    }

    private func update(_ device: UIDeviceOrientation) {
        guard let next = DashOrientation.imageOrientation(for: device) else { return }
        lock.lock()
        current = next
        lock.unlock()
    }
}
