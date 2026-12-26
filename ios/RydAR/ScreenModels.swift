import AVFoundation
import SwiftUI

struct DriveScreenSnapshot {
    var nextCurve: Curve?
    var distanceMeters: Double?
    var cameraEvidence: CameraEvidence?
    /// Supplied by the vision engine; the UI never chooses a classifier threshold.
    var cameraThreshold: Double = 1
    var cameraStatus = "Camera check is off"
    var gpsStatus = "Waiting for location"
    var measuredSpeedMPH: Double? = nil
    /// Street, place, or coordinate while the rider is stopped. Nil once the bike is moving.
    var placeTitle: String? = nil
    /// Town, street, or coordinate that is not already the headline.
    var placeDetail: String? = nil
    /// Rider coordinate for the small drive map. Nil until a fix arrives.
    var latitude: Double? = nil
    var longitude: Double? = nil
    /// Speed after the GPS uncertainty is removed. A prompt uses this, not the measured number.
    var promptSpeedMPH: Double? = nil
    var isPaused = false
    /// The range the trip engine used for this match. Preview and debrief keep their own copies.
    var screeningRange: ScreeningRange?
    /// Says whether this trip opened the camera.
    var tripTitle = "Camera off"
    /// Advisory sentence for this approach, including the mph to slow to.
    var advisoryNotice: String?
    /// Whether the engine is warning about the current curve or a grouped stretch.
    var advisoryWarning: Bool? = nil
    /// True while the phone camera is open and frames are being read. A paused trip is not live.
    var cameraRunning = false
    /// The last fix is past the Arkansas line, where there is no curve data.
    var outsideArkansas = false
    /// Whether warnings can run right now. A lost GPS signal or no road data pauses them.
    var warningAvailability: WarningAvailability = .waitingForLocation
    /// The notice the driver was last told, while it still applies.
    var noticeLine: String? = nil
}

struct TripCurvePass: Identifiable {
    var id: String
    var curve: Curve
    var effectiveMPH: Double
    /// Preserve the actual surface/range used on this pass, including camera lowering.
    var range: ScreeningRange
    var surfaceUsed: RoadSurface
    var brakingDistanceMeters: Double?
    var apparentTiltDegrees: Double?
    /// Direction and hour the anonymous upload contract accepts or rejects.
    var direction: String = ""
    var hourBucket: Int = 0
    /// The engine marked this bend's approach as spoken. Read by the Trip Recap only.
    var spoke: Bool = false
    var gapAboveLowEnd: Double { max(0, effectiveMPH - range.low) }
}

struct TimingContextSummary: Identifiable {
    var surface: RoadSurface
    var representativeRadiusFeet: Double
    var hour: Int
    var memory: ApproachMemory
    var id: String {
        approachContextKey(surface: surface, radiusFeet: representativeRadiusFeet, hour: hour)
    }
    var movesPromptEarlier: Bool {
        // Ask the shared policy rather than duplicate the posterior or minimum-pass rule.
        lookAheadMeters(speedMps: 10, memory: memory,
                        vision: VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false))
            > baseLookAheadMeters(speedMps: 10)
    }
    var message: String {
        if surface == .unpaved && radiusBand(feet: representativeRadiusFeet) == "under-150" {
            return String(localized: "You tend to brake late on tight gravel. Warnings will come earlier.")
        }
        return String(localized: "You tend to brake late here. Warnings will come earlier.")
    }

    /// What the Review screen actually prints. Radius band is not part of it,
    /// so two paved daytime bands would otherwise be two identical cards.
    var reviewAdviceID: String {
        reviewAdviceKey(message: message, surface: surface, night: isNightHour(hour))
    }
}

/// The one place the Review dedup key is built, so a card and the contexts it merges always agree.
func reviewAdviceKey(message: String, surface: RoadSurface, night: Bool) -> String {
    "\(message)|\(surface.rawValue)|\(night ? "night" : "day")"
}

/// One Review card. Contexts that would print the same sentence are combined.
struct EarlierPromptCard: Identifiable, Equatable {
    var message: String
    var surface: RoadSurface
    var night: Bool
    var curveCount: Int
    var id: String { reviewAdviceKey(message: message, surface: surface, night: night) }
    var caption: String {
        let base: String
        switch (surface, night) {
        case (.paved, false): base = String(localized: "Paved road, day")
        case (.paved, true): base = String(localized: "Paved road, night")
        case (.unpaved, false): base = String(localized: "Unpaved road, day")
        case (.unpaved, true): base = String(localized: "Unpaved road, night")
        }
        guard curveCount > 1 else { return base }
        return String(localized: "\(base) · \(curveCount) curves")
    }
}

struct TripScreenDebrief {
    var tripID = UUID().uuidString
    var passes: [TripCurvePass] = []
    var contexts: [TimingContextSummary] = []
    var overRangePasses: [TripCurvePass] {
        passes.filter { shouldSpeak(effectiveSpeed: $0.effectiveMPH, range: $0.range) }
            .sorted {
                if $0.gapAboveLowEnd == $1.gapAboveLowEnd { return $0.id < $1.id }
                return $0.gapAboveLowEnd > $1.gapAboveLowEnd
            }
    }
    var lateContexts: [TimingContextSummary] { contexts.filter(\.movesPromptEarlier) }

    /// Review advice, one card per distinct sentence. A paved day curve in a
    /// tight band and another in a wide band both say "Next prompt comes earlier."
    var earlierPromptCards: [EarlierPromptCard] {
        let late = lateContexts
        guard !late.isEmpty else { return [] }
        var groups: [String: [TimingContextSummary]] = [:]
        for context in late {
            groups[context.reviewAdviceID, default: []].append(context)
        }
        var curvesByContext: [String: Set<String>] = [:]
        for pass in passes {
            let passKey = approachContextKey(
                surface: pass.surfaceUsed,
                radiusFeet: pass.curve.radiusFeet,
                hour: pass.hourBucket
            )
            curvesByContext[passKey, default: []].insert(pass.curve.id)
        }
        return groups.keys.sorted().compactMap { key in
            guard let group = groups[key], let sample = group.first else { return nil }
            let curveIDs = group.reduce(into: Set<String>()) { $0.formUnion(curvesByContext[$1.id] ?? []) }
            return EarlierPromptCard(
                message: sample.message,
                surface: sample.surface,
                night: isNightHour(sample.hour),
                curveCount: max(group.count, curveIDs.count)
            )
        }
    }
}

/// UI boundary. The engine publishes snapshots and this trip's saved rows;
/// actions forward to it. No matching, location loop, recording, speech, or upload lives here.
/// `LiveTripSession` connects every action before the first screen appears.
@MainActor
final class TripScreenBridge: ObservableObject {
    @Published var drive = DriveScreenSnapshot() {
        didSet {
            // Recovery is haptic only, so it won't replace the loss banner. A newer curve cue must survive.
            if oldValue.warningAvailability == .gpsLost, drive.warningAvailability != .gpsLost,
               let alert, alert.line == DriveNotice.gpsLost.spokenLine {
                self.alert = nil
            }
        }
    }
    @Published var debrief = TripScreenDebrief()
    @Published var uploadConfigured = false
    @Published var timingNote = ""
    /// Shown on the drive screen when a spoken alert could not be heard. Cleared after a short time.
    @Published var alertBanner: String?
    /// Set when the phone is hot or in Low Power Mode and the camera check is paused.
    @Published var powerNotice: String?
    /// True once the trip has been parked for a long time, so the drive screen can ask whether to end it.
    @Published var askEndTrip = false
    /// The live camera for the drive screen thumbnail. Nil whenever the camera is not running.
    @Published var cameraPreview: AVCaptureSession?
    @Published private(set) var driverMode: DriverMode?
    /// The newest warning the banner shows. Cleared when the banner times out or a new trip starts.
    @Published var alert: WarningAlert?
    /// The Curve Brief waiting for the next trip. Nothing in the drive reads it.
    @Published var brief: CurveBrief? {
        didSet { if brief == nil { briefSourceRouteID = nil } }
    }
    // Local-only reference used to clear an armed brief when its saved GPX is deleted.
    var briefSourceRouteID: String?
    /// Set when a trip that started with a brief ends. The Trip Recap shows it before the Review.
    @Published var recap: TripRecap?

    init() {
        WarningAlertRelay.shared.handler = { [weak self] alert in
            MainActor.assumeIsolated { self?.alert = alert }
        }
    }

    var onStart: ((DriverMode, Bool) -> Void)?
    var onPause: ((Bool) -> Void)?
    var onFinish: (() -> Void)?
    var onUploadPreference: ((Bool) -> Void)?
    var onPrepareDeleteAllData: (() throws -> Void)?
    var onDeleteAllData: (() throws -> Void)?
    var onResetPersonalization: (() throws -> Void)?
    var isConnected: Bool { onStart != nil && onPause != nil && onFinish != nil }

    func start(mode: DriverMode, uploadOptIn: Bool) {
        driverMode = mode
        alert = nil
        WarningAlertRelay.shared.audioOnlyTrip = mode == .under18
        drive = DriveScreenSnapshot()
        debrief = TripScreenDebrief()
        alertBanner = nil
        askEndTrip = false
        onStart?(mode, uploadOptIn)
    }

    func setPaused(_ paused: Bool) {
        drive.isPaused = paused
        onPause?(paused)
    }

    func finish() { onFinish?() }

    /// Called once the trip has ended and its passes are read. The brief is used up by this trip.
    func completeRecap(cues: CueLog, passengerTrip: Bool) {
        guard let brief else {
            recap = nil
            return
        }
        let passes = debrief.passes.map {
            RecapPass(curveID: $0.curve.id, spoke: $0.spoke, effectiveMPH: $0.effectiveMPH, rangeLowMPH: $0.range.low)
        }
        recap = TripRecap.make(brief: brief, passes: passes, cues: cues, passengerTrip: passengerTrip)
        self.brief = nil
    }

    func resetPersonalization() throws {
        try onResetPersonalization?()
    }

    func deleteAllData() throws {
        if isConnected && onDeleteAllData == nil {
            throw ScreenDataError.deleteUnavailable
        }
        // Revoke sharing even when a later local delete fails or the reset is interrupted.
        try onPrepareDeleteAllData?()
        // Do not proceed with the remaining reset if saved-route deletion failed. If a later
        // operation fails, the successfully removed route and its in-memory plan stay removed.
        try RouteLibrary.shared.deleteAll()
        brief = nil
        recap = nil
        try onDeleteAllData?()
        drive = DriveScreenSnapshot()
        debrief = TripScreenDebrief()
        timingNote = ""
        driverMode = nil
    }
}

enum ScreenDataError: LocalizedError {
    case deleteUnavailable
    var errorDescription: String? { "The trip store has not connected its delete action yet. No data was deleted." }
}
