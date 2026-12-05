import Foundation

/// Passenger view (gap F1).
///
/// A passenger is someone who is not driving and starts a trip to watch the road ahead.
/// The choice is made on the driver gate for one trip. Nothing remembers it: it is not an
/// AppStorage key, the gate never starts with it selected, and the next trip asks again.
/// Choosing Driver or Teen driver is unchanged and always the safe way to get warnings.
enum PassengerCopy {
    static let title = String(localized: "I'm a passenger")
    static let detail = String(localized: "Someone else is driving. No spoken warnings or vibration, nothing saved or shared. Shows the curve ahead.")
    static let eyebrow = String(localized: "Passenger view · no sound")
    static let gateSection = String(localized: "Not driving")
    static let startLabel = String(localized: "Start passenger view")
    static let driverStartLabel = String(localized: "Start this trip")
    static let warning = String(localized: "Choose Driver if you are driving. Passenger view never speaks or vibrates.")
}

/// What the driver gate allows. Kept apart from the view so tests can check it.
enum DriverGateRules {
    /// The gate opens with nothing chosen. Passenger is never the default and never remembered.
    static let defaultSelection: DriverMode? = nil

    static func canStart(_ selection: DriverMode?) -> Bool { selection != nil }

    static func startLabel(_ selection: DriverMode?) -> String {
        selection == .passenger ? PassengerCopy.startLabel : PassengerCopy.driverStartLabel
    }

    /// What a trip in this mode may do. Passenger: nothing that reaches the driver or leaves the phone.
    static func effects(of mode: DriverMode, uploadOptIn: Bool, cameraOn: Bool) -> (speaks: Bool, vibrates: Bool, camera: Bool, logs: Bool, uploads: Bool) {
        let gate = driveGate(mode: mode, speedMps: 0, dashEnabled: cameraOn, uploadOptIn: uploadOptIn)
        return (gate.allowsSound, gate.allowsSound, gate.allowsCamera, mode != .passenger, gate.allowsUpload)
    }
}
