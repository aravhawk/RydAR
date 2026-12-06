import Foundation

enum DriverMode: String {
    case adult
    case under18
    /// Chosen explicitly for one trip by someone who is not driving. No sound, no haptic, no camera, nothing
    /// logged or uploaded. Never stored as a preference and never the default.
    case passenger

    /// Trips saved before passenger mode was removed. The driver is chosen per trip and never stored.
    static func fromStored(_ raw: String) -> DriverMode? {
        if raw == "passenger" || raw == DriverMode.adult.rawValue { return .adult }
        if raw == DriverMode.under18.rawValue { return .under18 }
        return nil
    }
}

enum CameraLabel {
    case paved
    case unpaved
    case cantTell
}

enum SurfaceUI: Equatable {
    case unconfirmed
    case cameraLowered
    case conflictKeptUnpaved
    case confirmed
}

struct CameraEvidence {
    let label: CameraLabel
    let confidence: Double
    let age: TimeInterval
    let onMatchedRoadROI: Bool
    let persistent: Bool
}

func allowsInDriveSound(_ mode: DriverMode) -> Bool {
    switch mode {
    case .adult:
        return true
    case .under18:
        return true
    case .passenger:
        return false
    }
}

func fuseSurface(fileLabel: RoadSurface?, camera: CameraEvidence?, threshold: Double) -> (RoadSurface, SurfaceUI) {
    let base = fileLabel ?? .unpaved
    guard let camera,
          camera.age <= 1,
          camera.onMatchedRoadROI,
          camera.persistent,
          camera.confidence >= threshold
    else {
        return (base, .unconfirmed)
    }
    switch (base, camera.label) {
    case (.paved, .unpaved):
        return (.unpaved, .cameraLowered)
    case (.unpaved, .paved):
        return (.unpaved, .conflictKeptUnpaved)
    case (_, .cantTell):
        return (base, .unconfirmed)
    default:
        return (base, .confirmed)
    }
}
