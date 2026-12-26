import CoreLocation
import AVFoundation
import CoreLocation
import UIKit
import XCTest
@testable import RydAR

final class TripEngineTests: XCTestCase {
    private let baseLat = 36.0
    private let baseLon = -94.0

    func testABackgroundAlertUsesVibrationAndAnOnScreenAlertUsesTheTapticEngine() {
        XCTAssertEqual(hapticRoute(appIsActive: true, hardwareSupportsHaptics: true), .taptic)
        XCTAssertEqual(hapticRoute(appIsActive: false, hardwareSupportsHaptics: true), .vibration)
        XCTAssertEqual(hapticRoute(appIsActive: true, hardwareSupportsHaptics: false), .vibration)
    }

    func testAParkedFixIsStandingStillRatherThanMissing() {
        let now = Date()
        let still = LocationFix(
            latitude: baseLat, longitude: baseLon, speedMps: -1, speedAccuracyMps: -1,
            courseDegrees: -1, horizontalAccuracyMeters: 5, timestamp: now
        )
        let lost = LocationFix(
            latitude: baseLat, longitude: baseLon, speedMps: -1, speedAccuracyMps: -1,
            courseDegrees: -1, horizontalAccuracyMeters: -1, timestamp: now
        )
        let ready = LocationFix(
            latitude: baseLat, longitude: baseLon, speedMps: 12, speedAccuracyMps: 1,
            courseDegrees: 90, horizontalAccuracyMeters: 8, timestamp: now
        )
        XCTAssertEqual(gpsStatusText(for: still, now: now), "Standing still")
        XCTAssertNil(displayedSpeedMPH(for: still, now: now), "a negative speed sentinel is not zero")
        var stopped = still
        stopped.speedMps = 0
        stopped.speedAccuracyMps = 0.5
        XCTAssertEqual(displayedSpeedMPH(for: stopped, now: now), 0)
        stopped.speedAccuracyMps = -1
        XCTAssertNil(displayedSpeedMPH(for: stopped, now: now))
        XCTAssertEqual(readableCoordinate(still)?.latitude, baseLat)
        XCTAssertEqual(readableCoordinate(still)?.longitude, baseLon)
        XCTAssertFalse(gpsIsGood(still, now: now))
        XCTAssertEqual(gpsStatusText(for: lost, now: now), "Waiting for location")
        XCTAssertNil(displayedSpeedMPH(for: lost, now: now))
        XCTAssertNil(readableCoordinate(lost))
        XCTAssertEqual(gpsStatusText(for: ready, now: now), "GPS ready")
        let coarse = LocationFix(
            latitude: baseLat, longitude: baseLon, speedMps: 12, speedAccuracyMps: 1,
            courseDegrees: 90, horizontalAccuracyMeters: 120, timestamp: now
        )
        XCTAssertEqual(gpsStatusText(for: coarse, now: now), "Location isn't precise enough")
        XCTAssertFalse(gpsIsGood(coarse, now: now))
        let noCourse = LocationFix(
            latitude: baseLat, longitude: baseLon, speedMps: 12, speedAccuracyMps: 1,
            courseDegrees: -1, horizontalAccuracyMeters: 8, timestamp: now
        )
        XCTAssertEqual(gpsStatusText(for: noCourse, now: now), "Direction unknown")
        XCTAssertEqual(displayedSpeedMPH(for: noCourse, now: now) ?? -1, 12 * 2.23694, accuracy: 0.01)
        XCTAssertEqual(locationBanner(authorization: .denied, accuracy: .fullAccuracy), "Location is off")
        XCTAssertEqual(locationBanner(authorization: .restricted, accuracy: .fullAccuracy), "Location is off")
        XCTAssertEqual(locationBanner(authorization: .authorizedWhenInUse, accuracy: .reducedAccuracy), "Precise location is off")
        XCTAssertEqual(locationBanner(authorization: .authorizedAlways, accuracy: .fullAccuracy), "Waiting for location")
    }

    func testInvalidCoordinatesCannotSignalReadyOrStandingStill() throws {
        let now = date(hour: 14)
        let store = EmptyCurveStore()
        let engine = try makeHarness(store: store).engine
        try engine.beginTrip(driverMode: .adult, at: now, startSensors: false)
        defer { engine.endTrip() }
        for (latitude, longitude) in [(Double.nan, baseLon), (91, baseLon), (baseLat, -181), (baseLat, .infinity)] {
            var sample = fix(at: now)
            sample.latitude = latitude
            sample.longitude = longitude
            let update = engine.handle(fix: sample, now: now)
            XCTAssertFalse(update.gpsGood)
            XCTAssertEqual(update.gpsStatus, "Waiting for location")
            sample.speedMps = -1
            sample.courseDegrees = -1
            XCTAssertEqual(gpsStatusText(for: sample, now: now), "Waiting for location")
        }
        XCTAssertEqual(store.lookups, 0)
        XCTAssertTrue(engine.handle(fix: fix(at: now), now: now).gpsGood)
        XCTAssertEqual(store.lookups, 1)
    }

    func testInvalidMotionCannotSupplySpeedOrTriggerBrakingOnRecovery() throws {
        var now = date(hour: 14)
        let engine = try makeHarness().engine
        for (speed, accuracy) in [(Double.infinity, 0.5), (20, .infinity), (20, .nan), (20, -1)] {
            let sample = fix(speed: speed, speedAccuracy: accuracy, at: now)
            XCTAssertFalse(gpsIsGood(sample, now: now))
            XCTAssertNil(displayedSpeedMPH(for: sample, now: now))
            XCTAssertFalse(engine.detectBraking(sample))
            XCTAssertFalse(engine.detectBraking(fix(speed: 10, at: now.addingTimeInterval(1))))
            XCTAssertEqual(engine.lastDeceleration, 0)
            now.addTimeInterval(2)
        }
        XCTAssertTrue(engine.detectBraking(fix(speed: 5, at: now)))
    }

    func testAStopShowsThePlaceOnceAndZeroMph() {
        let now = Date()
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let still = LocationFix(
            latitude: baseLat, longitude: baseLon, speedMps: 0, speedAccuracyMps: 0.5,
            courseDegrees: -1, horizontalAccuracyMeters: 5, timestamp: now
        )
        let update = matcher.ingest(fix: still, nearby: [], now: now)
        XCTAssertEqual(update.gpsStatus, "Standing still")
        XCTAssertEqual(update.measuredSpeedMPH, 0)
        XCTAssertEqual(update.latitude, baseLat)
        XCTAssertEqual(update.longitude, baseLon)

        let previousUnits = UserDefaults.standard.string(forKey: UnitSystem.key)
        UserDefaults.standard.set(UnitSystem.imperial.rawValue, forKey: UnitSystem.key)
        defer {
            if let previousUnits {
                UserDefaults.standard.set(previousUnits, forKey: UnitSystem.key)
            } else {
                UserDefaults.standard.removeObject(forKey: UnitSystem.key)
            }
        }
        XCTAssertEqual(speedText(mph: 0), "0 mph")

        let coordinate = coordinateText(latitude: baseLat, longitude: baseLon)
        XCTAssertEqual(coordinate, "36.0000° N, 94.0000° W")
        let parked = driveReadout(
            hasCurve: false, roadName: nil, gpsStatus: update.gpsStatus,
            measuredSpeedMPH: update.measuredSpeedMPH,
            placeTitle: coordinate, placeDetail: coordinate
        )
        XCTAssertEqual(parked.headline, coordinate)
        XCTAssertNil(parked.locationPin)
        XCTAssertEqual(parked.speedMPH, 0)

        let store = riderPlace(
            from: PlaceParts(name: "Walmart Supercenter", thoroughfare: "N Walton Blvd", locality: "Bentonville", administrativeArea: "AR"),
            latitude: baseLat, longitude: baseLon
        )
        XCTAssertEqual(store.title, "Walmart Supercenter")
        XCTAssertEqual(store.detail, "N Walton Blvd, Bentonville, AR")
        let atStore = driveReadout(
            hasCurve: false, roadName: nil, gpsStatus: "Standing still",
            measuredSpeedMPH: 0, placeTitle: store.title, placeDetail: store.detail
        )
        XCTAssertEqual(atStore.headline, "Walmart Supercenter")
        XCTAssertEqual(atStore.locationPin, "N Walton Blvd, Bentonville, AR")
        XCTAssertFalse(atStore.headline.contains("Standing still"))
        XCTAssertFalse(atStore.locationPin?.contains("Standing still") ?? false)

        let street = riderPlace(
            from: PlaceParts(name: "SE 14th St", thoroughfare: "SE 14th St", locality: "Bentonville", administrativeArea: "AR"),
            latitude: baseLat, longitude: baseLon
        )
        XCTAssertEqual(street.title, "SE 14th St")
        XCTAssertEqual(street.detail, "Bentonville, AR")

        let town = riderPlace(
            from: PlaceParts(name: "Bentonville", locality: "Bentonville", administrativeArea: "AR"),
            latitude: baseLat, longitude: baseLon
        )
        XCTAssertEqual(town.title, "Bentonville, AR")
        XCTAssertEqual(town.detail, coordinate)

        let moving = driveReadout(
            hasCurve: false, roadName: nil, gpsStatus: "GPS ready",
            measuredSpeedMPH: 30, placeTitle: street.title, placeDetail: street.detail
        )
        XCTAssertEqual(moving.headline, "No curve ahead")
        XCTAssertEqual(moving.locationPin, "GPS ready")
        XCTAssertEqual(moving.speedMPH, 30)

        XCTAssertEqual(RydarShape.nestedRadius, RydarShape.glassRadius - RydarShape.glassInset)
        XCTAssertGreaterThanOrEqual(RydarShape.nestedRadius, 20)
        XCTAssertGreaterThanOrEqual(RydarShape.glassRadius, 26)
    }

    func testAFailedPlaceLookupWaitsUntilTheRiderMoves() {
        let geocoder = ScriptedPlaceGeocoder()
        let lookup = RiderPlaceLookup(geocoder: geocoder)
        XCTAssertEqual(
            lookup.immediate(latitude: baseLat, longitude: baseLon).title,
            coordinateText(latitude: baseLat, longitude: baseLon)
        )
        lookup.resolve(latitude: baseLat, longitude: baseLon) {}
        XCTAssertEqual(geocoder.requests, 1)
        lookup.resolve(latitude: baseLat, longitude: baseLon) {}
        XCTAssertEqual(geocoder.requests, 1)
        lookup.resolve(latitude: baseLat + 0.01, longitude: baseLon) {}
        XCTAssertEqual(geocoder.requests, 2)
    }

    func testSpeechSessionUsesTheVoicePrompt() {
        XCTAssertEqual(SpeechPrompt.category, .playback)
        XCTAssertEqual(SpeechPrompt.mode, .voicePrompt)
        XCTAssertTrue(SpeechPrompt.options.contains(.duckOthers))
        XCTAssertTrue(SpeechPrompt.options.contains(.interruptSpokenAudioAndMixWithOthers))
        XCTAssertEqual(SpeechPrompt.speechRate, AVSpeechUtteranceDefaultSpeechRate, accuracy: 0.0001)
        XCTAssertGreaterThan(CurveHapticTiming.speechAfterTaps, CurveHapticTiming.tapticGap)
        XCTAssertGreaterThan(CurveHapticTiming.speechAfterVibration, CurveHapticTiming.vibrationGap)
        XCTAssertEqual(
            CurveHapticTiming.speechDelay(appIsActive: true, hardwareSupportsHaptics: true),
            CurveHapticTiming.speechAfterTaps,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            CurveHapticTiming.speechDelay(appIsActive: false, hardwareSupportsHaptics: true),
            CurveHapticTiming.speechAfterVibration,
            accuracy: 0.0001
        )
        XCTAssertEqual(SpeechVoicePicker.rank(.premium), 3)
        XCTAssertGreaterThan(SpeechVoicePicker.rank(.premium), SpeechVoicePicker.rank(.enhanced))
        XCTAssertGreaterThan(SpeechVoicePicker.rank(.enhanced), SpeechVoicePicker.rank(.default))
    }

    func testVoicePickerPrefersANaturalEnglishVoiceOverTheCompactDefault() {
        struct Sample {
            var quality: AVSpeechSynthesisVoiceQuality
            var language: String
            var identifier: String = ""
            var novelty: Bool = false
        }
        let voices = [
            Sample(quality: .default, language: "en-US", identifier: "com.apple.voice.compact.en-US.Samantha"),
            Sample(quality: .enhanced, language: "en-GB", identifier: "com.apple.voice.enhanced.en-GB.Daniel"),
            Sample(quality: .premium, language: "fr-FR", identifier: "com.apple.voice.premium.fr-FR.Thomas"),
            Sample(quality: .premium, language: "en-US", identifier: "com.apple.eloquence.en-US.Flo", novelty: true),
        ]
        let natural = SpeechVoicePicker.best(
            from: voices,
            languageCode: "en-US",
            quality: \.quality,
            language: \.language,
            identifier: \.identifier,
            novelty: \.novelty
        )
        XCTAssertEqual(natural?.language, "en-GB")
        XCTAssertEqual(SpeechVoicePicker.rank(natural?.quality ?? .default), SpeechVoicePicker.rank(.enhanced))
        let withAva = voices + [
            Sample(quality: .premium, language: "en-US", identifier: "com.apple.voice.premium.en-US.Ava"),
            Sample(quality: .premium, language: "en-GB", identifier: "com.apple.voice.premium.en-GB.Serena"),
        ]
        let ava = SpeechVoicePicker.best(
            from: withAva,
            languageCode: "en-US",
            quality: \.quality,
            language: \.language,
            identifier: \.identifier,
            novelty: \.novelty
        )
        XCTAssertEqual(ava?.identifier, "com.apple.voice.premium.en-US.Ava")
        let french = SpeechVoicePicker.best(
            from: voices,
            languageCode: "fr-FR",
            quality: \.quality,
            language: \.language,
            identifier: \.identifier,
            novelty: \.novelty
        )
        XCTAssertEqual(french?.language, "fr-FR")
        XCTAssertEqual(SpeechVoicePicker.rank(french?.quality ?? .default), SpeechVoicePicker.rank(.premium))
    }

    func testNothingIsPreselectedAndLocationDoesNotPause() throws {
        let harness = try makeHarness()
        XCTAssertNil(harness.engine.snapshot.driverMode)
        XCTAssertFalse(harness.engine.locationManager.pausesLocationUpdatesAutomatically)
        XCTAssertEqual(harness.engine.locationManager.desiredAccuracy, kCLLocationAccuracyBestForNavigation)
        XCTAssertEqual(harness.engine.locationManager.distanceFilter, kCLDistanceFilterNone)
        XCTAssertEqual(harness.engine.locationManager.activityType, .automotiveNavigation)
        XCTAssertEqual(harness.engine.motionManager.deviceMotionUpdateInterval, MotionSampling.intervalSeconds, accuracy: 0.0001)
        XCTAssertFalse(harness.engine.motionManager.isDeviceMotionActive)
        let update = harness.engine.handle(fix: fix(at: date(hour: 14)), nearby: [line(id: "c", north: 80)], now: date(hour: 14))
        XCTAssertNil(update.prompt)
        XCTAssertFalse(update.gate.allowsSound)
        XCTAssertTrue(harness.speech.spoken.isEmpty)
    }

    func testAdultSpeaksTheContractLineOnceAfterThreeFixes() throws {
        let harness = try makeHarness()
        try harness.engine.beginTrip(driverMode: .adult, at: date(hour: 14), startSensors: false)
        var last = TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: .adult, speedMps: 20, dashEnabled: false, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
        for index in 0..<4 {
            let moment = date(hour: 14).addingTimeInterval(Double(index))
            last = harness.engine.handle(
                fix: fix(speed: 20, at: moment),
                nearby: [line(id: "c", north: 80)],
                now: moment
            )
            if index < 2 {
                XCTAssertNil(last.prompt)
            }
        }
        XCTAssertEqual(last.prompt, nil)
        XCTAssertEqual(harness.speech.spoken, [advisoryLine()])
        XCTAssertEqual(harness.speech.taps, 1)
        XCTAssertGreaterThanOrEqual(last.matchStreak, 3)
    }

    func testTeenSpeaksAndTapsWithoutACamera() throws {
        let harness = try makeHarness()
        harness.engine.dashEnabled = true
        harness.engine.uploadOptIn = true
        try harness.engine.beginTrip(driverMode: .under18, at: date(hour: 14), startSensors: false)
        let moment = date(hour: 14)
        var update = TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: nil, speedMps: 0, dashEnabled: false, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
        for index in 0..<3 {
            let when = moment.addingTimeInterval(Double(index))
            update = harness.engine.handle(
                fix: fix(speed: 15, at: when),
                nearby: [line(id: "c", north: 80)],
                now: when
            )
        }
        XCTAssertEqual(update.prompt, .speak)
        XCTAssertTrue(update.gate.allowsSound)
        XCTAssertFalse(update.gate.allowsCamera)
        XCTAssertFalse(update.gate.allowsUpload, "teen trips never upload")
        XCTAssertEqual(harness.speech.spoken, [advisoryLine()])
        XCTAssertEqual(harness.speech.taps, 1)
        XCTAssertEqual(harness.speech.holds, 0)

        let parked = harness.engine.handle(fix: fix(speed: 0, at: moment), nearby: [], now: moment)
        XCTAssertTrue(parked.gate.allowsSound)
        XCTAssertNil(parked.prompt)
        XCTAssertFalse(parked.gate.allowsCamera)
        XCTAssertFalse(parked.gate.allowsUpload)
    }

    func testBothDriverModesHoldAudioAndReleaseItOnPauseAndEnd() throws {
        for mode in [DriverMode.under18, .adult] {
            let harness = try makeHarness()
            let start = date(hour: 14)
            try harness.engine.beginTrip(driverMode: mode, at: start, startSensors: true)
            XCTAssertEqual(harness.speech.holds, 1)
            harness.engine.pause()
            XCTAssertEqual(harness.speech.releases, 1)
            harness.engine.resume()
            XCTAssertEqual(harness.speech.holds, 2)
            harness.engine.endTrip()
            XCTAssertEqual(harness.speech.releases, 2)
        }
    }

    func testGpsNoiseAndANewTripDoNotCountAsBraking() throws {
        let harness = try makeHarness()
        let start = date(hour: 14)
        XCTAssertFalse(harness.engine.detectBraking(fix(speed: 20, speedAccuracy: 0.4, at: start)))
        XCTAssertFalse(harness.engine.detectBraking(fix(speed: 19.5, speedAccuracy: 0.4, at: start.addingTimeInterval(0.3))))
        try harness.engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
        XCTAssertFalse(harness.engine.detectBraking(fix(speed: 20, speedAccuracy: 0.2, at: start)))
        XCTAssertTrue(harness.engine.detectBraking(fix(speed: 15, speedAccuracy: 0.2, at: start.addingTimeInterval(1))))
        harness.engine.endTrip()
        try harness.engine.beginTrip(driverMode: .adult, at: start.addingTimeInterval(1), startSensors: false)
        XCTAssertFalse(harness.engine.detectBraking(fix(speed: 5, speedAccuracy: 0, at: start.addingTimeInterval(1.4))))
    }

    func testABrakeOutsideTheWarningWindowDoesNotSetOnset() throws {
        let harness = try makeHarness()
        let start = date(hour: 14)
        try harness.engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
        let curve = line(id: "bend", north: 400, length: 40)
        var completed = 0
        var north = 0.0
        for index in 0..<40 {
            let when = start.addingTimeInterval(Double(index))
            let update = harness.engine.handle(
                fix: fix(north: north, speed: 20, speedAccuracy: 0, at: when),
                nearby: [curve],
                braking: (400 - north) > baseLookAheadMeters(speedMps: 20) + 5,
                now: when
            )
            completed += update.completed.count
            north += 20
            if completed > 0 { break }
        }
        XCTAssertEqual(completed, 1)
        let tripID = try XCTUnwrap(harness.engine.snapshot.tripID)
        let rows = try harness.log.passes(forTrip: tripID)
        XCTAssertEqual(rows.count, 1)
        XCTAssertNil(rows[0].pass.brakingDistanceMeters)
        XCTAssertEqual(try harness.log.onset(forCurve: "bend").count, 0)
    }

    func testAStaleLiveActivityTokenDoesNotStartOrStopTheNextTrip() {
        var session = ActivitySession()
        let first = session.begin()
        XCTAssertTrue(session.shouldStart(first))
        let ended = session.end()
        XCTAssertFalse(session.shouldStart(first))
        XCTAssertTrue(session.shouldStop(ended))
        let second = session.begin()
        XCTAssertFalse(session.shouldStop(ended))
        XCTAssertTrue(session.shouldStart(second))
        XCTAssertTrue(session.active)
    }

    func testLookAheadFollowsMemoryAndNeverShrinks() {
        let calm = ApproachMemory(latePasses: 0, earlyPasses: 0)
        let one = ApproachMemory(latePasses: 1, earlyPasses: 0)
        let three = ApproachMemory(latePasses: 3, earlyPasses: 0)
        let quiet = VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false)
        let water = VisionCaution(standingWaterOrSnow: true, severeUnevenOnPaved: false)
        let curve = line(id: "far", north: baseLookAheadMeters(speedMps: 15) + 25)
        let moment = date(hour: 14)

        let baseline = run(mode: .adult, speed: 15, curve: curve, memory: calm, vision: quiet, at: moment)
        XCTAssertNil(baseline.prompt)
        XCTAssertEqual(baseline.lookAheadMeters ?? 0, baseLookAheadMeters(speedMps: 15), accuracy: 0.01)

        let single = run(mode: .adult, speed: 15, curve: curve, memory: one, vision: quiet, at: moment)
        XCTAssertNil(single.prompt)
        XCTAssertEqual(single.lookAheadMeters ?? 0, baseLookAheadMeters(speedMps: 15), accuracy: 0.01)

        let learned = run(mode: .adult, speed: 15, curve: curve, memory: three, vision: quiet, at: moment)
        let expected = lookAheadMeters(speedMps: 15, memory: three, vision: quiet)
        XCTAssertEqual(learned.prompt, .speak)
        XCTAssertEqual(learned.spokenLine, advisoryLine())
        XCTAssertEqual(learned.lookAheadMeters ?? 0, expected, accuracy: 0.01)
        XCTAssertGreaterThan(expected, baseLookAheadMeters(speedMps: 15))

        let camera = run(mode: .adult, speed: 15, curve: curve, memory: calm, vision: water, dash: true, at: moment)
        XCTAssertEqual(camera.prompt, .speak)
        XCTAssertEqual(
            camera.lookAheadMeters ?? 0,
            lookAheadMeters(speedMps: 15, memory: calm, vision: water),
            accuracy: 0.01
        )

        let teen = run(mode: .under18, speed: 15, curve: curve, memory: calm, vision: water, dash: true, at: moment)
        XCTAssertNil(teen.prompt)
        XCTAssertEqual(teen.lookAheadMeters ?? 0, baseLookAheadMeters(speedMps: 15), accuracy: 0.01)
        XCTAssertFalse(teen.gate.allowsCamera)
    }

    func testGatesSkipBadRowsAndJunctions() {
        let moment = date(hour: 14)
        XCTAssertEqual(run(mode: .adult, speed: 20, curve: line(id: "ok", north: 80, roadClass: "State"), at: moment).prompt, .speak)
        XCTAssertNil(run(mode: .adult, speed: 20, curve: line(id: "flags", north: 80, flags: "sparse_vertices_gt25m"), at: moment).prompt)
        XCTAssertNil(run(mode: .adult, speed: 20, curve: line(id: "private", north: 80, roadClass: "Private"), at: moment).prompt)
        XCTAssertNil(run(mode: .adult, speed: 20, curve: line(id: "ramp", north: 80, roadDesign: "At-Grade Ramp"), at: moment).prompt)
        XCTAssertNil(run(mode: .adult, speed: 20, curve: line(id: "loop", north: 80, closedLoop: true), at: moment).prompt)
        XCTAssertNil(run(mode: .adult, speed: 20, curve: line(id: "hairpin", north: 80, radius: 40), at: moment).prompt)
        XCTAssertNil(run(mode: .adult, speed: 8, curve: line(id: "under", north: 80), at: moment).prompt)
        XCTAssertEqual(run(mode: .adult, speed: 10, curve: line(id: "over", north: 80), at: moment).prompt, .speak)

        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let pair = [
            line(id: "left", north: 80, east: 0),
            line(id: "right", north: 80, east: 12, roadName: "Side St"),
        ]
        var ambiguous = TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: nil, speedMps: 0, dashEnabled: false, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
        for index in 0..<3 {
            ambiguous = matcher.ingest(fix: fix(speed: 20, at: moment.addingTimeInterval(Double(index))), nearby: pair)
        }
        XCTAssertTrue(ambiguous.junctionAmbiguous)
        XCTAssertNil(ambiguous.prompt)
        XCTAssertNil(ambiguous.spokenLine)

        matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        var offCourse = ambiguous
        for index in 0..<3 {
            offCourse = matcher.ingest(
                fix: fix(speed: 20, course: 80, at: moment.addingTimeInterval(Double(index))),
                nearby: [line(id: "north", north: 80)]
            )
        }
        XCTAssertNil(offCourse.prompt)
        XCTAssertLessThan(offCourse.matchConfidence, 0.9)
    }

    func testTheNextCurveIsNotHeldBackByThePreviousPrompt() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        var first: TripUpdate?
        for index in 0..<3 {
            let update = matcher.ingest(
                fix: fix(speed: 20, at: start.addingTimeInterval(Double(index))),
                nearby: [line(id: "a", north: 80)]
            )
            if index == 2 { first = update }
        }
        XCTAssertEqual(first?.prompt, .speak)
        XCTAssertEqual(first?.spokenLine, advisoryLine())

        _ = matcher.ingest(fix: fix(speed: 20, at: start.addingTimeInterval(3)), nearby: [])
        let next = matcher.ingest(
            fix: fix(speed: 20, at: start.addingTimeInterval(4)),
            nearby: [line(id: "b", north: 80)]
        )
        XCTAssertEqual(next.matchedCurveID, "b")
        XCTAssertEqual(next.prompt, .speak)
        XCTAssertEqual(next.spokenLine, advisoryLine())

        matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        _ = matcher.ingest(fix: fix(speed: 20, at: start), nearby: [line(id: "c", north: 80)])
        _ = matcher.ingest(fix: fix(speed: 20, at: start.addingTimeInterval(1)), nearby: [line(id: "c", north: 80)])
        let reset = matcher.ingest(fix: fix(speed: 20, at: start.addingTimeInterval(30)), nearby: [line(id: "c", north: 80)])
        XCTAssertEqual(reset.matchStreak, 1)
        XCTAssertNil(reset.prompt)
    }

    func testUnderTheRangeStaysQuietAndOverTheRangeSpeaks() {
        let moment = date(hour: 14)
        let quiet = run(mode: .adult, speed: 8, curve: line(id: "known", north: 80), at: moment)
        XCTAssertNil(quiet.prompt)
        let still = run(mode: .adult, speed: 12, curve: line(id: "known", north: 80), at: moment)
        XCTAssertEqual(still.prompt, .speak)
        XCTAssertEqual(still.spokenLine, advisoryLine())
    }

    func testLoggedMemoryLengthensTheNextApproach() throws {
        let harness = try makeHarness()
        let moment = date(hour: 14)
        let key = approachContextKey(surface: .paved, radiusFeet: 200, hour: 14)
        let seedTrip = try harness.log.startTrip(mode: .adult, at: moment)
        for _ in 0..<3 {
            try harness.log.record(
                CompletedPass(
                    curveID: "seed",
                    direction: "N",
                    effectiveSpeedMPH: 40,
                    vLoMPH: 19,
                    vHiMPH: 23,
                    spoke: true,
                    hourBucket: 14,
                    late: true,
                    surfaceUsed: .paved,
                    radiusBand: "150-300",
                    lookAheadMeters: 140,
                    contextKey: key
                ),
                tripID: seedTrip
            )
        }
        XCTAssertEqual(try harness.log.memory(for: key).latePasses, 3)
        try harness.engine.beginTrip(driverMode: .adult, at: moment, startSensors: false)
        var update = TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: .adult, speedMps: 15, dashEnabled: false, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
        for index in 0..<3 {
            let when = moment.addingTimeInterval(Double(index))
            update = harness.engine.handle(
                fix: fix(speed: 15, speedAccuracy: 0, at: when),
                nearby: [line(id: "far", north: baseLookAheadMeters(speedMps: 15) + 25)],
                now: when
            )
        }
        let expected = lookAheadMeters(
            speedMps: 15,
            memory: ApproachMemory(latePasses: 3, earlyPasses: 0),
            vision: VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false)
        )
        XCTAssertEqual(update.lookAheadMeters ?? 0, expected, accuracy: 0.01)
        XCTAssertGreaterThan(expected, baseLookAheadMeters(speedMps: 15))
        XCTAssertEqual(update.prompt, .speak)
        XCTAssertEqual(harness.speech.spoken, [advisoryLine()])
    }

    func testALatePassIsWrittenOnceTheCurveIsBehind() throws {
        let harness = try makeHarness()
        let start = date(hour: 14)
        try harness.engine.beginTrip(driverMode: .adult, at: start, startSensors: false)
        let curve = line(id: "bend", north: 200, length: 40)
        var prompts = 0
        var completed = 0
        var north = 0.0
        var last = TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: .adult, speedMps: 20, dashEnabled: false, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
        for index in 0..<20 {
            let when = start.addingTimeInterval(Double(index))
            let distance = last.distanceMeters ?? 200
            last = harness.engine.handle(
                fix: fix(north: north, speed: 20, speedAccuracy: 0, at: when),
                nearby: [curve],
                braking: distance < 130 && distance > 50,
                now: when
            )
            if last.prompt != nil { prompts += 1 }
            completed += last.completed.count
            north += 20
            if completed > 0 { break }
        }
        XCTAssertEqual(prompts, 1, "distance \(last.distanceMeters ?? -1) streak \(last.matchStreak)")
        XCTAssertEqual(completed, 1, "distance \(last.distanceMeters ?? -1) streak \(last.matchStreak)")
        let tripID = try XCTUnwrap(harness.engine.snapshot.tripID)
        let rows = try harness.log.passes(forTrip: tripID)
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows[0].pass.late)
        XCTAssertTrue(rows[0].pass.spoke)
        XCTAssertEqual(rows[0].pass.curveID, "bend")
        XCTAssertEqual(harness.speech.spoken, [advisoryLine()])
        let key = approachContextKey(surface: .paved, radiusFeet: 200, hour: 14)
        XCTAssertEqual(rows[0].pass.contextKey, key)
        XCTAssertEqual(try harness.log.memory(for: key).latePasses, 1)
    }

    private func run(
        mode: DriverMode,
        speed: Double,
        curve: Curve,
        memory: ApproachMemory = ApproachMemory(latePasses: 0, earlyPasses: 0),
        vision: VisionCaution = VisionCaution(standingWaterOrSnow: false, severeUnevenOnPaved: false),
        dash: Bool = false,
        at moment: Date
    ) -> TripUpdate {
        var matcher = TripMatcher()
        matcher.begin(driverMode: mode)
        matcher.dashEnabled = dash
        var update = TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: mode, speedMps: speed, dashEnabled: dash, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
        for index in 0..<3 {
            update = matcher.ingest(
                fix: fix(speed: speed, speedAccuracy: 0, at: moment.addingTimeInterval(Double(index))),
                nearby: [curve],
                memoryForContext: { _ in memory },
                vision: vision,
                now: moment.addingTimeInterval(Double(index))
            )
        }
        return update
    }

    private func line(
        id: String,
        north: Double,
        east: Double = 0,
        length: Double = 40,
        radius: Double = 200,
        roadName: String = "Test Rd",
        surface: RoadSurface = .paved,
        roadClass: String = "County",
        roadDesign: String = "Single Carriageway",
        flags: String = "",
        closedLoop: Bool = false
    ) -> Curve {
        var points: [MapPoint] = []
        var cursor = north
        while cursor <= north + length + 0.01 {
            points.append(mapPoint(north: cursor, east: east))
            cursor += 10
        }
        let latitudes = points.map(\.latitude)
        let longitudes = points.map(\.longitude)
        return Curve(
            id: id,
            county: "Benton",
            roadName: roadName,
            surface: surface,
            radiusFeet: radius,
            deflectionDegrees: 45,
            qualityFlags: flags,
            roadClass: roadClass,
            roadDesign: roadDesign,
            closedLoop: closedLoop,
            latitude: points[0].latitude,
            longitude: points[0].longitude,
            minLatitude: latitudes.min() ?? baseLat,
            maxLatitude: latitudes.max() ?? baseLat,
            minLongitude: longitudes.min() ?? baseLon,
            maxLongitude: longitudes.max() ?? baseLon,
            coordinates: points
        )
    }

    private func fix(
        north: Double = 0,
        speed: Double = 20,
        course: Double = 0,
        accuracy: Double = 5,
        speedAccuracy: Double = 0.5,
        at moment: Date
    ) -> LocationFix {
        let point = mapPoint(north: north, east: 0)
        return LocationFix(
            latitude: point.latitude,
            longitude: point.longitude,
            speedMps: speed,
            speedAccuracyMps: speedAccuracy,
            courseDegrees: course,
            horizontalAccuracyMeters: accuracy,
            timestamp: moment
        )
    }

    private func mapPoint(north: Double, east: Double) -> MapPoint {
        MapPoint(
            longitude: baseLon + east / Geo.metersPerDegreeLongitude(baseLat),
            latitude: baseLat + north / Geo.metersPerDegreeLatitude
        )
    }

    private func date(hour: Int) -> Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 10
        parts.day = 24
        parts.hour = hour
        parts.minute = 0
        parts.second = 0
        return Calendar.current.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    private func advisoryLine(radius: Double = 200, surface: RoadSurface = .paved) -> String {
        spokenCurveWarning(advisoryMPH: advisorySpeedMPH(screeningRange(radiusFeet: radius, surface: surface)))
    }

    private func makeHarness(store: EmptyCurveStore = EmptyCurveStore()) throws -> (engine: TripEngine, speech: SpyPrompt, log: PassLog) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let log = try PassLog(databaseURL: directory.appendingPathComponent("engine.sqlite"))
        let speech = SpyPrompt()
        let engine = TripEngine(store: store, passLog: log, speech: speech)
        return (engine, speech, log)
    }

    func testFifteenMilesAnHourOnAGentleCurveStaysQuietAndShowsTheSpeed() {
        let speed = 15 / 2.23694
        let update = run(
            mode: .adult,
            speed: speed,
            curve: line(id: "gentle", north: 80, radius: 400),
            at: Date()
        )
        XCTAssertNil(update.prompt)
        XCTAssertEqual(update.measuredSpeedMPH ?? -1, 15, accuracy: 0.2)
        if let low = update.screeningRange?.low {
            XCTAssertLessThan(update.promptSpeedMPH ?? -1, low)
        }
    }

    func testARampClassWithABlankDesignStaysQuiet() {
        XCTAssertFalse(canWarn(on: line(id: "class-ramp", north: 80, roadClass: "Ramp", roadDesign: "")))
        XCTAssertTrue(canWarn(on: line(id: "county", north: 80, roadClass: "County", roadDesign: "")))
    }

    func testBlankAndAbbreviatedDesignsAreNotRamps() {
        XCTAssertFalse(isRampDesign(""))
        XCTAssertFalse(isRampDesign("SC"))
        XCTAssertFalse(isRampDesign("DC"))
        XCTAssertFalse(isRampDesign("Dual Carriage"))
        XCTAssertTrue(isRampDesign("At-Grade Ramp"))
        XCTAssertTrue(isRampDesign("Driveway"))
    }

    func testReviewGroupingExcludesLowConfidenceCurveOnAnotherRoad() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        let route = line(id: "route", north: 80, radius: 400)
        let sideRoad = line(id: "side-road", north: 120, east: 160, radius: 300)
        var result: TripUpdate?
        for index in 0..<3 {
            result = matcher.ingest(fix: fix(speed: 20, at: start.addingTimeInterval(Double(index))), nearby: [route, sideRoad])
        }
        XCTAssertEqual(result?.matchedCurveID, "route")
        XCTAssertEqual(result?.spokenLine, advisoryLine(radius: 400), "A low-confidence side-road curve must not lower the warning or be marked spoken")
    }

    func testReviewLockReleasesAfterTurningTowardAnotherCurve() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        let oldRoad = line(id: "old-road", north: 200, radius: 400)
        let turnedRoad = line(id: "turned-road", north: 100, east: 84, radius: 90)
        for index in 0..<3 {
            _ = matcher.ingest(fix: fix(speed: 20, course: 0, at: start.addingTimeInterval(Double(index))), nearby: [oldRoad, turnedRoad])
        }
        var result: TripUpdate?
        var prompts: [String] = []
        for index in 3..<6 {
            result = matcher.ingest(fix: fix(speed: 20, course: 40, at: start.addingTimeInterval(Double(index))), nearby: [oldRoad, turnedRoad])
            if let line = result?.spokenLine { prompts.append(line) }
        }
        XCTAssertEqual(result?.matchedCurveID, "turned-road", "A sustained turn must allow the now-confident closer curve to become the focus")
        XCTAssertEqual(prompts, [advisoryLine(radius: 90)])
    }

    func testEnglishWarningsKeepAnEnglishVoiceOnNonEnglishDevices() {
        XCTAssertEqual(SpeechVoicePicker.warningLanguage(for: "fr-FR"), "en-US")
        XCTAssertEqual(SpeechVoicePicker.warningLanguage(for: "es-MX"), "es-MX")
        XCTAssertEqual(SpeechVoicePicker.warningLanguage(for: "pt-BR"), "en-US")
        XCTAssertEqual(SpeechVoicePicker.warningLanguage(for: "en_GB"), "en-GB")
    }

    func testGroupingExcludesAConfidentCurveOnADifferentRoad() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        let route = line(id: "route", north: 80, radius: 400)
        var sideRoad = line(id: "side-road", north: 220, radius: 300)
        sideRoad.roadName = "Other Rd"
        var result: TripUpdate?
        for index in 0..<3 {
            result = matcher.ingest(fix: fix(speed: 20, at: start.addingTimeInterval(Double(index))), nearby: [route, sideRoad])
        }
        XCTAssertEqual(result?.spokenLine, advisoryLine(radius: 400))
    }

    func testGroupedWarningUsesTheTightestCurveForLiveActivityAlerting() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        let curves = [line(id: "mild", north: 80, radius: 400),
                      line(id: "tighter", north: 220, radius: 300)]
        var result: TripUpdate?
        for index in 0..<3 {
            result = matcher.ingest(fix: fix(speed: 12, at: start.addingTimeInterval(Double(index))), nearby: curves)
        }
        XCTAssertEqual(result?.prompt, .speak)
        XCTAssertEqual(result?.advisoryWarning, true)
        XCTAssertLessThan(result?.promptSpeedMPH ?? 0, result?.screeningRange?.low ?? 0)
        let drive = DriveScreenSnapshot(
            promptSpeedMPH: result?.promptSpeedMPH,
            screeningRange: result?.screeningRange,
            advisoryNotice: result?.advisoryNotice,
            advisoryWarning: result?.advisoryWarning
        )
        XCTAssertTrue(DriveLiveActivity.aboveAdvisory(drive))
    }

    func testSustainedHeadingLossReleasesADistantCurve() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        let curve = line(id: "old-road", north: 200)
        for index in 0..<3 {
            _ = matcher.ingest(fix: fix(speed: 20, course: 0, at: start.addingTimeInterval(Double(index))), nearby: [curve])
        }
        var result: TripUpdate?
        for index in 3..<6 {
            result = matcher.ingest(fix: fix(speed: 20, course: 60, at: start.addingTimeInterval(Double(index))), nearby: [curve])
            XCTAssertNil(result?.prompt)
        }
        XCTAssertNil(result?.matchedCurveID)
    }

    func testTeenTripLetsTheScreenSleep() throws {
        let harness = try makeHarness()
        UIApplication.shared.isIdleTimerDisabled = false
        try harness.engine.beginTrip(driverMode: .under18, at: date(hour: 14), startSensors: false)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        harness.engine.pause()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        harness.engine.endTrip()
    }

    func testScreenStaysAwakeWhileTheTripIsRunning() throws {
        let harness = try makeHarness()
        UIApplication.shared.isIdleTimerDisabled = false
        try harness.engine.beginTrip(driverMode: .adult, at: date(hour: 14), startSensors: false)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        harness.engine.pause()
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        harness.engine.endTrip()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func testAHeadingDipKeepsTheLockedCurveAndStillRequiresConfidenceToSpeak() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        let curve = line(id: "bend", north: 80)
        var last = TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: .adult, speedMps: 20, dashEnabled: false, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
        for index in 0..<2 {
            last = matcher.ingest(
                fix: fix(speed: 20, course: 0, at: start.addingTimeInterval(Double(index))),
                nearby: [curve]
            )
            XCTAssertEqual(last.matchedCurveID, "bend")
            XCTAssertNil(last.prompt)
        }
        let dipped = matcher.ingest(
            fix: fix(speed: 20, course: 50, at: start.addingTimeInterval(2)),
            nearby: [curve]
        )
        XCTAssertEqual(dipped.matchedCurveID, "bend")
        XCTAssertNotNil(dipped.distanceMeters)
        XCTAssertGreaterThan(dipped.distanceMeters ?? 0, 0)
        XCTAssertLessThan(dipped.matchConfidence, DriveRules.matchConfidenceMinimum)
        XCTAssertNil(dipped.prompt)
        XCTAssertGreaterThanOrEqual(dipped.matchStreak, 3)
        let recovered = matcher.ingest(
            fix: fix(speed: 20, course: 0, at: start.addingTimeInterval(3)),
            nearby: [curve]
        )
        XCTAssertEqual(recovered.prompt, .speak)
        XCTAssertEqual(recovered.spokenLine, advisoryLine())
        XCTAssertEqual(recovered.advisoryNotice, advisoryLine())
    }

    func testASharperCurveStillSpeaksAfterAMildOne() {
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let start = date(hour: 14)
        let mild = line(id: "mild", north: 80, radius: 400)
        let sharp = line(id: "sharp", north: 220, radius: 90)
        let mildLine = advisoryLine(radius: 400)
        let sharpLine = advisoryLine(radius: 90)
        XCTAssertGreaterThanOrEqual(
            advisorySpeedMPH(screeningRange(radiusFeet: 400, surface: .paved))
                - advisorySpeedMPH(screeningRange(radiusFeet: 90, surface: .paved)),
            CurveAlerts.sharperByMPH
        )
        var first: TripUpdate?
        for index in 0..<3 {
            first = matcher.ingest(
                fix: fix(speed: 20, speedAccuracy: 0, at: start.addingTimeInterval(Double(index))),
                nearby: [mild, sharp]
            )
        }
        XCTAssertEqual(first?.prompt, .speak)
        XCTAssertEqual(first?.spokenLine, mildLine)
        XCTAssertFalse(first?.spokenLine?.contains("Curves ahead") ?? true)

        _ = matcher.ingest(fix: fix(speed: 20, speedAccuracy: 0, at: start.addingTimeInterval(3)), nearby: [])
        let second = matcher.ingest(
            fix: fix(speed: 20, speedAccuracy: 0, at: start.addingTimeInterval(4)),
            nearby: [sharp]
        )
        XCTAssertEqual(second.matchedCurveID, "sharp")
        XCTAssertEqual(second.prompt, .speak)
        XCTAssertEqual(second.spokenLine, sharpLine)
    }

    func testAGroupedWarningSpeaksWhenOnlyTheTighterBendIsOverItsRange() {
        let start = date(hour: 14)
        let first = line(id: "a", north: 80, radius: 200)
        let tighter = line(id: "b", north: 200, radius: 150)
        let speed = 18.5 / 2.23694
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        var last: TripUpdate?
        for index in 0..<3 {
            last = matcher.ingest(
                fix: fix(speed: speed, speedAccuracy: 0, at: start.addingTimeInterval(Double(index))),
                nearby: [first, tighter]
            )
        }
        XCTAssertEqual(last?.prompt, .speak)
        XCTAssertTrue(last?.spokenLine?.hasPrefix("Curves ahead") ?? false)
    }

    private func blank() -> TripUpdate {
        TripUpdate(prompt: nil, spokenLine: nil, gate: driveGate(mode: .adult, speedMps: 20, dashEnabled: false, uploadOptIn: false), matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false, lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: [])
    }

    /// Drives straight north at `speed` from `from` to `to` meters, one fix a second.
    private func drive(
        _ matcher: inout TripMatcher,
        curves: [Curve],
        from: Double,
        to: Double,
        speed: Double,
        start: Date
    ) -> [TripUpdate] {
        var updates: [TripUpdate] = []
        var north = from
        var second = 0.0
        while north <= to {
            updates.append(matcher.ingest(
                fix: fix(north: north, speed: speed, speedAccuracy: 0, at: start.addingTimeInterval(second)),
                nearby: curves
            ))
            north += speed
            second += 1
        }
        return updates
    }

    func testAnSCurveWarnsBeforeTheFirstBendAndNeverInsideTheSecond() {
        let first = line(id: "a", north: 400, length: 20, radius: 150)
        let second = line(id: "b", north: 425, length: 60, radius: 150)
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let updates = drive(&matcher, curves: [first, second], from: 0, to: 520, speed: 25, start: date(hour: 14))
        let spoken = updates.enumerated().filter { $0.element.prompt == .speak }
        XCTAssertEqual(spoken.count, 1, "one grouped warning for the S-curve")
        let at = Double(spoken.first?.offset ?? 0) * 25
        XCTAssertLessThan(at, 400 - 25 * 3, "the warning comes at least three seconds before the first bend")
        XCTAssertTrue(spoken.first?.element.spokenLine?.hasPrefix("Curves ahead") ?? false)
    }

    func testASharpBendBehindAGentleOneWarnsBeforeTheGentleOneIsPassed() {
        let gentle = line(id: "gentle", north: 300, length: 40, radius: 1500)
        let sharp = line(id: "sharp", north: 460, length: 40, radius: 100)
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let updates = drive(&matcher, curves: [gentle, sharp], from: 0, to: 440, speed: 20, start: date(hour: 14))
        let first = updates.enumerated().first { $0.element.prompt == .speak }
        let car = Double(first?.offset ?? 99) * 20
        XCTAssertNotNil(first)
        XCTAssertEqual(first?.element.spokenLine, advisoryLine(radius: 100))
        XCTAssertLessThanOrEqual(car, 460 - 12 * 20 + 20, "warned within one fix of its own 12 second distance")
        XCTAssertLessThan(car, 340, "and before the gentle bend ends")
    }

    func testABendOnAParallelRoadNeitherWarnsNorLogsAPass() {
        let beside = line(id: "beside", north: 100, east: 60, length: 80, radius: 100, roadName: "Other Rd")
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let updates = drive(&matcher, curves: [beside], from: 0, to: 300, speed: 25, start: date(hour: 14))
        XCTAssertTrue(updates.allSatisfy { $0.prompt == nil })
        XCTAssertTrue(updates.flatMap(\.completed).isEmpty)
    }

    func testAWarningThatWouldComeInsideThreeSecondsStaysSilent() {
        let bend = line(id: "late", north: 60, radius: 100)
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        // First fix with this bend in view is already 60 m out at 45 mph.
        let updates = drive(&matcher, curves: [bend], from: 0, to: 100, speed: 20, start: date(hour: 14))
        XCTAssertTrue(updates.allSatisfy { $0.prompt == nil })
    }

    func testAPassOnTheCarsOwnRoadIsStillLogged() {
        let bend = line(id: "own", north: 200, length: 40, radius: 150)
        var matcher = TripMatcher()
        matcher.begin(driverMode: .adult)
        let updates = drive(&matcher, curves: [bend], from: 0, to: 400, speed: 20, start: date(hour: 14))
        XCTAssertEqual(updates.flatMap(\.completed).map(\.curveID), ["own"])
    }
}

private final class EmptyCurveStore: CurveStore {
    private(set) var lookups = 0
    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] {
        lookups += 1
        return []
    }
}

final class ScriptedPlaceGeocoder: PlaceGeocoding {
    var parts: PlaceParts?
    var requests = 0
    func cancel() {}
    func reverse(latitude: Double, longitude: Double, completion: @escaping (PlaceParts?) -> Void) {
        requests += 1
        completion(parts)
    }
}

private final class SpyPrompt: PromptPlaying {
    var spoken: [String] = []
    var taps = 0
    var holds = 0
    var releases = 0
    func speakWarning(_ line: String) throws { spoken.append(line) }
    func playCurveTap() { taps += 1 }
    func holdForTrip() { holds += 1 }
    func releaseAfterTrip() { releases += 1 }
}
