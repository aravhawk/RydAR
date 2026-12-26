import Foundation

/// Something the driver is told when the engine can no longer, or can again, give curve warnings.
enum DriveNotice: Equatable {
    case gpsLost
    case gpsRestored
    case leftCoverage
    case enteredCoverage

    /// Spoken with the two warning taps. A restored GPS is haptic and on screen only, so a driver
    /// who just got protection back is not talked at.
    var spokenLine: String? {
        switch self {
        case .gpsLost: return localizedText("GPS signal lost. Curve warnings are paused.")
        case .gpsRestored: return nil
        case .leftCoverage: return localizedText("Leaving road data coverage. Curve warnings are paused.")
        case .enteredCoverage: return localizedText("Road data is available again. Curve warnings are on.")
        }
    }

    var screenLine: String {
        switch self {
        case .gpsLost: return "GPS signal lost. Curve warnings paused."
        case .gpsRestored: return "GPS restored. Curve warnings are on."
        case .leftCoverage: return "Outside road data coverage. Curve warnings paused."
        case .enteredCoverage: return "Road data available. Curve warnings are on."
        }
    }
}

/// What is true about warnings right now, for the drive screen. A teen trip has no map, so this is
/// the whole story it shows.
enum WarningAvailability: Equatable {
    case waitingForLocation
    case initialFixUnavailable
    case on
    case gpsLost
    case outsideCoverage
}

/// Decides when to tell the driver the signal or the road data went away or came back.
/// It is pure: callers feed it fixes and the clock, and it returns the notices to deliver.
/// It never touches a warning. It only adds a notice, once per outage, after a debounce.
struct DriveNoticeMachine {
    /// Without a good fix for this long, the driver is told.
    static let lostAfterSeconds: TimeInterval = 6
    /// A restored signal must hold this long before the driver is told it is back.
    static let restoredAfterSeconds: TimeInterval = 3
    /// A coverage change must hold this long before the driver is told.
    static let coverageConfirmSeconds: TimeInterval = 6
    /// Good fixes further apart than this do not count as one steady signal.
    static let goodFixGapSeconds: TimeInterval = 2.5
    /// The "restored" line stays on screen this long.
    static let restoredShownSeconds: TimeInterval = 8

    private var startedAt: Date?
    private var permissionAvailable = true
    private var initialFixTimedOut = false
    private var hadUsableFix = false
    private var lastGoodAt: Date?
    private var lostAnnounced = false
    private var goodSince: Date?
    private var insideCoverage = true
    private var coverageFlipSince: Date?
    private var restoredAt: Date?

    mutating func reset(at moment: Date? = nil, permissionAvailable: Bool = true) {
        self = DriveNoticeMachine()
        self.startedAt = moment
        self.permissionAvailable = permissionAvailable
    }

    /// Permission changes always require a new usable fix. Neither denial nor
    /// the first-fix timeout is a recovery/loss event for an already usable trip.
    mutating func setLocationPermission(available: Bool, at moment: Date) {
        guard available != permissionAvailable else { return }
        reset(at: moment, permissionAvailable: available)
    }

    /// One position report. A good fix is one the engine can match on, or a parked phone.
    mutating func noteFix(good: Bool, usable: Bool? = nil, at moment: Date) -> [DriveNotice] {
        guard permissionAvailable else { return [] }
        if startedAt == nil { startedAt = moment }
        guard good else {
            goodSince = nil
            return evaluateSilence(at: moment)
        }
        let continuous = lastGoodAt.map { moment.timeIntervalSince($0) <= Self.goodFixGapSeconds } ?? false
        hadUsableFix = hadUsableFix || (usable ?? good)
        initialFixTimedOut = false
        lastGoodAt = moment
        guard lostAnnounced else { return [] }
        let since = continuous ? (goodSince ?? moment) : moment
        goodSince = since
        guard moment.timeIntervalSince(since) >= Self.restoredAfterSeconds else { return [] }
        lostAnnounced = false
        goodSince = nil
        restoredAt = moment
        return [.gpsRestored]
    }

    /// A clock tick with no new fix. Silence counts as a lost signal.
    mutating func tick(at moment: Date) -> [DriveNotice] {
        guard permissionAvailable else { return [] }
        if startedAt == nil { startedAt = moment }
        return evaluateSilence(at: moment)
    }

    /// Whether the last good position is inside road data coverage. Nil means unknown, which
    /// changes nothing.
    mutating func noteCoverage(inside: Bool?, at moment: Date) -> [DriveNotice] {
        guard permissionAvailable, !lostAnnounced, let inside else { return [] }
        guard inside != insideCoverage else {
            coverageFlipSince = nil
            return []
        }
        let since = coverageFlipSince ?? moment
        coverageFlipSince = since
        guard moment.timeIntervalSince(since) >= Self.coverageConfirmSeconds else { return [] }
        insideCoverage = inside
        coverageFlipSince = nil
        return [inside ? .enteredCoverage : .leftCoverage]
    }

    func availability() -> WarningAvailability {
        guard permissionAvailable else { return .waitingForLocation }
        if lostAnnounced { return .gpsLost }
        if initialFixTimedOut { return .initialFixUnavailable }
        guard hadUsableFix else { return .waitingForLocation }
        return insideCoverage ? .on : .outsideCoverage
    }

    /// The line the screen shows, or nil when nothing needs saying.
    func screenLine(at moment: Date) -> String? {
        switch availability() {
        case .waitingForLocation: return nil
        case .initialFixUnavailable: return "No GPS signal. Warnings paused."
        case .gpsLost: return DriveNotice.gpsLost.screenLine
        case .outsideCoverage: return DriveNotice.leftCoverage.screenLine
        case .on:
            guard let restoredAt, moment.timeIntervalSince(restoredAt) <= Self.restoredShownSeconds else { return nil }
            return DriveNotice.gpsRestored.screenLine
        }
    }

    private mutating func evaluateSilence(at moment: Date) -> [DriveNotice] {
        guard permissionAvailable else { return [] }
        if !hadUsableFix {
            if let lastSignal = lastGoodAt ?? startedAt,
               moment.timeIntervalSince(lastSignal) >= Self.lostAfterSeconds {
                initialFixTimedOut = true
            }
            return []
        }
        guard !lostAnnounced, let lastGoodAt,
              moment.timeIntervalSince(lastGoodAt) >= Self.lostAfterSeconds else { return [] }
        lostAnnounced = true
        goodSince = nil
        // Time without GPS cannot confirm a border crossing. Wait for a
        // restored signal before timing a fresh change in either direction.
        coverageFlipSince = nil
        restoredAt = nil
        return [.gpsLost]
    }
}

/// The sentence a trip that has no map shows, and the one the adult screen adds under the speed.
/// Whether the drive screen's distance, curve, advice and speed describe a current fix. Once the signal is
/// announced lost (or no fix arrived in time), the last values are not current and are not shown as such.
/// `.waitingForLocation` keeps showing what arrives: a parked phone's place is current, and a permission
/// change already clears the old fix (LiveTripSession.clearDisplayFix). Display only: warnings and their
/// scheduling do not read this.
func driveFixIsCurrent(paused: Bool, availability: WarningAvailability) -> Bool {
    if paused { return true }
    switch availability {
    case .on, .outsideCoverage, .waitingForLocation: return true
    case .gpsLost, .initialFixUnavailable: return false
    }
}

func warningStatusLine(paused: Bool, availability: WarningAvailability) -> String {
    if paused { return "Warnings paused." }
    switch availability {
    case .waitingForLocation: return "Warnings paused."
    case .initialFixUnavailable: return "No GPS signal. Warnings paused."
    case .on: return "Warnings are on."
    case .gpsLost: return "GPS signal lost. Warnings paused."
    case .outsideCoverage: return "Outside road data coverage. Warnings paused."
    }
}
