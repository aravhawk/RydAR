import CoreMotion
import Foundation
import SwiftUI

/// Mount check (gap F2).
///
/// CoreMotion's gravity vector is in the phone's own frame, one g in total: x to the right of the
/// screen, y up the screen, z out of the screen. Upright in portrait, gravity is (0, -1, 0). Flat on a
/// seat with the screen up it is (0, 0, -1). The back camera looks along -z, so a positive z means the
/// camera tilts up and a negative z means it tilts down.
///
/// Warnings use GPS and never depend on the mount. Only the camera surface check does, and only the
/// camera check is judged here.
struct GravityVector: Equatable {
    var x: Double
    var y: Double
    var z: Double

    var magnitude: Double { (x * x + y * y + z * z).squareRoot() }

    var usableMagnitude: Double? {
        let g = magnitude
        return g > 0.5 && g < 1.5 ? g : nil
    }
}

enum MountOrientation: Equatable {
    case portraitUpright
    case portraitUpsideDown
    case landscapeLeftEdgeDown
    case landscapeRightEdgeDown
    /// Upright but turned part way between portrait and landscape.
    case rotated
    /// Lying close to flat, screen up or down: on a seat, a console or a lap.
    case flat
    /// Standing but leaning too far, so the camera looks at the dash or the sky.
    case leaning
    /// No usable reading, for example during free fall.
    case unknown
}

enum MountVerdict: Equatable {
    /// Upright, portrait, camera facing the road.
    case ready
    /// Warnings work. The camera surface check will not read the road well from here.
    case warningsOnly
}

struct MountAssessment: Equatable {
    var orientation: MountOrientation
    /// Camera angle below the horizon in degrees. Negative means it points up. Nil when unknown.
    var cameraPitchDegrees: Double?
    var verdict: MountVerdict
    var headline: String
    var detail: String
    var cameraCheckReady: Bool { verdict == .ready }
}

enum MountCheck {
    /// More than this fraction of gravity along z means the phone lies flat.
    static let flatFraction = 0.85
    /// Camera pitch range that still sees the road: a little above the horizon to well down the dash.
    static let pitchRangeDegrees: ClosedRange<Double> = -10...25
    /// How far the phone may be turned away from portrait before it counts as rotated.
    static let rollToleranceDegrees = 20.0

    static func assess(_ gravity: GravityVector) -> MountAssessment {
        guard let g = gravity.usableMagnitude else {
            return make(.unknown, pitch: nil)
        }
        let nx = gravity.x / g, ny = gravity.y / g, nz = gravity.z / g
        if abs(nz) > flatFraction {
            return make(.flat, pitch: asinDegrees(-nz))
        }
        let pitch = asinDegrees(-nz)
        guard pitchRangeDegrees.contains(pitch) else {
            return make(.leaning, pitch: pitch)
        }
        let tolerance = tan(rollToleranceDegrees * .pi / 180)
        if abs(nx) <= abs(ny) * tolerance {
            return make(ny < 0 ? .portraitUpright : .portraitUpsideDown, pitch: pitch)
        }
        if abs(ny) <= abs(nx) * tolerance {
            return make(nx > 0 ? .landscapeRightEdgeDown : .landscapeLeftEdgeDown, pitch: pitch)
        }
        return make(.rotated, pitch: pitch)
    }

    private static func asinDegrees(_ value: Double) -> Double {
        asin(max(-1, min(1, value))) * 180 / .pi
    }

    private static func make(_ orientation: MountOrientation, pitch: Double?) -> MountAssessment {
        switch orientation {
        case .portraitUpright:
            return MountAssessment(
                orientation: orientation, cameraPitchDegrees: pitch, verdict: .ready,
                headline: String(localized: "Mount looks good"),
                detail: String(localized: "Upright in portrait with the camera facing the road. The camera check can read the surface from here.")
            )
        case .portraitUpsideDown:
            return MountAssessment(
                orientation: orientation, cameraPitchDegrees: pitch, verdict: .warningsOnly,
                headline: String(localized: "Phone is upside down"),
                detail: String(localized: "Turn it right side up, with the top of the screen up. The camera check reads the road wrongly upside down.")
            )
        case .landscapeLeftEdgeDown, .landscapeRightEdgeDown:
            return MountAssessment(
                orientation: orientation, cameraPitchDegrees: pitch, verdict: .warningsOnly,
                headline: String(localized: "Phone is sideways"),
                detail: String(localized: "RydAR runs in portrait. In landscape, curve warnings still work, but the camera check looks at the wrong part of the picture. Turn the camera check off or mount the phone in portrait.")
            )
        case .rotated:
            return MountAssessment(
                orientation: orientation, cameraPitchDegrees: pitch, verdict: .warningsOnly,
                headline: String(localized: "Phone is tilted to one side"),
                detail: String(localized: "Straighten it so the screen is level left to right. A slanted picture makes the camera check read the wrong strip of road.")
            )
        case .flat:
            return MountAssessment(
                orientation: orientation, cameraPitchDegrees: pitch, verdict: .warningsOnly,
                headline: String(localized: "Phone is lying flat"),
                detail: String(localized: "On a seat or in a lap the camera sees the floor or the roof. Curve warnings still work. For the camera check, put the phone upright in a mount with the camera facing the road.")
            )
        case .leaning:
            let up = (pitch ?? 0) < pitchRangeDegrees.lowerBound
            return MountAssessment(
                orientation: orientation, cameraPitchDegrees: pitch, verdict: .warningsOnly,
                headline: up ? String(localized: "Camera points too high") : String(localized: "Camera points too low"),
                detail: up
                    ? String(localized: "Tilt the top of the phone toward the road until the camera sees the pavement, not the sky.")
                    : String(localized: "Raise the phone so the camera sees the road ahead, not the dashboard. Keep it within about 25 degrees of upright.")
            )
        case .unknown:
            return MountAssessment(
                orientation: orientation, cameraPitchDegrees: nil, verdict: .warningsOnly,
                headline: String(localized: "Checking the mount"),
                detail: String(localized: "Hold the phone steady for a moment.")
            )
        }
    }
}

/// Low-pass filter so a bump on the road does not flip the verdict.
struct GravitySmoother {
    var alpha = 0.2
    private var value: GravityVector?

    mutating func add(_ sample: GravityVector) -> GravityVector {
        guard sample.usableMagnitude != nil else {
            value = nil
            return sample
        }
        guard let current = value else {
            value = sample
            return sample
        }
        let next = GravityVector(
            x: current.x + alpha * (sample.x - current.x),
            y: current.y + alpha * (sample.y - current.y),
            z: current.z + alpha * (sample.z - current.z)
        )
        value = next
        return next
    }
}

/// Reads gravity at 10 Hz while the guide is on screen. Nothing is stored or sent.
@MainActor
final class MountSensor: ObservableObject {
    @Published private(set) var assessment = MountCheck.assess(GravityVector(x: 0, y: 0, z: 0))
    @Published private(set) var sensorAvailable = true
    private let manager = CMMotionManager()
    private var smoother = GravitySmoother()

    func start() {
        guard manager.isDeviceMotionAvailable else {
            sensorAvailable = false
            return
        }
        smoother = GravitySmoother()
        manager.deviceMotionUpdateInterval = 0.1
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let gravity = motion?.gravity else { return }
            let smoothed = self.smoother.add(GravityVector(x: gravity.x, y: gravity.y, z: gravity.z))
            self.assessment = MountCheck.assess(smoothed)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }
}

struct MountGuideScreen: View {
    @StateObject private var sensor = MountSensor()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                RydarCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            sensor.assessment.headline,
                            systemImage: sensor.assessment.cameraCheckReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(sensor.assessment.cameraCheckReady ? RydarTheme.accent : RydarTheme.warningText)
                        .accessibilityIdentifier("mountHeadline")
                        Text(sensor.sensorAvailable ? sensor.assessment.detail : String(localized: "This iPhone has no motion sensor, so the mount cannot be checked."))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("mountDetail")
                    }
                    .accessibilityElement(children: .combine)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("A good mount")
                        .font(.headline)
                    Text("1. Put the phone in a mount on the dash or windshield, upright in portrait.")
                    Text("2. Point the back camera at the road ahead, not the hood or the sky.")
                    Text("3. Keep the screen level left to right. Check again here before you drive.")
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                Text("Curve warnings use GPS and work in any position. Only the camera surface check needs an upright, forward-facing mount. If you cannot mount the phone that way, turn the camera check off in Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("mountCameraWarning")
            }
            .padding(20)
        }
        .navigationTitle("Check the mount")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { sensor.start() }
        .onDisappear { sensor.stop() }
    }
}
