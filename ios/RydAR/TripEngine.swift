import CoreLocation
import CoreMotion
import Foundation
import UIKit

enum DriveRules {
    static let matchConfidenceMinimum = 0.9
    static let requiredFixes = 3
    static let matchGapSeconds: TimeInterval = 5
    static let junctionGapMeters = 30.0
    static let onCurveMeters = 25.0
    /// Past the closest approach by this much, and no longer aimed at the curve, counts as passed.
    static let passClearMeters = 25.0
    /// A locked curve that heading has lost stays on screen while the car is still this close.
    static let lockHoldMeters = 45.0
    /// Inside that hold, moving this far back out means the curve was left behind.
    static let lockLeaveMeters = 15.0
    static let lateSpeedMeters = 40.0
    /// A warning needs at least this much road, or this many seconds at the current speed,
    /// whichever is longer. Closer than that it is noise, not a warning.
    static let minimumWarningMeters = 30.0
    static let minimumWarningSeconds = 3.0
    /// A bend counts as moving away once the car is this much farther than its closest approach.
    static let approachSlackMeters = 10.0
    /// A pass is only logged, and uploaded, if the car came this close to the curve.
    static let passRecordMeters = 40.0
    /// A curve off to the side is on another road when its sideways offset exceeds the larger of
    /// this and a tenth of the distance.
    static let lateralFloorMeters = 20.0
    static let lateralFraction = 0.1
    static let searchRadiusMeters = 450.0
    static let movingSpeedMps = 1.0
    static let gpsAccuracyLimitMeters = 30.0
    static let gpsMaxAgeSeconds: TimeInterval = 3
    /// Material may lower a paved file at 0.7. On the held-out sequences that
    /// kept the same precision as 0.8 and caught more unpaved frames. Water,
    /// snow, and severe stay at cameraConfidence.
    static let materialConfidence = 0.7
    static let cameraConfidence = 0.8
    static let brakingGs = 0.12
    static let brakingDeceleration = 0.5
    static let gpsOnlyDeceleration = 1.2
}

enum Geo {
    static let metersPerDegreeLatitude = 111_320.0

    static func metersPerDegreeLongitude(_ latitude: Double) -> Double {
        metersPerDegreeLatitude * cos(latitude * .pi / 180)
    }

    static func degreeSpan(latitude: Double, radiusMeters: Double) -> (latitude: Double, longitude: Double) {
        let longitudeScale = max(1, metersPerDegreeLongitude(latitude))
        return (radiusMeters / metersPerDegreeLatitude, radiusMeters / longitudeScale)
    }

    static func distanceMeters(fromLat: Double, fromLon: Double, toLat: Double, toLon: Double) -> Double {
        let east = (toLon - fromLon) * metersPerDegreeLongitude(fromLat)
        let north = (toLat - fromLat) * metersPerDegreeLatitude
        return hypot(east, north)
    }

    /// Straight-line distance to the curve's farthest stored point (its marker when it has no line).
    static func farthestMeters(latitude: Double, longitude: Double, curve: Curve) -> Double {
        let points = curve.coordinates.isEmpty
            ? [MapPoint(longitude: curve.longitude, latitude: curve.latitude)]
            : curve.coordinates
        return points.map {
            distanceMeters(fromLat: latitude, fromLon: longitude, toLat: $0.latitude, toLon: $0.longitude)
        }.max() ?? 0
    }

    static func distanceToCurve(latitude: Double, longitude: Double, curve: Curve) -> Double {
        sight(latitude: latitude, longitude: longitude, courseDegrees: 0, curve: curve).distanceMeters
    }

    static func sight(latitude: Double, longitude: Double, courseDegrees: Double, curve: Curve) -> CurveSight {
        let points = curve.coordinates.isEmpty
            ? [MapPoint(longitude: curve.longitude, latitude: curve.latitude)]
            : curve.coordinates
        let longitudeScale = metersPerDegreeLongitude(latitude)
        var bestDistance = Double.greatestFiniteMagnitude
        var bestEast = 0.0
        var bestNorth = 0.0
        var bestTangent = 0.0
        if points.count == 1 {
            let east = (points[0].longitude - longitude) * longitudeScale
            let north = (points[0].latitude - latitude) * metersPerDegreeLatitude
            bestDistance = hypot(east, north)
            bestEast = east
            bestNorth = north
            bestTangent = bearing(east: east, north: north)
        } else {
            for index in 0..<(points.count - 1) {
                let start = points[index]
                let end = points[index + 1]
                let startEast = (start.longitude - longitude) * longitudeScale
                let startNorth = (start.latitude - latitude) * metersPerDegreeLatitude
                let endEast = (end.longitude - longitude) * longitudeScale
                let endNorth = (end.latitude - latitude) * metersPerDegreeLatitude
                let spanEast = endEast - startEast
                let spanNorth = endNorth - startNorth
                let lengthSquared = spanEast * spanEast + spanNorth * spanNorth
                let t: Double
                if lengthSquared < 1e-6 {
                    t = 0
                } else {
                    let projection = (-startEast * spanEast - startNorth * spanNorth) / lengthSquared
                    t = min(1, max(0, projection))
                }
                let closestEast = startEast + spanEast * t
                let closestNorth = startNorth + spanNorth * t
                let distance = hypot(closestEast, closestNorth)
                if distance < bestDistance {
                    bestDistance = distance
                    bestEast = closestEast
                    bestNorth = closestNorth
                    bestTangent = bearing(east: spanEast, north: spanNorth)
                }
            }
        }
        let error: Double
        let tangentError = min(headingError(courseDegrees, bestTangent), headingError(courseDegrees, opposite(bestTangent)))
        if bestDistance < DriveRules.onCurveMeters {
            error = tangentError
        } else {
            error = headingError(courseDegrees, bearing(east: bestEast, north: bestNorth))
        }
        return CurveSight(distanceMeters: bestDistance, headingError: error, tangentError: points.count == 1 ? 0 : tangentError)
    }

    static func headingError(_ course: Double, _ bearing: Double) -> Double {
        var delta = abs(normalize(course) - normalize(bearing))
        if delta > 180 { delta = 360 - delta }
        return delta
    }

    static func compass(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = abs(safeInt((normalize(degrees) + 22.5) / 45)) % 8
        return names[index]
    }

    private static func opposite(_ bearing: Double) -> Double {
        let value = bearing + 180
        return value >= 360 ? value - 360 : value
    }

    private static func normalize(_ degrees: Double) -> Double {
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    private static func bearing(east: Double, north: Double) -> Double {
        var degrees = atan2(east, north) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return degrees
    }
}

struct CurveSight {
    var distanceMeters: Double
    var headingError: Double
    /// Angle between the car's course and the curve's own line at its nearest point, either way along it.
    /// Zero for a curve with a single point, which has no line.
    var tangentError: Double = 0
}

struct LocationFix: Equatable {
    var latitude: Double
    var longitude: Double
    var speedMps: Double
    var speedAccuracyMps: Double
    var courseDegrees: Double
    var horizontalAccuracyMeters: Double
    var timestamp: Date

    init(
        latitude: Double,
        longitude: Double,
        speedMps: Double,
        speedAccuracyMps: Double,
        courseDegrees: Double,
        horizontalAccuracyMeters: Double,
        timestamp: Date
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.speedMps = speedMps
        self.speedAccuracyMps = speedAccuracyMps
        self.courseDegrees = courseDegrees
        self.horizontalAccuracyMeters = horizontalAccuracyMeters
        self.timestamp = timestamp
    }

    init(_ location: CLLocation) {
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        speedMps = location.speed
        speedAccuracyMps = location.speedAccuracy
        courseDegrees = location.course
        horizontalAccuracyMeters = location.horizontalAccuracy
        timestamp = location.timestamp
    }
}

enum DrivePrompt: Equatable {
    case speak
}

struct DriveGate: Equatable {
    var allowsSound: Bool
    var allowsCamera: Bool
    var allowsUpload: Bool
}

struct DriveSnapshot: Equatable {
    var driverMode: DriverMode?
    var tripID: String?
    var paused = false
    var nextCurveMeters: Double?
    var surface: RoadSurface?
    var surfaceUI: SurfaceUI?
    var cameraAllowed = false
    var uploadAllowed = false
    var matchedCurveID: String?
    var lookAheadMeters: Double?
    var lastPrompt: DrivePrompt?
    var spokenLine: String?
}

struct TripUpdate: Equatable {
    var prompt: DrivePrompt?
    var spokenLine: String?
    var gate: DriveGate
    var matchedCurveID: String?
    var matchConfidence: Double
    var matchStreak: Int
    var junctionAmbiguous: Bool
    var lookAheadMeters: Double?
    var distanceMeters: Double?
    var surface: RoadSurface?
    var surfaceUI: SurfaceUI?
    var completed: [CompletedPass]
    var gpsGood = false
    var gpsStatus = "Waiting for location"
    var measuredSpeedMPH: Double? = nil
    var promptSpeedMPH: Double? = nil
    /// Present when this fix has a real coordinate. The drive screen geocodes it while stopped.
    var latitude: Double? = nil
    var longitude: Double? = nil
    var screeningRange: ScreeningRange? = nil
    /// What the drive screen shows for the advisory, including the mph to slow to.
    var advisoryNotice: String? = nil
    /// Uses the tightest bend in a grouped warning, rather than only the focused bend.
    var advisoryWarning: Bool? = nil
    /// Study mode reads these. Every approach in progress, with its distance this fix.
    var studySamples: [StudyCurveSample] = []
    /// Curves a warning covers when one is triggered at this fix, whether or not it is played.
    var warnedCurves: [StudyWarnedCurve] = []
    /// A plain "sharp turn ahead" for a bend too tight for numeric advice. Carries no speed.
    var sharpTurnCaution = false
}

func driveGate(mode: DriverMode?, speedMps: Double, dashEnabled: Bool, uploadOptIn: Bool) -> DriveGate {
    guard let mode else {
        return DriveGate(allowsSound: false, allowsCamera: false, allowsUpload: false)
    }
    let sound = allowsInDriveSound(mode)
    switch mode {
    case .under18:
        return DriveGate(
            allowsSound: true,
            allowsCamera: false,
            allowsUpload: UploadConsent.mayUpload(mode: .under18, optIn: uploadOptIn)
        )
    case .adult:
        return DriveGate(
            allowsSound: sound,
            allowsCamera: dashEnabled,
            allowsUpload: uploadOptIn
        )
    case .passenger:
        return DriveGate(allowsSound: false, allowsCamera: false, allowsUpload: false)
    }
}

func gpsIsGood(_ fix: LocationFix, now: Date) -> Bool {
    guard fix.horizontalAccuracyMeters >= 0,
          fix.horizontalAccuracyMeters <= DriveRules.gpsAccuracyLimitMeters else { return false }
    guard fix.speedMps >= 0, fix.speedAccuracyMps >= 0 else { return false }
    guard fix.courseDegrees >= 0, fix.courseDegrees <= 360 else { return false }
    let age = now.timeIntervalSince(fix.timestamp)
    return age >= -1 && age <= DriveRules.gpsMaxAgeSeconds
}

/// A parked phone often has a coordinate and still reports speed and course as unknown.
/// That is not a missing location. A curve match needs both. The drive screen shows the
/// place and 0 mph for this case; this phrase stays the engine's status.
func gpsStatusText(for fix: LocationFix, now: Date) -> String {
    if gpsIsGood(fix, now: now) { return "GPS ready" }
    if isStationaryFix(fix, now: now) { return "Standing still" }
    if isFresh(fix, now: now), hasPrecisePosition(fix), motionIsUnknown(fix),
       fix.speedMps >= DriveRules.movingSpeedMps {
        return "Direction unknown"
    }
    if isFresh(fix, now: now),
       fix.horizontalAccuracyMeters > DriveRules.gpsAccuracyLimitMeters,
       fix.horizontalAccuracyMeters.isFinite {
        return "Location isn't precise enough"
    }
    return "Waiting for location"
}

func hasPrecisePosition(_ fix: LocationFix) -> Bool {
    fix.horizontalAccuracyMeters >= 0
        && fix.horizontalAccuracyMeters <= DriveRules.gpsAccuracyLimitMeters
}

func isFresh(_ fix: LocationFix, now: Date) -> Bool {
    let age = now.timeIntervalSince(fix.timestamp)
    return age >= -1 && age <= DriveRules.gpsMaxAgeSeconds
}

func motionIsUnknown(_ fix: LocationFix) -> Bool {
    fix.speedMps < 0 || fix.speedAccuracyMps < 0
        || fix.courseDegrees < 0 || fix.courseDegrees > 360
}

/// Positioned and fresh, but the phone has no usable speed or course and is not moving.
func isStationaryFix(_ fix: LocationFix, now: Date) -> Bool {
    hasPrecisePosition(fix) && isFresh(fix, now: now) && motionIsUnknown(fix)
        && fix.speedMps < DriveRules.movingSpeedMps
}

/// A coordinate the screen can name. Invalid accuracy means there is no position yet.
func readableCoordinate(_ fix: LocationFix) -> (latitude: Double, longitude: Double)? {
    guard fix.horizontalAccuracyMeters >= 0, fix.horizontalAccuracyMeters.isFinite else { return nil }
    guard fix.latitude >= -90, fix.latitude <= 90, fix.longitude >= -180, fix.longitude <= 180 else { return nil }
    return (fix.latitude, fix.longitude)
}

/// Speed for the drive screen. A stopped phone reports speed as unknown, which is 0 mph,
/// not a missing reading. A fix with no position still has no speed.
func displayedSpeedMPH(for fix: LocationFix, now: Date) -> Double? {
    if let measured = measuredSpeedMPH(speedMps: fix.speedMps) {
        return measured
    }
    if isStationaryFix(fix, now: now) { return 0 }
    return nil
}

/// What to show before a usable fix arrives. A denied or reduced-accuracy
/// choice is not still loading.
func locationBanner(authorization: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization) -> String {
    switch authorization {
    case .denied, .restricted:
        return "Location is off"
    default:
        if accuracy == .reducedAccuracy { return "Precise location is off" }
        return "Waiting for location"
    }
}

/// A driver trip needs permission for precise updates, not just a cached coordinate.
func tripLocationPermission(authorization: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization) -> Bool {
    (authorization == .authorizedAlways || authorization == .authorizedWhenInUse)
        && accuracy == .fullAccuracy
}

func canWarn(on curve: Curve) -> Bool {
    if !curve.qualityFlags.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
    if curve.closedLoop { return false }
    if curve.radiusFeet < 50 { return false }
    if curve.roadClass.range(of: "private", options: .caseInsensitive) != nil { return false }
    if curve.roadClass.range(of: "ramp", options: .caseInsensitive) != nil { return false }
    if isRampDesign(curve.roadDesign) { return false }
    return true
}

func isRampDesign(_ design: String) -> Bool {
    let name = design.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if name.isEmpty { return false }
    let allowed = [
        "single carriageway", "dual carriageway", "frontage road",
        "sc", "dc", "dual carriage",
    ]
    return !allowed.contains(name)
}

struct TripMatcher {
    var driverMode: DriverMode?
    var dashEnabled = false
    var uploadOptIn = false
    var tread: TreadChoice = .unsure
    /// Vehicle, alert level, wet road. Only ever makes a warning earlier or the advice lower.
    var engineContext = EngineContext.standard
    var sharpTurnEnabled = false
    /// Off by default. See `CrossingGuard`.
    var crossingGuardEnabled = false
    private var sharpTurns = SharpTurnTracker()

    private var streakID: String?
    private var streak = 0
    private var lastMatchAt: Date?
    private var spokenThisPass: Set<String> = []
    private var groupedCoverage: [String: (start: Double, endMeters: Double, members: Set<String>)] = [:]
    private var odometerMeters = 0.0
    private var lastAcceptedAt: Date?
    /// Bends that were due a warning but were too close or already behind. They never speak late.
    private var silencedThisPass: Set<String> = []
    private var tracks: [String: ApproachTrack] = [:]
    /// The curve the drive screen is counting down. It stays put when a close-range
    /// heading wobble drops the match below the speaking threshold.
    private var lockedID: String?
    private var lowConfidenceLockFixes = 0

    mutating func begin(driverMode: DriverMode, tread: TreadChoice = .unsure) {
        self.driverMode = driverMode
        self.tread = tread
        streakID = nil
        streak = 0
        lastMatchAt = nil
        spokenThisPass = []
        groupedCoverage = [:]
        odometerMeters = 0
        lastAcceptedAt = nil
        silencedThisPass = []
        tracks = [:]
        lockedID = nil
        lowConfidenceLockFixes = 0
        sharpTurns.reset()
    }

    /// Forgets the approach in progress but keeps the trip's mode and tread. A pause means the car
    /// was parked, so a curve entered before it must not complete as a pass wherever the car resumes.
    mutating func resetApproach() {
        streakID = nil
        streak = 0
        lastMatchAt = nil
        spokenThisPass = []
        groupedCoverage = [:]
        silencedThisPass = []
        tracks = [:]
        lockedID = nil
        lowConfidenceLockFixes = 0
        sharpTurns.reset()
    }

    mutating func end() {
        driverMode = nil
        streakID = nil
        streak = 0
        lastMatchAt = nil
        spokenThisPass = []
        groupedCoverage = [:]
        odometerMeters = 0
        lastAcceptedAt = nil
        silencedThisPass = []
        tracks = [:]
        lockedID = nil
        lowConfidenceLockFixes = 0
        sharpTurns.reset()
    }

    mutating func ingest(
        fix: LocationFix,
        nearby: [Curve],
        memoryForContext: (String) -> ApproachMemory = { _ in ApproachMemory(latePasses: 0, earlyPasses: 0) },
        curveMemory: (String) -> ApproachMemory = { _ in ApproachMemory(latePasses: 0, earlyPasses: 0) },
        contextOnset: (String) -> OnsetMemory = { _ in .empty },
        curveOnset: (String) -> OnsetMemory = { _ in .empty },
        onsetNet: () -> OnsetNet = { OnsetNet.initial },
        vision: VisionCaution = VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false),
        camera: CameraEvidence? = nil,
        braking: Bool = false,
        brakeDecel: Double = 0,
        personalization: PersonalizationInput? = nil,
        now: Date? = nil
    ) -> TripUpdate {
        let moment = now ?? fix.timestamp
        let coordinate = readableCoordinate(fix)
        let gate = driveGate(
            mode: driverMode,
            speedMps: fix.speedMps,
            dashEnabled: dashEnabled,
            uploadOptIn: uploadOptIn
        )
        guard gpsIsGood(fix, now: moment) else {
            if let lastMatchAt, moment.timeIntervalSince(lastMatchAt) > DriveRules.matchGapSeconds {
                streak = 0
                streakID = nil
                self.lastMatchAt = nil
                lockedID = nil
                lowConfidenceLockFixes = 0
            }
            return TripUpdate(
                prompt: nil,
                spokenLine: nil,
                gate: gate,
                matchedCurveID: nil,
                matchConfidence: 0,
                matchStreak: 0,
                junctionAmbiguous: false,
                lookAheadMeters: nil,
                distanceMeters: nil,
                surface: nil,
                surfaceUI: nil,
                completed: [],
                gpsStatus: gpsStatusText(for: fix, now: moment),
                measuredSpeedMPH: displayedSpeedMPH(for: fix, now: moment),
                latitude: coordinate?.latitude,
                longitude: coordinate?.longitude
            )
        }

        if let previous = lastAcceptedAt, fix.timestamp > previous {
            let dt = min(fix.timestamp.timeIntervalSince(previous), DriveRules.matchGapSeconds)
            odometerMeters += max(0, fix.speedMps) * dt
        }
        lastAcceptedAt = max(lastAcceptedAt ?? fix.timestamp, fix.timestamp)

        let scored = score(
            fix: fix,
            nearby: nearby,
            moment: moment,
            gate: gate,
            vision: vision,
            camera: camera,
            memoryForContext: memoryForContext,
            curveMemory: curveMemory,
            contextOnset: contextOnset,
            curveOnset: curveOnset,
            onsetNet: onsetNet,
            personalization: personalization
        )
        let hot = scored
            .filter { $0.confidence >= DriveRules.matchConfidenceMinimum }
            .sorted { $0.distance < $1.distance }
        var ambiguous = false
        if hot.count >= 2, hot[1].distance - hot[0].distance < DriveRules.junctionGapMeters,
           !Self.sameRoad(hot[0].curve, hot[1].curve) {
            // Two bends that close together on one road are an S-curve, not a junction.
            ambiguous = true
        }
        if let lockedID {
            if let held = scored.first(where: { $0.curve.id == lockedID }) {
                lowConfidenceLockFixes = held.confidence < DriveRules.matchConfidenceMinimum
                    ? lowConfidenceLockFixes + 1 : 0
                let closerMatch = !ambiguous && hot.first.map {
                    $0.curve.id != lockedID
                        && $0.distance + DriveRules.junctionGapMeters < held.distance
                } == true
                let lostHeading = lowConfidenceLockFixes >= DriveRules.requiredFixes
                let canSwitch = held.distance > DriveRules.lockHoldMeters && (lostHeading || closerMatch)
                if !keepsLock(held, track: tracks[lockedID]) || canSwitch {
                    self.lockedID = nil
                    lowConfidenceLockFixes = 0
                }
            } else {
                self.lockedID = nil
                lowConfidenceLockFixes = 0
            }
        }
        if self.lockedID == nil, !ambiguous, let candidate = hot.first {
            self.lockedID = candidate.curve.id
            lowConfidenceLockFixes = 0
        }

        var completed: [CompletedPass] = []
        var studySamples: [StudyCurveSample] = []
        let seen = Set(scored.map { $0.curve.id })
        for item in scored {
            if tracks[item.curve.id] == nil && !item.ahead { continue }
            var track = tracks[item.curve.id] ?? ApproachTrack(
                curveID: item.curve.id,
                minDistance: item.distance,
                lastDistance: item.distance,
                approachSpeed: 0,
                courseDegrees: fix.courseDegrees,
                baseLookAhead: item.baseLookAhead,
                baseWhenBraking: nil,
                warnDistance: nil,
                lookAhead: item.lookAhead,
                brakingOnset: nil,
                spoke: false,
                entered: false,
                fastInside40: false,
                surface: item.surface,
                vLo: item.baseRange.low,
                vHi: item.baseRange.high,
                radiusFeet: item.curve.radiusFeet,
                onsetSpeedMps: 0,
                peakDecel: 0,
                dark: item.dark,
                wet: item.wet
            )
            track.lastDistance = item.distance
            studySamples.append(StudyCurveSample(curveID: item.curve.id, distanceMeters: item.distance, ahead: item.ahead))
            track.baseLookAhead = item.baseLookAhead
            track.lookAhead = item.lookAhead
            track.surface = item.surface
            track.vLo = item.baseRange.low
            track.vHi = item.baseRange.high
            track.radiusFeet = item.curve.radiusFeet
            track.dark = item.dark
            track.wet = item.wet
            if item.ahead, item.distance <= item.lookAhead {
                track.peakDecel = max(track.peakDecel, max(0, brakeDecel))
            }
            if item.distance < track.minDistance {
                track.minDistance = item.distance
                track.courseDegrees = fix.courseDegrees
            }
            if item.ahead && item.distance <= item.lookAhead && item.effective > track.approachSpeed {
                track.entered = true
                track.approachSpeed = item.effective
            }
            if item.distance <= DriveRules.lateSpeedMeters && shouldSpeak(effectiveSpeed: item.effective, range: item.baseRange) {
                track.fastInside40 = true
            }
            // A brake beyond this warning window is for something else. Counting it
            // as an early curve brake blocks a later, real onset from moving the prompt.
            if braking, !ambiguous, lockedID == item.curve.id, track.brakingOnset == nil,
               item.distance <= item.lookAhead {
                track.brakingOnset = item.distance
                track.baseWhenBraking = item.baseLookAhead
                track.onsetSpeedMps = max(0, fix.speedMps)
            }
            if spokenThisPass.contains(item.curve.id) {
                track.spoke = true
            }
            let passed = track.entered && !item.ahead
                && item.distance > track.minDistance + DriveRules.passClearMeters
            if passed {
                tracks.removeValue(forKey: item.curve.id)
                spokenThisPass.remove(item.curve.id)
                groupedCoverage.removeValue(forKey: item.curve.id)
                silencedThisPass.remove(item.curve.id)
                if track.minDistance <= DriveRules.passRecordMeters {
                    completed.append(makePass(track, at: moment))
                }
            } else {
                tracks[item.curve.id] = track
            }
        }
        for identifier in tracks.keys where !seen.contains(identifier) {
            guard let track = tracks.removeValue(forKey: identifier) else { continue }
            spokenThisPass.remove(identifier)
            groupedCoverage.removeValue(forKey: identifier)
            silencedThisPass.remove(identifier)
            if track.entered, track.minDistance <= DriveRules.passRecordMeters {
                completed.append(makePass(track, at: moment))
            }
        }
        for item in scored where item.ahead {
            guard let coverage = groupedCoverage[item.curve.id],
                  odometerMeters - coverage.start + item.distance > coverage.endMeters,
                  let track = tracks[item.curve.id], track.minDistance > DriveRules.onCurveMeters else { continue }
            let advisory = advisorySpeedMPH(item.range)
            let slowerPending = scored.contains { other in
                coverage.members.contains(other.curve.id) && tracks[other.curve.id] != nil
                    && advisorySpeedMPH(other.range) < advisory
            }
            if !slowerPending {
                spokenThisPass.remove(item.curve.id)
                groupedCoverage.removeValue(forKey: item.curve.id)
            }
        }

        if let lockedID, completed.contains(where: { $0.curveID == lockedID }) {
            self.lockedID = nil
            lowConfidenceLockFixes = 0
        }
        if self.lockedID == nil, !ambiguous {
            let done = Set(completed.map(\.curveID))
            if let next = hot.first(where: { !done.contains($0.curve.id) }) {
                self.lockedID = next.curve.id
                lowConfidenceLockFixes = 0
            }
        }
        let focus = lockedID.flatMap { id in scored.first { $0.curve.id == id } }
        noteStreak(for: focus, at: moment)

        var prompt: DrivePrompt?
        var spokenLine: String?
        var advisoryNotice: String?
        var advisoryWarning: Bool?
        var warnedCurves: [StudyWarnedCurve] = []
        if let focus {
            let focusStretch = stretch(around: focus, in: scored)
            let tightest = tightestCurve(of: focusStretch, in: scored) ?? focus
            let over = focus.effective > tightest.warnAbove
            advisoryNotice = CurveAlerts.displayNotice(
                stretch: focusStretch,
                overAdvisory: over,
                counted: engineContext.alertLevel == .grouped
            )
            advisoryWarning = over
        }

        // Any confident bend ahead may speak once it is inside its own warning distance, not
        // only the nearest one. A sharp bend behind a gentle one would otherwise wait until
        // the gentle one is passed. Bends too close to give a useful warning, or already
        // moving away, stay silent and are not offered again.
        let minimumWarning = max(DriveRules.minimumWarningMeters, max(0, fix.speedMps) * DriveRules.minimumWarningSeconds)
        var chosen: (curve: ScoredCurve, stretch: [CurveApproach])?
        for item in hot where item.ahead && item.distance <= item.lookAhead {
            let identifier = item.curve.id
            guard !spokenThisPass.contains(identifier), !silencedThisPass.contains(identifier) else { continue }
            let around = stretch(around: item, in: scored)
            let tightest = tightestCurve(of: around, in: scored) ?? item
            guard item.effective > tightest.warnAbove else { continue }
            let approaching = tracks[identifier].map {
                item.distance <= $0.minDistance + DriveRules.approachSlackMeters
            } ?? true
            if item.distance < minimumWarning || !approaching {
                silencedThisPass.insert(identifier)
                continue
            }
            chosen = (item, around)
            break
        }
        if let chosen, streak >= DriveRules.requiredFixes, !ambiguous, gate.allowsSound {
            prompt = .speak
            let cap = chosen.stretch.count >= 2 ? pendingGroupLimit(overlapping: chosen.curve, in: scored) : nil
            let warning = CurveAlerts.warning(
                stretch: chosen.stretch, counted: engineContext.alertLevel == .grouped, maximumMPH: cap, at: fix
            )
            spokenLine = warning.line
            warnedCurves = chosen.stretch.map { StudyWarnedCurve(curveID: $0.id, distanceMeters: $0.distanceMeters) }
            let members = warning.endMeters == nil ? [] : Set(chosen.stretch.map(\.id))
            for approach in chosen.stretch {
                spokenThisPass.insert(approach.id)
                if let endMeters = warning.endMeters {
                    groupedCoverage[approach.id] = (odometerMeters, endMeters, members)
                }
                if var track = tracks[approach.id] {
                    track.spoke = true
                    track.warnDistance = approach.distanceMeters
                    tracks[approach.id] = track
                }
            }
        }

        var sharpTurnCaution = false
        if sharpTurnEnabled {
            sharpTurnCaution = sharpTurns.evaluate(
                fix: fix,
                nearby: nearby,
                effectiveSpeedMPH: effectiveSpeedMPH(speedMps: max(0, fix.speedMps), accuracyMps: max(0, fix.speedAccuracyMps)),
                moment: moment,
                soundAllowed: gate.allowsSound,
                blocked: prompt != nil || ambiguous
            )
            if sharpTurnCaution {
                prompt = .speak
                spokenLine = SharpTurnCaution.spokenLine
            }
        }

        return TripUpdate(
            prompt: prompt,
            spokenLine: spokenLine,
            gate: gate,
            matchedCurveID: focus?.curve.id,
            matchConfidence: focus?.confidence ?? 0,
            matchStreak: streak,
            junctionAmbiguous: ambiguous,
            lookAheadMeters: focus?.lookAhead,
            distanceMeters: focus?.distance,
            surface: focus?.surface,
            surfaceUI: focus?.surfaceUI,
            completed: completed,
            gpsGood: true,
            gpsStatus: "GPS ready",
            measuredSpeedMPH: displayedSpeedMPH(for: fix, now: moment),
            promptSpeedMPH: focus?.effective,
            latitude: coordinate?.latitude,
            longitude: coordinate?.longitude,
            screeningRange: focus?.range,
            advisoryNotice: advisoryNotice,
            advisoryWarning: advisoryWarning,
            studySamples: studySamples,
            warnedCurves: warnedCurves,
            sharpTurnCaution: sharpTurnCaution
        )
    }

    /// Hold a curve that was acquired at the speaking threshold until it is passed
    /// or the car has clearly left it. A heading dip near the curve does not qualify.
    private func keepsLock(_ item: ScoredCurve, track: ApproachTrack?) -> Bool {
        guard item.ahead else {
            let close = item.distance <= DriveRules.lockHoldMeters
            let leaving = track.map { item.distance > $0.minDistance + DriveRules.lockLeaveMeters } ?? true
            return close && !leaving
        }
        return true
    }

    private static func sameRoad(_ a: Curve, _ b: Curve) -> Bool {
        let road = a.roadName.trimmingCharacters(in: .whitespacesAndNewlines)
        return !road.isEmpty && a.county == b.county && a.roadName == b.roadName
    }

    /// Back-to-back bends on one road that a single warning can cover. A nearby bend on a
    /// different road is not part of this stretch, and unknown road names stay single-curve.
    private func pendingGroupLimit(overlapping anchor: ScoredCurve, in scored: [ScoredCurve]) -> Int? {
        scored.compactMap { member -> Int? in
            guard member.ahead, Self.sameRoad(anchor.curve, member.curve),
                  let track = tracks[member.curve.id], track.minDistance > DriveRules.onCurveMeters,
                  let coverage = groupedCoverage[member.curve.id],
                  odometerMeters - coverage.start + anchor.distance <= coverage.endMeters else { return nil }
            return advisorySpeedMPH(member.range)
        }.min()
    }

    private func stretch(around anchor: ScoredCurve, in scored: [ScoredCurve]) -> [CurveApproach] {
        let approaches = scored.filter {
            $0.curve.id == anchor.curve.id || (
                $0.confidence >= DriveRules.matchConfidenceMinimum && Self.sameRoad(anchor.curve, $0.curve)
            )
        }.filter(\.ahead).map {
            CurveApproach(id: $0.curve.id, distanceMeters: $0.distance, advisoryMPH: advisorySpeedMPH($0.range), reachMeters: $0.reach)
        }
        let anchorApproach = CurveApproach(
            id: anchor.curve.id,
            distanceMeters: anchor.distance,
            advisoryMPH: advisorySpeedMPH(anchor.range),
            reachMeters: anchor.reach
        )
        return CurveAlerts.stretch(focus: anchorApproach, ahead: approaches, grouping: engineContext.alertLevel.grouping)
    }

    private func tightestCurve(of stretch: [CurveApproach], in scored: [ScoredCurve]) -> ScoredCurve? {
        guard let tightest = stretch.min(by: { $0.advisoryMPH < $1.advisoryMPH }) else { return nil }
        return scored.first { $0.curve.id == tightest.id }
    }

    /// The locked curve keeps earning the speaking streak, including fixes whose
    /// heading is too noisy to speak. A curve that was already confirmed does not
    /// make the next one wait out another three fixes.
    private mutating func noteStreak(for focus: ScoredCurve?, at moment: Date) {
        if let focus {
            let gap = lastMatchAt.map { moment.timeIntervalSince($0) }
            let continuous = gap.map { $0 <= DriveRules.matchGapSeconds } ?? false
            if focus.curve.id == streakID, continuous {
                streak += 1
            } else if continuous, streak >= DriveRules.requiredFixes {
                streakID = focus.curve.id
                streak = DriveRules.requiredFixes
            } else {
                streakID = focus.curve.id
                streak = 1
            }
            lastMatchAt = moment
        } else if let lastMatchAt, moment.timeIntervalSince(lastMatchAt) > DriveRules.matchGapSeconds {
            streak = 0
            streakID = nil
            self.lastMatchAt = nil
        }
    }

    private func score(
        fix: LocationFix,
        nearby: [Curve],
        moment: Date,
        gate: DriveGate,
        vision: VisionCaution,
        camera: CameraEvidence?,
        memoryForContext: (String) -> ApproachMemory,
        curveMemory: (String) -> ApproachMemory,
        contextOnset: (String) -> OnsetMemory,
        curveOnset: (String) -> OnsetMemory,
        onsetNet: () -> OnsetNet,
        personalization: PersonalizationInput?
    ) -> [ScoredCurve] {
        let hour = Calendar.current.component(.hour, from: moment)
        let net = onsetNet()
        let visionUsed = gate.allowsCamera
            ? vision
            : VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false)
        let cameraUsed = gate.allowsCamera ? camera : nil
        let speed = max(0, fix.speedMps)
        var contextMemories: [String: ApproachMemory] = [:]
        var contextOnsets: [String: OnsetMemory] = [:]
        return nearby.compactMap { curve in
            guard canWarn(on: curve) else { return nil }
            let geometry = Geo.sight(
                latitude: fix.latitude,
                longitude: fix.longitude,
                courseDegrees: fix.courseDegrees,
                curve: curve
            )
            let ahead = geometry.headingError <= 90
            // A curve far off to the side of the line of travel is on another road, even when
            // it lies in the direction the car is facing.
            let sideways = geometry.distanceMeters * sin(geometry.headingError * .pi / 180)
            let onThisRoad = geometry.distanceMeters < DriveRules.onCurveMeters
                || sideways <= max(DriveRules.lateralFloorMeters, geometry.distanceMeters * DriveRules.lateralFraction)
            let aligned = !crossingGuardEnabled || CrossingGuard.keepsMatch(distanceMeters: geometry.distanceMeters, tangentError: geometry.tangentError)
            let confidence = ahead && onThisRoad && aligned ? max(0, cos(geometry.headingError * .pi / 180)) : 0
            let fused = fuseSurface(fileLabel: curve.surface, camera: cameraUsed, threshold: DriveRules.materialConfidence)
            let baseRange = screeningRange(radiusFeet: curve.radiusFeet, surface: fused.0, tread: tread)
            let effective = effectiveSpeedMPH(speedMps: speed, accuracyMps: max(0, fix.speedAccuracyMps))
            let dark = isDarkNow(date: moment, hour: hour, latitude: fix.latitude, longitude: fix.longitude)
            let key = approachContextKey(surface: fused.0, radiusFeet: curve.radiusFeet, hour: hour)
            let memory = contextMemories[key] ?? memoryForContext(key)
            contextMemories[key] = memory
            let contextOnsetMemory = contextOnsets[key] ?? contextOnset(key)
            contextOnsets[key] = contextOnsetMemory
            let base = baseLookAheadMeters(speedMps: speed)
            let extended = lookAheadMeters(
                speedMps: speed,
                memory: memory,
                vision: visionUsed,
                curveMemory: curveMemory(curve.id),
                contextOnset: contextOnsetMemory,
                curveOnset: curveOnset(curve.id),
                onsetNet: net,
                radiusFeet: curve.radiusFeet,
                surface: fused.0,
                night: dark
            )
            var decision = WarningDecision.base(
                lookAheadMeters: max(extended, base),
                range: baseRange,
                effectiveSpeedMPH: effective
            )
            let wet = visionUsed.standingWaterOrSnow || engineContext.manualWet
            if let personalization {
                decision = personalize(
                    base: decision,
                    profile: personalization.profile,
                    context: PersonalizationContext(
                        teen: driverMode == .under18,
                        dark: dark,
                        wet: wet,
                        speedMps: speed,
                        effectiveSpeedMPH: effective
                    )
                )
            }
            var context = engineContext
            context.cameraWet = visionUsed.standingWaterOrSnow
            context.dark = dark
            decision = applyEngineContext(
                to: decision,
                context: context,
                speedMps: speed,
                effectiveSpeedMPH: effective
            )
            return ScoredCurve(
                curve: curve,
                distance: geometry.distanceMeters,
                reach: Geo.farthestMeters(latitude: fix.latitude, longitude: fix.longitude, curve: curve),
                confidence: confidence,
                ahead: ahead,
                lookAhead: decision.lookAheadMeters,
                baseLookAhead: base,
                surface: fused.0,
                surfaceUI: fused.1,
                range: ScreeningRange(low: decision.suggestedLowMPH, high: decision.suggestedHighMPH),
                baseRange: baseRange,
                warnAbove: decision.warnAboveMPH,
                effective: effective,
                dark: dark,
                wet: wet
            )
        }
    }

    private func makePass(_ track: ApproachTrack, at moment: Date) -> CompletedPass {
        let hour = Calendar.current.component(.hour, from: moment)
        let late = passWasLate(
            brakingOnsetDistanceMeters: track.brakingOnset,
            baseLookAheadMeters: track.baseWhenBraking ?? track.baseLookAhead,
            fastAboveRangeInsideFortyMeters: track.fastInside40
        )
        return CompletedPass(
            curveID: track.curveID,
            direction: Geo.compass(track.courseDegrees),
            effectiveSpeedMPH: track.approachSpeed,
            vLoMPH: track.vLo,
            vHiMPH: track.vHi,
            spoke: track.spoke,
            hourBucket: hour,
            late: late,
            surfaceUsed: track.surface,
            radiusBand: radiusBand(feet: track.radiusFeet),
            lookAheadMeters: track.lookAhead,
            contextKey: approachContextKey(surface: track.surface, radiusFeet: track.radiusFeet, hour: hour),
            brakingDistanceMeters: track.brakingOnset,
            onsetSpeedMps: track.brakingOnset == nil ? nil : track.onsetSpeedMps,
            onsetRadiusFeet: track.radiusFeet,
            dark: track.dark,
            wet: track.wet,
            peakDecelMps2: track.brakingOnset == nil ? nil : track.peakDecel,
            warnDistanceMeters: track.warnDistance
        )
    }
}

private struct ScoredCurve {
    var curve: Curve
    var distance: Double
    /// Straight-line distance to the curve's farthest point. A grouped cue must reach at least this far.
    var reach: Double
    var confidence: Double
    var ahead: Bool
    var lookAhead: Double
    var baseLookAhead: Double
    var surface: RoadSurface
    var surfaceUI: SurfaceUI
    /// What the driver sees and hears. Equal to baseRange unless personalization tightened it.
    var range: ScreeningRange
    /// The engine's own range. Passes are recorded against this, so learning never feeds on itself.
    var baseRange: ScreeningRange
    var warnAbove: Double
    var effective: Double
    var dark: Bool
    var wet: Bool
}

private struct ApproachTrack {
    var curveID: String
    var minDistance: Double
    var lastDistance: Double
    var approachSpeed: Double
    var courseDegrees: Double
    var baseLookAhead: Double
    var baseWhenBraking: Double?
    var warnDistance: Double?
    var lookAhead: Double
    var brakingOnset: Double?
    var spoke: Bool
    var entered: Bool
    var fastInside40: Bool
    var surface: RoadSurface
    var vLo: Double
    var vHi: Double
    var radiusFeet: Double
    var onsetSpeedMps: Double
    var peakDecel: Double
    var dark: Bool
    var wet: Bool
}

final class TripEngine: NSObject, CLLocationManagerDelegate {
    let locationManager = CLLocationManager()
    let motionManager = CMMotionManager()

    var dashEnabled = false
    var uploadOptIn = false
    var tread: TreadChoice = .unsure
    /// Screen hook. The engine still matches, speaks, and logs. The screen does not.
    var onHandled: ((TripUpdate, Curve?) -> Void)?
    /// Fires when location permission changes during a trip, including a denial.
    var onLocationAuthorization: (() -> Void)?
    /// Fires when the driver is told the GPS signal or the road data went away or came back.
    var onNotice: ((DriveNotice) -> Void)?
    /// Nil reads the vehicle, alert level, and wet road from settings at every fix.
    var engineContextOverride: EngineContext?
    /// Where the trip's coverage outline comes from. Read once at the start of a trip.
    var coverageProvider: () -> CoverageRegion? = { AppCoverage.current() }
    private var notices = DriveNoticeMachine()
    private var noticeCoverage: CoverageRegion?
    private var lastCoverageCheck: Date?
    private var heldNotices: [DriveNotice] = []
    private(set) var snapshot = DriveSnapshot()
    /// Fires when a long stop starts or ends. See IdleTripMonitor. Warnings and location are not touched.
    var onIdleChange: ((IdleTripMonitor.State) -> Void)?
    private(set) var idleState = IdleTripMonitor.State.active
    private var idleMonitor = IdleTripMonitor()

    private let store: any CurveStore
    private let passLog: PassLog
    private let speech: any PromptPlaying
    /// Pilot study log. Nil unless the app opened one. See StudyStore.
    private let studyStore: StudyStore?
    var studySettings = StudySettings()
    private var studySession: StudyTripSession?
    /// Nil follows the Settings switch (rydar.personalization) at the start of each trip.
    var personalizationOverride: Bool?
    private(set) var personalizationEnabled = false
    private var profileCache = DriverProfile.empty
    private(set) var lastDeceleration = 0.0
    private var matcher = TripMatcher()
    private var tripID: String?
    private var paused = false
    private var sensorsWanted = true
    private var latestVision = VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false)
    private var latestCamera: CameraEvidence?
    private var cameraAcceptedAt: Date?
    /// Written on the motion queue at 100 Hz, read on the main thread once per fix.
    private var horizontalGs: [Double] = []
    private let motionLock = NSLock()
    /// Curves near the last database lookup, so a fix does not query and parse JSON every second.
    private var nearbyCache: (latitude: Double, longitude: Double, curves: [Curve])?
    private static let nearbyCacheMarginMeters = 100.0
    private var lastSpeedSample: (speed: Double, accuracy: Double, time: Date)?
    private var previousLocation: CLLocation?
    /// True only after a driver trip has taken the audio session.
    private var speechHeld = false
    private let precisePurposeKey = "PreciseCurve"
    private let askedPreciseKey = "rydar.askedPreciseLocation"
    private let motionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.rydar.motion"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    init(store: any CurveStore, passLog: PassLog, speech: any PromptPlaying, studyStore: StudyStore? = nil) {
        self.store = store
        self.passLog = passLog
        self.speech = speech
        self.studyStore = studyStore
        super.init()
        locationManager.delegate = self
        configurePreciseLocation()
        motionManager.deviceMotionUpdateInterval = MotionSampling.intervalSeconds
    }

    /// Opens the bundled curve file. Does not query every row, load Core ML, or start sensors.
    static func bundled(sharingNationalIndexFrom source: (any CurveStore)? = nil) throws -> TripEngine {
        TripEngine(
            store: try BundledCurveStore.open(sharingNationalIndexFrom: source),
            passLog: try PassLog(databaseURL: BundledCurves.prepareUserData()),
            speech: StyledPrompt(inner: SpeechPrompt()),
            studyStore: StudyBuild.isAvailable ? StudyStore.shared : nil
        )
    }

    func beginTrip(driverMode: DriverMode, at date: Date = Date(), startSensors: Bool = true) throws {
        if speechHeld {
            speech.releaseAfterTrip()
            speechHeld = false
        }
        let reported = TreadStore.choice ?? .unsure
        tread = reported
        matcher.begin(driverMode: driverMode, tread: reported)
        tripID = driverMode == .passenger ? UUID().uuidString : try passLog.startTrip(mode: driverMode, at: date, notes: nil)
        studySession = nil
        idleMonitor.reset()
        idleState = .active
        personalizationEnabled = driverMode != .passenger && (personalizationOverride ?? PersonalizationFlag.isEnabled())
        profileCache = personalizationEnabled ? ((try? passLog.profile()) ?? .empty) : .empty
        if let studyStore, studySettings.isActive, StudyRules.covers(driverMode) {
            let assignment = StudyAssignment.assign(
                mode: studySettings.assignmentMode,
                priorRandomized: (try? studyStore.randomizedConditions()) ?? [],
                seed: UInt64.random(in: UInt64.min...UInt64.max)
            )
            studySession = try? StudyTripSession(store: studyStore, assignment: assignment, driverMode: driverMode)
        }
        setScreenAwake(driverMode != .under18)
        RoadConditionStore.setWet(false)
        notices.reset(at: date, permissionAvailable: !startSensors || preciseTripPermission)
        heldNotices = []
        noticeCoverage = coverageProvider()
        lastCoverageCheck = nil
        previousLocation = nil
        nearbyCache = nil
        resetMotionTracking()
        paused = false
        latestVision = VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false)
        latestCamera = nil
        cameraAcceptedAt = nil
        snapshot.driverMode = driverMode
        snapshot.tripID = tripID
        snapshot.paused = false
        sensorsWanted = startSensors
        guard startSensors else { return }
        if allowsInDriveSound(driverMode) {
            speech.holdForTrip()
            speech.prepareHaptics()
            speechHeld = true
        }
        startSensorsIfNeeded()
        if driverMode == .adult {
            DriveLiveActivity.begin(speaks: true)
        } else {
            DriveLiveActivity.end()
        }
    }

    func endTrip() {
        setScreenAwake(false)
        RoadConditionStore.setWet(false)
        notices.reset()
        heldNotices = []
        let releaseSpeech = speechHeld
        speechHeld = false
        paused = false
        if releaseSpeech {
            speech.releaseAfterTrip()
        }
        DriveLiveActivity.end()
        locationManager.stopUpdatingLocation()
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        resetMotionTracking()
        idleMonitor.reset()
        idleState = .active
        matcher.end()
        studySession = nil
        tripID = nil
        latestVision = VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false)
        latestCamera = nil
        cameraAcceptedAt = nil
        snapshot.driverMode = nil
        snapshot.tripID = nil
        snapshot.paused = false
    }

    func pause() {
        paused = true
        idleMonitor.reset()
        idleState = .active
        notices.reset()
        heldNotices = []
        matcher.resetApproach()
        studySession?.resetApproach()
        nearbyCache = nil
        if speechHeld {
            speech.releaseAfterTrip()
            speechHeld = false
        }
        locationManager.stopUpdatingLocation()
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        resetMotionTracking()
        snapshot.paused = true
    }

    func resume(at date: Date = Date()) {
        guard matcher.driverMode != nil else { return }
        paused = false
        notices.reset(at: date, permissionAvailable: !sensorsWanted || preciseTripPermission)
        idleMonitor.reset()
        idleState = .active
        snapshot.paused = false
        guard sensorsWanted else { return }
        if matcher.driverMode.map(allowsInDriveSound) == true {
            speech.holdForTrip()
            speech.prepareHaptics()
            speechHeld = true
        }
        startSensorsIfNeeded()
    }

    func waitingStatus() -> String {
        locationBanner(
            authorization: locationManager.authorizationStatus,
            accuracy: locationManager.accuracyAuthorization
        )
    }

    func updateVision(_ caution: VisionCaution, camera: CameraEvidence?, acceptedAt: Date = Date()) {
        latestVision = caution
        latestCamera = camera
        cameraAcceptedAt = camera == nil ? nil : acceptedAt
    }

    @discardableResult
    func handle(
        fix: LocationFix,
        nearby explicit: [Curve]? = nil,
        braking: Bool = false,
        brakeDecel: Double? = nil,
        now: Date? = nil
    ) -> TripUpdate {
        let moment = now ?? Date()
        matcher.dashEnabled = dashEnabled
        matcher.uploadOptIn = uploadOptIn
        let nearby = explicit ?? nearbyCurves(for: fix)
        matcher.engineContext = engineContextOverride ?? EngineContext.current()
        matcher.sharpTurnEnabled = SharpTurnFlag.isEnabled()
        matcher.crossingGuardEnabled = CrossingGuard.isEnabled()
        var update = matcher.ingest(
            fix: fix,
            nearby: nearby,
            memoryForContext: { key in
                (try? self.passLog.memory(for: key)) ?? ApproachMemory(latePasses: 0, earlyPasses: 0)
            },
            curveMemory: { identifier in
                (try? self.passLog.curveMemory(for: identifier)) ?? ApproachMemory(latePasses: 0, earlyPasses: 0)
            },
            contextOnset: { key in
                (try? self.passLog.onset(forContext: key)) ?? .empty
            },
            curveOnset: { identifier in
                (try? self.passLog.onset(forCurve: identifier)) ?? .empty
            },
            onsetNet: {
                (try? self.passLog.onsetNet()) ?? OnsetNet.initial
            },
            vision: latestVision,
            camera: cameraForIngest(at: moment),
            braking: braking,
            brakeDecel: brakeDecel ?? lastDeceleration,
            personalization: personalizationEnabled ? PersonalizationInput(profile: profileCache) : nil,
            now: moment
        )
        if let studySession {
            update = studySession.process(update, fix: fix, at: moment)
        }
        noteIdle(fix, at: moment)
        if let tripID, matcher.driverMode != .passenger {
            // A muted study trip still logs its passes but teaches nothing, so the two arms are
            // compared against the same warnings.
            let learns = studySession?.assignment.condition != .warningsMuted
            for pass in update.completed {
                do {
                    try passLog.record(pass, tripID: tripID, learn: learns, personalize: personalizationEnabled)
                } catch {
                    debugLog("Pass log failed: \(error)")
                }
            }
            if learns, personalizationEnabled, !update.completed.isEmpty {
                profileCache = (try? passLog.profile()) ?? profileCache
            }
        }
        if !paused, matcher.driverMode != .passenger, update.prompt == .speak {
            speech.playCurveTap()
            if let line = update.spokenLine {
                UITestHook.spoken(line, update: update)
                try? speech.speakWarning(line)
            }
        }
        publish(update)
        deliverNotices(for: update, fix: fix, at: moment)
        let matched = update.gpsGood
            ? update.matchedCurveID.flatMap { id in nearby.first { $0.id == id } }
            : nil
        onHandled?(update, matched)
        return update
    }

    /// Tells the driver when GPS or road data coverage goes away or comes back. A notice adds a cue
    /// and never changes a warning. One that would land on top of a curve warning waits for the next fix.
    private func deliverNotices(for update: TripUpdate, fix: LocationFix, at moment: Date) {
        guard tripID != nil, !paused else { return }
        let signalGood = update.gpsGood || update.gpsStatus == "Standing still"
        var fired = notices.noteFix(good: signalGood, usable: update.gpsGood, at: moment)
        if update.gpsGood, let region = noticeCoverage,
           lastCoverageCheck.map({ moment.timeIntervalSince($0) >= 2 }) ?? true,
           let latitude = update.latitude, let longitude = update.longitude {
            lastCoverageCheck = moment
            let margin = notices.availability() == .outsideCoverage ? 0 : CoverageRegion.outsideMarginMeters
            fired += notices.noteCoverage(
                inside: region.covers(latitude: latitude, longitude: longitude, marginMeters: margin),
                at: moment
            )
        }
        deliver(fired, curveWarningPlaying: update.prompt == .speak)
    }

    /// Called once a second while a trip runs, so a signal that goes silent is still noticed.
    func tickNotices(at moment: Date = Date()) {
        guard tripID != nil, !paused else { return }
        deliver(notices.tick(at: moment), curveWarningPlaying: false)
    }

    var warningAvailability: WarningAvailability { notices.availability() }

    func noticeLine(at moment: Date = Date()) -> String? { notices.screenLine(at: moment) }

    private func deliver(_ fresh: [DriveNotice], curveWarningPlaying: Bool) {
        heldNotices += fresh
        guard !curveWarningPlaying else { return }
        let due = heldNotices
        heldNotices = []
        let sounds = matcher.driverMode.map(allowsInDriveSound) == true
        for notice in due {
            onNotice?(notice)
            guard sounds else { continue }
            speech.playCurveTap()
            if let line = notice.spokenLine {
                UITestHook.notice(line)
                try? speech.speakWarning(line)
            }
        }
    }

    /// Looks up a wider circle once, then reuses it while the phone stays within the margin.
    /// Every fix still keeps only the curves inside the search radius, as before.
    private func nearbyCurves(for fix: LocationFix) -> [Curve] {
        let margin = Self.nearbyCacheMarginMeters
        if let cache = nearbyCache,
           Geo.distanceMeters(
               fromLat: cache.latitude, fromLon: cache.longitude,
               toLat: fix.latitude, toLon: fix.longitude
           ) <= margin {
            return withinSearchRadius(cache.curves, of: fix)
        }
        let wide = store.curves(
            nearLatitude: fix.latitude,
            longitude: fix.longitude,
            radiusMeters: DriveRules.searchRadiusMeters + margin
        )
        nearbyCache = (fix.latitude, fix.longitude, wide)
        return withinSearchRadius(wide, of: fix)
    }

    private func withinSearchRadius(_ curves: [Curve], of fix: LocationFix) -> [Curve] {
        curves.filter {
            Geo.distanceToCurve(latitude: fix.latitude, longitude: fix.longitude, curve: $0)
                <= DriveRules.searchRadiusMeters
        }
    }

    private func cameraForIngest(at moment: Date) -> CameraEvidence? {
        guard let latestCamera, let cameraAcceptedAt else { return nil }
        return CameraEvidence(
            label: latestCamera.label,
            confidence: latestCamera.confidence,
            age: max(0, moment.timeIntervalSince(cameraAcceptedAt)),
            onMatchedRoadROI: latestCamera.onMatchedRoadROI,
            persistent: latestCamera.persistent
        )
    }

    /// Forgets what personalization learned about this driver. Trips and the base timing memory stay.
    func resetPersonalization() throws {
        try passLog.resetProfile()
        profileCache = .empty
    }

    /// Deletes trips, passes, and timing memory. The curve table stays. Sensors stop.
    func deletePassHistory() throws {
        try passLog.deleteAll()
        profileCache = .empty
        try studyStore?.deleteAll()
        studySettings.withdraw()
        endTrip()
        uploadOptIn = false
    }

    /// One line for the parked screen. Empty until a road on this iPhone has earned an earlier prompt.
    func timingNote() -> String {
        let roads = (try? passLog.curvesWithEarlierPrompt()) ?? 0
        guard roads > 0 else { return "" }
        return String(localized: "Warnings come earlier on \(roads) roads where you tend to brake late.")
    }

    /// Reads this trip's rows before the caller clears the trip id.
    func debrief(curves: any CurveStore) throws -> TripScreenDebrief {
        guard let tripID else { return TripScreenDebrief() }
        return try LiveTripDebrief.make(tripID: tripID, log: passLog, curves: curves)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard tripID != nil, !paused, !sensorsWanted || preciseTripPermission,
              let location = locations.last else { return }
        if let previous = previousLocation,
           location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 50,
           previous.horizontalAccuracy >= 0, previous.horizontalAccuracy <= 50 {
            let elapsed = location.timestamp.timeIntervalSince(previous.timestamp)
            let moved = location.distance(from: previous)
            if matcher.driverMode != .passenger,
               TreadStore.countsTowardReview(meters: moved, speedMps: location.speed, elapsed: elapsed) {
                TreadStore.addMeters(moved)
            }
        }
        previousLocation = location
        let fix = UITestHook.completed(LocationFix(location))
        let braking = detectBraking(fix)
        handle(fix: fix, braking: braking, now: Date())
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard tripID != nil, !paused else { return }
        beginPreciseBackgroundUpdates()
        notices.setLocationPermission(available: !sensorsWanted || preciseTripPermission, at: Date())
        if sensorsWanted, !preciseTripPermission {
            heldNotices = []
        }
        onLocationAuthorization?()
    }

    /// A cached location must not reactivate warnings after permission is withdrawn.
    private var preciseTripPermission: Bool {
        tripLocationPermission(
            authorization: locationManager.authorizationStatus,
            accuracy: locationManager.accuracyAuthorization
        )
    }

    deinit {
        locationManager.stopUpdatingLocation()
        motionManager.stopDeviceMotionUpdates()
        setScreenAwake(false)
    }

    /// Driver trips stay awake through pause. Audio-only teen trips allow the screen to sleep.
    private func setScreenAwake(_ awake: Bool) {
        let apply = { UIApplication.shared.isIdleTimerDisabled = awake }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    private func startSensorsIfNeeded() {
        beginPreciseBackgroundUpdates()
        startMotion()
    }

    /// Best-for-navigation accuracy, Precise Location, and location updates that continue with Maps in front.
    /// When In Use is enough: a trip always starts in the foreground, and background updates that begin
    /// there keep running, with the location indicator showing. RydAR never asks for Always.
    private func configurePreciseLocation() {
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
    }

    private func beginPreciseBackgroundUpdates() {
        configurePreciseLocation()
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            return
        default:
            break
        }
        if locationManager.accuracyAuthorization == .reducedAccuracy,
           !UserDefaults.standard.bool(forKey: askedPreciseKey) {
            UserDefaults.standard.set(true, forKey: askedPreciseKey)
            locationManager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: precisePurposeKey)
        }
        if locationManager.authorizationStatus == .authorizedAlways
            || locationManager.authorizationStatus == .authorizedWhenInUse {
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.showsBackgroundLocationIndicator = true
        }
        locationManager.startUpdatingLocation()
    }

    /// A long stop saves power: the screen may sleep and the motion sensor stops. Location and
    /// matching keep running at full rate, so the first fix after pulling away is handled as it always was.
    /// Movement puts both back.
    private func noteIdle(_ fix: LocationFix, at moment: Date) {
        guard tripID != nil, !paused else { return }
        let still = (isStationaryFix(fix, now: moment) && fix.speedMps < DriveRules.movingSpeedMps)
            || gpsIsGood(fix, now: moment)
        let previous = idleMonitor.state
        let next = idleMonitor.note(
            speedMps: fix.speedMps, stationary: still, latitude: fix.latitude, longitude: fix.longitude, at: moment
        )
        idleState = next
        guard next != previous else { return }
        if previous == .active {
            if sensorsWanted, motionManager.isDeviceMotionActive { motionManager.stopDeviceMotionUpdates() }
            resetMotionTracking()
            setScreenAwake(false)
        } else if next == .active {
            if sensorsWanted { startMotion() }
            setScreenAwake(matcher.driverMode != .under18)
        }
        onIdleChange?(next)
    }

    private func startMotion() {
        guard motionManager.isDeviceMotionAvailable, !motionManager.isDeviceMotionActive else { return }
        motionManager.deviceMotionUpdateInterval = MotionSampling.intervalSeconds
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: motionQueue) { [weak self] motion, _ in
            guard let motion else { return }
            let horizontal = hypot(motion.userAcceleration.x, motion.userAcceleration.y)
            self?.noteHorizontalG(horizontal)
        }
    }

    private func noteHorizontalG(_ value: Double) {
        motionLock.lock()
        defer { motionLock.unlock() }
        horizontalGs.append(value)
        if horizontalGs.count > MotionSampling.windowCapacity {
            horizontalGs.removeFirst()
        }
    }

    private func meanHorizontalG() -> Double {
        motionLock.lock()
        defer { motionLock.unlock() }
        guard !horizontalGs.isEmpty else { return 0 }
        return horizontalGs.reduce(0, +) / Double(horizontalGs.count)
    }

    private func resetMotionTracking() {
        lastSpeedSample = nil
        motionLock.lock()
        horizontalGs.removeAll()
        motionLock.unlock()
    }

    func detectBraking(_ fix: LocationFix) -> Bool {
        defer { lastSpeedSample = (fix.speedMps, max(0, fix.speedAccuracyMps), fix.timestamp) }
        lastDeceleration = 0
        guard fix.speedMps >= 0, let previous = lastSpeedSample, previous.speed >= 0 else { return false }
        let dt = fix.timestamp.timeIntervalSince(previous.time)
        guard dt > 0.2, dt < 5 else { return false }
        let drop = previous.speed - fix.speedMps
        let deceleration = drop / dt
        lastDeceleration = max(0, deceleration)
        let meanG = meanHorizontalG()
        if meanG >= DriveRules.brakingGs && deceleration >= DriveRules.brakingDeceleration {
            return true
        }
        let noise = previous.accuracy + max(0, fix.speedAccuracyMps)
        if !motionManager.isDeviceMotionActive && drop > noise && deceleration >= DriveRules.gpsOnlyDeceleration {
            return true
        }
        return false
    }

    private func publish(_ update: TripUpdate) {
        snapshot = DriveSnapshot(
            driverMode: matcher.driverMode,
            tripID: tripID,
            paused: paused,
            nextCurveMeters: update.distanceMeters,
            surface: update.surface,
            surfaceUI: update.surfaceUI,
            cameraAllowed: update.gate.allowsCamera,
            uploadAllowed: update.gate.allowsUpload,
            matchedCurveID: update.matchedCurveID,
            lookAheadMeters: update.lookAheadMeters,
            lastPrompt: update.prompt ?? snapshot.lastPrompt,
            spokenLine: update.spokenLine ?? snapshot.spokenLine
        )
    }
}
