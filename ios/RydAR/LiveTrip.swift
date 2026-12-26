import Foundation
import UIKit

/// Builds the parked debrief from this trip's saved rows. Timing stays in lookAheadMeters.
enum LiveTripDebrief {
    static func make(tripID: String, log: PassLog, curves: any CurveStore) throws -> TripScreenDebrief {
        let stored = try log.passes(forTrip: tripID)
        var contexts: [String: TimingContextSummary] = [:]
        let passes = stored.map { row -> TripCurvePass in
            let curve = curves.curve(id: row.pass.curveID) ?? placeholder(row.pass)
            if contexts[row.pass.contextKey] == nil {
                let memory = (try? log.memory(for: row.pass.contextKey))
                    ?? ApproachMemory(latePasses: 0, earlyPasses: 0)
                contexts[row.pass.contextKey] = TimingContextSummary(
                    surface: row.pass.surfaceUsed,
                    representativeRadiusFeet: feet(forBand: row.pass.radiusBand),
                    hour: row.pass.hourBucket,
                    memory: memory
                )
            }
            return TripCurvePass(
                id: row.id,
                curve: curve,
                effectiveMPH: row.pass.effectiveSpeedMPH,
                range: ScreeningRange(low: row.pass.vLoMPH, high: row.pass.vHiMPH),
                surfaceUsed: row.pass.surfaceUsed,
                brakingDistanceMeters: row.pass.brakingDistanceMeters,
                apparentTiltDegrees: nil,
                direction: row.pass.direction,
                hourBucket: row.pass.hourBucket,
                spoke: row.pass.spoke
            )
        }
        return TripScreenDebrief(
            tripID: tripID,
            passes: passes,
            contexts: contexts.values.sorted { $0.id < $1.id }
        )
    }

    private static func feet(forBand band: String) -> Double {
        switch band {
        case "under-150":
            return 100
        case "300-600":
            return 400
        default:
            return 200
        }
    }

    private static func placeholder(_ pass: CompletedPass) -> Curve {
        Curve(
            id: pass.curveID,
            county: "",
            roadName: pass.curveID,
            surface: pass.surfaceUsed,
            radiusFeet: feet(forBand: pass.radiusBand),
            deflectionDegrees: 0,
            qualityFlags: "",
            roadClass: "",
            closedLoop: false,
            latitude: 0,
            longitude: 0,
            minLatitude: 0,
            maxLatitude: 0,
            minLongitude: 0,
            maxLongitude: 0,
            coordinates: []
        )
    }
}

/// How long the drive screen keeps the last real fix.
/// Core Location often goes quiet for several seconds while a phone is still.
/// This does not delay a new fix: speed, curve matching, and the coordinate
/// still change the moment one arrives.
enum DriveDisplayHold {
    static let graceSeconds: TimeInterval = 15

    static func canShow(_ gpsStatus: String) -> Bool {
        gpsStatus == "GPS ready" || gpsStatus == "Standing still"
    }

    static func signalIsMissing(lastFix: Date, now: Date) -> Bool {
        now.timeIntervalSince(lastFix) > graceSeconds
    }
}

/// Holds the engine and the screen bridge for the life of the app.
/// Connecting it does not query every curve and does not load the vision model.
final class LiveTripSession {
    let engine: TripEngine
    let bridge: TripScreenBridge
    let curves: any CurveStore
    let camera: DashRunning
    let uploader: PassSending
    private let startSensors: Bool
    private var reading = DashReading(camera: nil, vision: .quiet, state: .off, acceptedAt: nil)
    private var lastUpdate: TripUpdate?
    private var lastCurve: Curve?
    /// Passes wait here until the trip ends, so uploads carry no timing that traces the drive.
    private var pendingUploads: [AnonymousPassBody] = []
    private var lastHandledAt: Date?
    private var lastGoodDisplayAt: Date?
    private var showingFix = false
    private var announcedSignalLoss = false
    private var gpsWatchdog: Timer?
    private let places: RiderPlaceLookup
    private let placeForeground: () -> Bool
    private let placeNotifications: NotificationCenter
    private var placeLifecycleObservers: [NSObjectProtocol] = []
    private var placeSuspended = true
    private var placeFixEligible = false
    private let power: PowerMonitor
    private var powerPlan = PowerPlan.full
    private var hudThrottle = HUDThrottle()
    private var audioObserver: NSObjectProtocol?
    private var bannerClear: Timer?
    /// What this trip cued, for the Trip Recap. Written only after the engine has played a cue.
    private var cueLog = CueLog()

    init(
        engine: TripEngine,
        bridge: TripScreenBridge,
        curves: any CurveStore,
        startSensors: Bool = true,
        camera: DashRunning? = nil,
        uploader: PassSending = PassUpload(),
        places: RiderPlaceLookup = RiderPlaceLookup(),
        placeForeground: @escaping () -> Bool = {
            MainActor.assumeIsolated { UIApplication.shared.applicationState == .active }
        },
        placeNotifications: NotificationCenter = .default,
        power: PowerMonitor = PowerMonitor()
    ) {
        self.engine = engine
        self.bridge = bridge
        self.curves = curves
        self.startSensors = startSensors
        self.camera = camera ?? DashCamera()
        self.uploader = uploader
        self.places = places
        self.placeForeground = placeForeground
        self.placeNotifications = placeNotifications
        self.power = power
        connect()
        connectPower()
    }

    /// Camera and redraw limits while the phone is hot or in Low Power Mode, and the parked-trip power saver.
    /// None of this reaches the warning engine.
    private func connectPower() {
        powerPlan = power.plan
        power.onChange = { [weak self] plan, _ in self?.applyPower(plan) }
        power.start()
        engine.onIdleChange = { [weak self] state in self?.applyIdle(state) }
        audioObserver = NotificationCenter.default.addObserver(
            forName: .rydarAudioUnavailable, object: nil, queue: .main
        ) { [weak self] notification in
            let line = notification.userInfo?[AudioNotice.lineKey] as? String
            let reason = notification.userInfo?[AudioNotice.reasonKey] as? String ?? "Audio unavailable."
            self?.showAlertBanner(AudioNotice.banner(line: line, reason: reason))
            self?.cueLog.audioProblems += 1
        }
    }

    func applyPower(_ plan: PowerPlan) {
        powerPlan = plan
        hop { self.bridge.powerNotice = plan.notice }
        guard engine.snapshot.tripID != nil else { return }
        syncCamera(mode: engine.snapshot.driverMode, paused: engine.snapshot.paused)
    }

    func applyIdle(_ state: IdleTripMonitor.State) {
        hop { self.bridge.askEndTrip = state == .askEnd }
        guard engine.snapshot.tripID != nil, !engine.snapshot.paused else { return }
        syncCamera(mode: engine.snapshot.driverMode, paused: false)
    }

    func showAlertBanner(_ text: String) {
        hop { self.bridge.alertBanner = text }
        bannerClear?.invalidate()
        bannerClear = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in
            self?.hop { self?.bridge.alertBanner = nil }
        }
    }

    deinit {
        if let audioObserver { NotificationCenter.default.removeObserver(audioObserver) }
        for observer in placeLifecycleObservers { placeNotifications.removeObserver(observer) }
        places.clear()
        bannerClear?.invalidate()
    }

    private func connect() {
        engine.dashEnabled = false
        camera.onChange = { [weak self] reading in
            self?.apply(reading)
        }
        let onStart: (DriverMode, Bool) -> Void = { [weak self] mode, upload in
            guard let self else { return }
            self.stopPlaceLifecycle()
            self.engine.uploadOptIn = UploadConsent.mayUpload(mode: mode, optIn: upload) && mode != .passenger
            self.engine.dashEnabled = mode == .adult ? DashPreference.isOn : false
            self.hudThrottle.reset()
            self.power.refresh()
            self.powerPlan = self.power.plan
            let powerNotice = self.powerPlan.notice
            self.hop { self.bridge.powerNotice = powerNotice }
            self.reading = DashReading(camera: nil, vision: .quiet, state: self.engine.dashEnabled ? .unconfirmed : .off, acceptedAt: nil)
            self.lastUpdate = nil
            self.lastCurve = nil
            self.pendingUploads = []
            self.cueLog.reset()
            do {
                try self.engine.beginTrip(driverMode: mode, startSensors: self.startSensors)
            } catch {
                self.assignDrive(self.snapshot(
                    curve: nil,
                    distance: nil,
                    gps: "Trip did not start",
                    paused: false,
                    range: nil
                ))
                return
            }
            if mode != .under18 { self.startPlaceLifecycle() }
            self.syncCamera(mode: mode, paused: false)
            self.publishIdle()
            self.startGPSWatchdog()
        }
        let onPause: (Bool) -> Void = { [weak self] paused in
            guard let self else { return }
            self.placeFixEligible = false
            self.places.clear()
            if paused {
                self.engine.pause()
            } else {
                self.engine.resume()
            }
            self.lastHandledAt = nil
            self.syncCamera(mode: self.engine.snapshot.driverMode, paused: paused)
            if paused {
                self.publishPause()
            } else {
                // A pre-pause curve/speed isn't current after resuming.
                self.clearDisplayFix()
                self.publishIdle()
            }
        }
        let onFinish: () -> Void = { [weak self] in
            self?.finish()
        }
        let onUpload: (Bool) -> Void = { [weak self] upload in
            self?.engine.uploadOptIn = UploadConsent.mayUpload(mode: self?.engine.snapshot.driverMode, optIn: upload)
            if !upload {
                self?.pendingUploads = []
                self?.uploader.discardPending()
            }
        }
        let onPrepareDelete: () throws -> Void = { [weak self] in
            guard let self else { return }
            self.engine.uploadOptIn = false
            self.pendingUploads = []
            guard self.uploader.prepareForDiscard() else { throw PassDiscardError.cleanupFailed }
        }
        let onDelete: () throws -> Void = { [weak self] in
            guard let self else { return }
            self.camera.stop()
            self.reading = DashReading(camera: nil, vision: .quiet, state: .off, acceptedAt: nil)
            self.pendingUploads = []
            guard self.uploader.discardPending() else { throw PassDiscardError.cleanupFailed }
            self.places.clear()
            try self.engine.deletePassHistory()
            self.stopGPSWatchdog()
            self.stopPlaceLifecycle()
            self.hop { self.bridge.cameraPreview = nil }
            self.publishTiming()
        }
        #if DEBUG
        var injectedAudioFixture = false
        #endif
        engine.onHandled = { [weak self] update, curve in
            guard let self else { return }
            UITestHook.handled(update, curve: curve)
            #if DEBUG
            if UITestSupport.isOn, !injectedAudioFixture, update.prompt == .speak, update.spokenLine != nil,
               let scenario = UserDefaults.standard.string(forKey: "rydar.uiTestAudioFixture") {
                injectedAudioFixture = true
                let events = scenario == "routeLoss" ? ["interruptBegan", "interruptEnded", "routeLost"] : ["audioUnavailable"]
                for (index, event) in events.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + Double(index)) {
                        UITestSupport.inject(event)
                    }
                }
            }
            #endif
            self.announcedSignalLoss = false
            self.lastHandledAt = Date()
            if DriveDisplayHold.canShow(update.gpsStatus) {
                self.lastGoodDisplayAt = Date()
            }
            if update.gate.allowsUpload, UploadConsent.mayUpload(mode: self.engine.snapshot.driverMode, optIn: true) {
                let version = PassUpload.appVersion
                for pass in update.completed {
                    if let body = AnonymousPass.body(from: pass, appVersion: version) {
                        self.pendingUploads.append(body)
                    }
                }
            }
            // Camera redraws and callbacks may reuse lastUpdate; only a new eligible GPS fix
            // may authorize a network-backed place request. Unknown motion is not proof of a stop.
            if Thread.isMainThread {
                self.placeFixEligible = self.placeAllowed(for: update) && update.measuredSpeedMPH != nil
            }
            self.publishDrive(update, curve: curve)
            // TripEngine.handle has already played this update's cue. The recap only reads it afterwards.
            self.cueLog.note(
                prompt: update.prompt,
                spokenLine: update.spokenLine,
                warned: update.warnedCurves.map(\.curveID),
                played: !self.engine.snapshot.paused && self.engine.snapshot.driverMode != .passenger
            )
        }
        engine.onNotice = { [weak self] _ in self?.publishNotice() }
        engine.onLocationAuthorization = { [weak self] in
            guard let self, self.engine.snapshot.tripID != nil, !self.engine.snapshot.paused else { return }
            let banner = self.engine.waitingStatus()
            if banner != "Waiting for location" || self.engine.warningAvailability == .waitingForLocation {
                self.clearDisplayFix()
                self.publishIdle()
            } else if self.lastUpdate == nil {
                self.publishIdle()
            }
            self.publishNotice()
        }
        let configured = (uploader as? PassUpload)?.isConfigured ?? true
        MainActor.assumeIsolated {
            bridge.uploadConfigured = configured
            bridge.onStart = onStart
            bridge.onPause = onPause
            bridge.onFinish = onFinish
            bridge.onUploadPreference = onUpload
            bridge.onPrepareDeleteAllData = onPrepareDelete
            bridge.onDeleteAllData = onDelete
            bridge.onResetPersonalization = { [weak self] in try self?.engine.resetPersonalization() }
        }
        publishTiming()
        // Batches from earlier trips that could not be sent yet. Only while sharing is still on.
        if UserDefaults.standard.bool(forKey: UploadConsent.optInKey) {
            uploader.retryPending()
        } else {
            uploader.discardPending(durable: false)
        }
    }

    private func syncCamera(mode: DriverMode?, paused: Bool) {
        let allows = driveGate(
            mode: mode,
            speedMps: 0,
            dashEnabled: engine.dashEnabled,
            uploadOptIn: engine.uploadOptIn
        ).allowsCamera
        if paused || engine.idleState != .active {
            camera.pause()
            return
        }
        if allows && powerPlan.cameraAllowed {
            camera.start()
        } else {
            camera.stop()
            engine.updateVision(.quiet, camera: nil)
        }
    }

    private func finish() {
        stopPlaceLifecycle()
        stopGPSWatchdog()
        flushUploads()
        camera.stop()
        let debrief = (try? engine.debrief(curves: curves)) ?? TripScreenDebrief()
        let passengerTrip = engine.snapshot.driverMode == .passenger
        engine.endTrip()
        reading = DashReading(camera: nil, vision: .quiet, state: .off, acceptedAt: nil)
        publishDebrief(debrief)
        let cues = cueLog
        hop { self.bridge.completeRecap(cues: cues, passengerTrip: passengerTrip) }
        publishTiming()
    }

    /// Hands the trip's passes over once, in random order, if uploads are still on.
    /// The uploader signs and sends them, or keeps them on this iPhone to try again.
    private func flushUploads() {
        let batch = pendingUploads.shuffled()
        pendingUploads = []
        guard engine.uploadOptIn, UploadConsent.mayUpload(mode: engine.snapshot.driverMode, optIn: true), !batch.isEmpty else { return }
        uploader.submit(batch)
    }

    private func startGPSWatchdog() {
        gpsWatchdog?.invalidate()
        lastHandledAt = nil
        lastGoodDisplayAt = nil
        showingFix = false
        announcedSignalLoss = false
        gpsWatchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.engine.tickNotices()
            self?.checkGPSSilence()
            // First-fix timeout changes state without an audible lost-signal notice.
            self?.publishNotice()
        }
    }

    private func clearDisplayFix() {
        placeFixEligible = false
        places.clear()
        lastUpdate = nil
        lastCurve = nil
        lastHandledAt = nil
        lastGoodDisplayAt = nil
        showingFix = false
        announcedSignalLoss = false
        camera.noteMatchedSurface(nil)
        camera.noteCurveApproach(nil)
    }

    private func stopGPSWatchdog() {
        gpsWatchdog?.invalidate()
        gpsWatchdog = nil
        lastUpdate = nil
        lastCurve = nil
        lastHandledAt = nil
        lastGoodDisplayAt = nil
        showingFix = false
        announcedSignalLoss = false
    }

    /// Fixes often pause for several seconds while the phone is still. The screen keeps the last
    /// real position through that gap. Speed, curve matching, and the coordinate still update
    /// only when a new fix arrives.
    private func checkGPSSilence() {
        guard !announcedSignalLoss,
              let last = lastHandledAt,
              engine.snapshot.tripID != nil,
              !engine.snapshot.paused,
              DriveDisplayHold.signalIsMissing(lastFix: last, now: Date()) else { return }
        announcedSignalLoss = true
        placeFixEligible = false
        places.clear()
        lastUpdate = nil
        lastCurve = nil
        camera.noteMatchedSurface(nil)
        camera.noteCurveApproach(nil)
        assignDrive(snapshot(
            curve: nil,
            distance: nil,
            gps: "No GPS signal. Warnings paused.",
            paused: false,
            range: nil
        ))
    }

    private func apply(_ reading: DashReading) {
        // A frame queued before the camera stopped can arrive after the trip was reset.
        guard engine.snapshot.tripID != nil else { return }
        let previous = self.reading
        self.reading = reading
        // The engine needs every frame to keep the evidence fresh. The screen only needs a change.
        engine.updateVision(reading.vision, camera: reading.camera, acceptedAt: reading.acceptedAt ?? Date())
        guard !announcedSignalLoss else { return }
        guard showsDifferently(previous, reading) else { return }
        if let lastUpdate {
            publishDrive(lastUpdate, curve: lastCurve)
        } else {
            publishIdle()
        }
    }

    private func showsDifferently(_ old: DashReading, _ new: DashReading) -> Bool {
        let threshold = DriveRules.materialConfidence
        return old.state != new.state
            || old.vision != new.vision
            || old.camera?.label != new.camera?.label
            || (old.camera.map { $0.confidence >= threshold }) != (new.camera.map { $0.confidence >= threshold })
    }

    private func publishDrive(_ update: TripUpdate, curve: Curve?) {
        if !DriveDisplayHold.canShow(update.gpsStatus), holdingLastGoodFix() {
            places.cancelPending()
            return
        }
        lastUpdate = update
        lastCurve = curve
        camera.noteMatchedSurface(update.gpsGood ? curve?.surface : nil)
        for pass in update.completed {
            camera.noteCurvePassed(pass.curveID)
        }
        camera.noteCurveApproach(update.gpsGood ? update.matchedCurveID : nil)
        let showCurve = update.gpsGood && curve != nil && engine.snapshot.driverMode != .under18
        let place = standingPlace(for: update)
        var next = snapshot(
            curve: showCurve ? curve : nil,
            distance: showCurve ? update.distanceMeters : nil,
            gps: update.gpsStatus,
            measured: update.measuredSpeedMPH,
            prompt: update.promptSpeedMPH,
            paused: engine.snapshot.paused,
            range: showCurve ? update.screeningRange : nil,
            advisoryNotice: showCurve ? update.advisoryNotice : nil,
            advisoryWarning: showCurve ? update.advisoryWarning : nil,
            placeTitle: place?.title,
            placeDetail: place?.detail,
            latitude: update.latitude,
            longitude: update.longitude
        )
        next.outsideArkansas = curve == nil && Self.isOutsideArkansas(update)
        assignDrive(next)
        refreshStandingPlace(for: update)
    }

    /// Past the state line by more than the outline's margin. Unknown position is not "outside".
    private static func isOutsideArkansas(_ update: TripUpdate) -> Bool {
        guard update.gpsGood, let latitude = update.latitude, let longitude = update.longitude,
              let coverage = AppCoverage.current() else { return false }
        return !coverage.covers(latitude: latitude, longitude: longitude,
                                marginMeters: ArkansasCoverage.outsideMarginMeters)
    }

    /// A coarse or incomplete sample should not replace a fix the driver just saw.
    private func holdingLastGoodFix() -> Bool {
        guard showingFix, let lastGoodDisplayAt else { return false }
        return !DriveDisplayHold.signalIsMissing(lastFix: lastGoodDisplayAt, now: Date())
    }

    /// Place labels are optional display data, not warning inputs. Core Location can send
    /// coordinates to Apple for reverse geocoding, so only an active, visible non-teen trip qualifies.
    private func placeAllowed(for update: TripUpdate) -> Bool {
        guard Thread.isMainThread, update.gpsStatus == "Standing still",
              !placeSuspended, engine.snapshot.tripID != nil, !engine.snapshot.paused,
              let mode = engine.snapshot.driverMode, mode != .under18,
              placeForeground() else { return false }
        return true
    }

    private func startPlaceLifecycle() {
        placeSuspended = false
        placeLifecycleObservers = [
            placeNotifications.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.placeSuspended = true
                self.placeFixEligible = false
                self.places.clear()
                self.hop {
                    self.bridge.drive.placeTitle = nil
                    self.bridge.drive.placeDetail = nil
                }
            },
            placeNotifications.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.placeSuspended = false
            }
        ]
    }

    private func stopPlaceLifecycle() {
        placeSuspended = true
        placeFixEligible = false
        for observer in placeLifecycleObservers { placeNotifications.removeObserver(observer) }
        placeLifecycleObservers.removeAll()
        places.clear()
    }

    private func standingPlace(for update: TripUpdate) -> RiderPlace? {
        guard placeAllowed(for: update),
              let latitude = update.latitude,
              let longitude = update.longitude else { return nil }
        guard placeFixEligible, update.measuredSpeedMPH != nil else {
            return coordinatePlace(latitude: latitude, longitude: longitude)
        }
        return places.immediate(latitude: latitude, longitude: longitude)
    }

    /// Replaces the coordinate with a street and town when the geocoder answers.
    /// A second pass finds the saved name and does not ask again.
    private func refreshStandingPlace(for update: TripUpdate) {
        guard placeAllowed(for: update), placeFixEligible, update.measuredSpeedMPH != nil,
              let tripID = engine.snapshot.tripID,
              let latitude = update.latitude,
              let longitude = update.longitude else {
            places.cancelPending()
            return
        }
        let isAllowed = { [weak self] in
            guard let self, self.engine.snapshot.tripID == tripID,
                  let last = self.lastUpdate, self.placeAllowed(for: last),
                  self.placeFixEligible, last.measuredSpeedMPH != nil,
                  let lat = last.latitude, let lon = last.longitude else { return false }
            return Geo.distanceMeters(fromLat: latitude, fromLon: longitude, toLat: lat, toLon: lon) <= RiderPlaceLookup.reuseMeters
        }
        places.resolve(latitude: latitude, longitude: longitude, isAllowed: isAllowed) { [weak self] in
            guard let self, isAllowed(), let last = self.lastUpdate else { return }
            // A stopped phone may send no further fix to redraw the resolved street.
            self.hudThrottle.reset()
            self.publishDrive(last, curve: self.lastCurve)
        }
    }

    private func publishIdle() {
        assignDrive(snapshot(
            curve: nil,
            distance: nil,
            gps: engine.waitingStatus(),
            paused: engine.snapshot.paused,
            range: nil
        ))
    }

    private var tripTitle: String {
        let allowsCamera = driveGate(
            mode: engine.snapshot.driverMode,
            speedMps: 0,
            dashEnabled: engine.dashEnabled,
            uploadOptIn: engine.uploadOptIn
        ).allowsCamera
        return allowsCamera ? "Camera on" : "Camera off"
    }

    private func snapshot(
        curve: Curve?,
        distance: Double?,
        gps: String,
        measured: Double? = nil,
        prompt: Double? = nil,
        paused: Bool,
        range: ScreeningRange?,
        advisoryNotice: String? = nil,
        advisoryWarning: Bool? = nil,
        placeTitle: String? = nil,
        placeDetail: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil
    ) -> DriveScreenSnapshot {
        DriveScreenSnapshot(
            nextCurve: curve,
            distanceMeters: distance,
            cameraEvidence: reading.camera,
            cameraThreshold: DriveRules.materialConfidence,
            cameraStatus: cameraStatus,
            // Internal stationary handling is unchanged; the display must not invent zero speed.
            gpsStatus: gps == "Standing still" && measured == nil ? "Speed unknown" : gps,
            measuredSpeedMPH: measured,
            placeTitle: placeTitle,
            placeDetail: placeDetail,
            latitude: latitude,
            longitude: longitude,
            promptSpeedMPH: prompt,
            isPaused: paused,
            screeningRange: range,
            tripTitle: tripTitle,
            advisoryNotice: advisoryNotice,
            advisoryWarning: advisoryWarning,
            cameraRunning: engine.dashEnabled && reading.state == .running && !paused,
            warningAvailability: engine.warningAvailability,
            noticeLine: engine.noticeLine()
        )
    }

    private func publishNotice() {
        let line = engine.noticeLine()
        let availability = engine.warningAvailability
        hop {
            if self.bridge.drive.noticeLine != line {
                self.bridge.drive.noticeLine = line
            }
            if self.bridge.drive.warningAvailability != availability {
                self.bridge.drive.warningAvailability = availability
                if self.engine.snapshot.driverMode == .adult {
                    DriveLiveActivity.render(self.bridge.drive, speaks: true)
                }
            }
        }
    }

    private var cameraStatus: String {
        guard engine.dashEnabled else { return "Camera check is off" }
        switch reading.state {
        case .running:
            return "Camera check is on"
        case .off, .unconfirmed:
            return "Using road records"
        }
    }

    private func publishPause() {
        if let lastUpdate {
            publishDrive(lastUpdate, curve: lastCurve)
        } else {
            publishIdle()
        }
    }

    private func publishDebrief(_ debrief: TripScreenDebrief) {
        hop { self.bridge.debrief = debrief }
    }

    private func publishTiming() {
        let note = engine.timingNote()
        hop { self.bridge.timingNote = note }
    }

    private func assignDrive(_ snapshot: DriveScreenSnapshot) {
        showingFix = snapshot.latitude != nil
        let key = "\(snapshot.nextCurve?.id ?? "")|\(snapshot.advisoryNotice ?? "")|\(snapshot.gpsStatus)|\(snapshot.isPaused)|\(snapshot.cameraRunning)"
        guard hudThrottle.shouldPublish(
            now: Date(), minInterval: powerPlan.hudMinIntervalSeconds, key: key, urgent: snapshot.advisoryWarning == true
        ) else { return }
        let showsDetails = engine.snapshot.driverMode == .adult
        hop {
            self.bridge.drive = snapshot
            self.bridge.cameraPreview = snapshot.cameraRunning ? self.camera.previewSession : nil
            if showsDetails { DriveLiveActivity.render(snapshot, speaks: true) }
        }
    }

    private func hop(_ body: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(body)
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated(body)
            }
        }
    }
}
