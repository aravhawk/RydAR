import XCTest
@testable import RydAR

final class StudyTests: XCTestCase {
    private let baseLat = 36.0
    private let baseLon = -94.0

    // MARK: Assignment

    func testSplitMix64MatchesThePublishedVectors() {
        let vectors: [(UInt64, UInt64)] = [
            (0, 16294208416658607535),
            (1, 10451216379200822465),
            (42, 13679457532755275413),
            (12345, 2454886589211414944),
            (18446744073709551615, 16490336266968443936),
            (987654321987654321, 1418594006178667361),
        ]
        for (seed, expected) in vectors {
            XCTAssertEqual(StudyAssignment.splitMix64(seed), expected, "seed \(seed)")
        }
        XCTAssertEqual(StudyAssignment.coin(seed: 0), .warningsMuted)
        XCTAssertEqual(StudyAssignment.coin(seed: 12345), .warningsOn)
    }

    func testRandomizedTripsComeInBalancedPairsAndRecordTheSeed() {
        var prior: [StudyCondition] = []
        for index in 0..<40 {
            let seed = UInt64(1000 + index * 7)
            let assignment = StudyAssignment.assign(mode: .randomized, priorRandomized: prior, seed: seed)
            XCTAssertEqual(assignment.method, .randomized)
            XCTAssertEqual(assignment.seed, seed)
            if index % 2 == 0 {
                XCTAssertEqual(assignment.condition, StudyAssignment.coin(seed: seed))
            } else {
                XCTAssertEqual(assignment.condition, prior[index - 1].opposite)
            }
            prior.append(assignment.condition)
        }
        XCTAssertEqual(prior.filter { $0 == .warningsOn }.count, 20)
    }

    func testManualModesAreFixedAndCarryNoSeed() {
        let on = StudyAssignment.assign(mode: .alwaysOn, priorRandomized: [], seed: 5)
        let muted = StudyAssignment.assign(mode: .alwaysMuted, priorRandomized: [.warningsOn], seed: 5)
        XCTAssertEqual(on, StudyTripAssignment(condition: .warningsOn, method: .manual, seed: nil))
        XCTAssertEqual(muted, StudyTripAssignment(condition: .warningsMuted, method: .manual, seed: nil))
    }

    // MARK: Settings

    func testStudyIsOffByDefaultAndNeedsConsent() {
        let settings = StudySettings(defaults: freshDefaults(), available: true)
        XCTAssertFalse(settings.isActive)
        settings.enabled = true
        XCTAssertFalse(settings.isActive, "switch alone is not consent")
        settings.agree()
        XCTAssertTrue(settings.isActive)
        settings.withdraw()
        XCTAssertFalse(settings.isActive)
        XCTAssertFalse(settings.hasConsented)
    }

    func testAnOlderConsentVersionAsksAgain() {
        let defaults = freshDefaults()
        defaults.set(StudyRules.consentVersion - 1, forKey: StudySettings.consentKey)
        defaults.set(true, forKey: StudySettings.enabledKey)
        XCTAssertFalse(StudySettings(defaults: defaults, available: true).isActive)
    }

    // MARK: CSV

    func testCSVHeaderRowsQuotingAndBlanks() {
        var record = sampleRecord()
        record.curveID = "a,\"b\""
        var empty = sampleRecord()
        empty.method = .manual
        empty.seed = nil
        empty.warningTriggered = false
        empty.entrySpeedMPH = nil
        empty.minSpeedMPH = nil
        empty.warningSpeedMPH = nil
        empty.warningDistanceM = nil
        empty.warningGPSAccuracyM = nil
        empty.entryGPSAccuracyM = nil
        let lines = StudyCSV.make([record, empty]).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(lines[0], "pass_id,trip_id,curve_id,condition,assignment_method,assignment_seed,driver_mode,hour_utc,warning_triggered,entry_speed_mph,min_speed_mph,warning_speed_mph,warning_distance_m,warning_gps_accuracy_m,entry_gps_accuracy_m,advisory_mph,radius_ft,surface")
        XCTAssertEqual(
            lines[1],
            "p1,t1,\"a,\"\"b\"\"\",muted,randomized,18446744073709551615,adult,2026-11-28T18:00:00Z,1,41.25,30.10,45.00,120.5,4.0,3.5,22,200,paved"
        )
        XCTAssertEqual(lines[2], "p1,t1,c1,muted,manual,,adult,2026-11-28T18:00:00Z,0,,,,,,,22,200,paved")
        XCTAssertEqual(lines[3], "")
        XCTAssertEqual(lines.count, 4)
    }

    func testStoreRoundTripsExportsAndDeletes() throws {
        let store = try makeStore()
        let assignment = StudyTripAssignment(condition: .warningsMuted, method: .randomized, seed: UInt64.max)
        try store.startTrip(id: "t1", assignment: assignment, driverMode: .adult)
        let record = sampleRecord()
        try store.record(record)
        XCTAssertEqual(try store.passes(), [record])
        XCTAssertEqual(try store.passCount(), 1)
        XCTAssertEqual(try store.randomizedConditions(), [.warningsMuted])
        let url = try store.exportCSV()
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), StudyCSV.make([record]))
        try store.deleteAll()
        XCTAssertEqual(try store.passCount(), 0)
        XCTAssertEqual(try store.randomizedConditions(), [])
    }

    func testDeleteStudyDataRemovesExportEvenAfterReopeningStore() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let database = root.appendingPathComponent("study.sqlite")
        let export: URL
        do {
            let store = try StudyStore(databaseURL: database, exportDirectory: root)
            let assignment = StudyTripAssignment(condition: .warningsMuted, method: .randomized, seed: UInt64.max)
            try store.startTrip(id: "t1", assignment: assignment, driverMode: .adult)
            try store.record(sampleRecord())
            export = try store.exportCSV()
        }
        XCTAssertEqual(try String(contentsOf: export, encoding: .utf8), StudyCSV.make([sampleRecord()]))
        let legacy = root.appendingPathComponent("RydAR-study-499000.csv")
        let unrelated = root.appendingPathComponent("RydAR-study-notes.csv")
        try files.copyItem(at: export, to: legacy)
        try Data("notes".utf8).write(to: unrelated)
        let reopened = try StudyStore(databaseURL: database, exportDirectory: root)
        let second = try reopened.exportCSV()
        XCTAssertNotEqual(export, second, "Completing one share must not remove another share's file")
        try reopened.deleteAll()
        for url in [export, second, legacy] {
            XCTAssertFalse(files.fileExists(atPath: url.path))
        }
        XCTAssertEqual(try Data(contentsOf: unrelated), Data("notes".utf8))
        XCTAssertEqual(try reopened.passCount(), 0)
    }

    func testLatePassCannotRepopulateDeletedStudyData() throws {
        let store = try makeStore()
        let assignment = StudyTripAssignment(condition: .warningsMuted, method: .randomized, seed: UInt64.max)
        try store.startTrip(id: "t1", assignment: assignment, driverMode: .adult)
        try store.deleteAll()
        XCTAssertThrowsError(try store.record(sampleRecord()))
        XCTAssertEqual(try store.passCount(), 0)
        XCTAssertEqual(try store.passes(), [])
    }

    // MARK: Recorder

    func testEntrySpeedIsInterpolatedToTheEntryLine() {
        var recorder = StudyRecorder()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func step(_ second: Double, speedMps: Double, distance: Double, completed: [CompletedPass] = []) -> [StudyApproachResult] {
            var update = emptyUpdate()
            update.studySamples = [StudyCurveSample(curveID: "c", distanceMeters: distance, ahead: true)]
            update.completed = completed
            return recorder.observe(fix: fix(speedMps: speedMps, at: start.addingTimeInterval(second)), update: update)
        }
        _ = step(0, speedMps: 20, distance: 45)
        _ = step(1, speedMps: 10, distance: 15)
        _ = step(2, speedMps: 12, distance: 5)
        let results = step(3, speedMps: 15, distance: 30, completed: [pass("c")])
        XCTAssertEqual(results.count, 1)
        let mph = 2.23694
        let fraction = (45.0 - 25.0) / (45.0 - 15.0)
        XCTAssertEqual(results[0].entrySpeedMPH ?? -1, (20 + fraction * (10 - 20)) * mph, accuracy: 1e-6)
        XCTAssertEqual(results[0].minSpeedMPH ?? -1, 10 * mph, accuracy: 1e-6)
        XCTAssertFalse(results[0].warningTriggered)
        XCTAssertNil(results[0].warningSpeedMPH)
    }

    func testEntryUsesTheFixSpeedWhenNoEarlierFixIsClose() {
        var recorder = StudyRecorder()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var update = emptyUpdate()
        update.studySamples = [StudyCurveSample(curveID: "c", distanceMeters: 10, ahead: true)]
        _ = recorder.observe(fix: fix(speedMps: 9, at: start), update: update)
        update.studySamples = [StudyCurveSample(curveID: "c", distanceMeters: 30, ahead: false)]
        update.completed = [pass("c")]
        let results = recorder.observe(fix: fix(speedMps: 9, at: start.addingTimeInterval(1)), update: update)
        XCTAssertEqual(results[0].entrySpeedMPH ?? -1, 9 * 2.23694, accuracy: 1e-6)
    }

    func testAPassWithNoSamplesStillProducesARowWithBlanks() {
        var recorder = StudyRecorder()
        var update = emptyUpdate()
        update.completed = [pass("c")]
        let results = recorder.observe(fix: fix(speedMps: 9, at: Date()), update: update)
        XCTAssertEqual(results.count, 1)
        XCTAssertNil(results[0].entrySpeedMPH)
        XCTAssertNil(results[0].minSpeedMPH)
        XCTAssertFalse(results[0].warningTriggered)
    }

    func testTheWarningPointIsCapturedOnce() {
        var recorder = StudyRecorder()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var update = emptyUpdate()
        update.studySamples = [StudyCurveSample(curveID: "c", distanceMeters: 140, ahead: true)]
        update.warnedCurves = [StudyWarnedCurve(curveID: "c", distanceMeters: 140)]
        _ = recorder.observe(fix: fix(speedMps: 20, at: start), update: update)
        update.warnedCurves = [StudyWarnedCurve(curveID: "c", distanceMeters: 90)]
        _ = recorder.observe(fix: fix(speedMps: 18, at: start.addingTimeInterval(1)), update: update)
        update = emptyUpdate()
        update.completed = [pass("c")]
        let results = recorder.observe(fix: fix(speedMps: 15, at: start.addingTimeInterval(2)), update: update)
        XCTAssertTrue(results[0].warningTriggered)
        XCTAssertEqual(results[0].warningDistanceM, 140)
        XCTAssertEqual(results[0].warningSpeedMPH ?? -1, 20 * 2.23694, accuracy: 1e-6)
    }

    func testMutingStripsOnlyTheWarning() {
        var update = emptyUpdate()
        update.prompt = .speak
        update.spokenLine = "Slow to 25"
        update.advisoryNotice = "Slow to 25"
        update.advisoryWarning = true
        update.distanceMeters = 80
        update.matchedCurveID = "c"
        var spoke = pass("c")
        spoke.spoke = true
        update.completed = [spoke]
        let muted = StudyCondition.warningsMuted.applying(to: update)
        XCTAssertNil(muted.prompt)
        XCTAssertNil(muted.spokenLine)
        XCTAssertNil(muted.advisoryNotice)
        XCTAssertNil(muted.advisoryWarning)
        XCTAssertEqual(muted.distanceMeters, 80)
        XCTAssertEqual(muted.matchedCurveID, "c")
        XCTAssertEqual(muted.completed.map(\.spoke), [false])
        XCTAssertEqual(StudyCondition.warningsOn.applying(to: update), update)
    }

    // MARK: Engine

    func testMutedTripSuppressesSpeechAndHapticButStillLogsTheCounterfactualWarning() throws {
        let on = try runTrip(mode: .alwaysOn)
        let muted = try runTrip(mode: .alwaysMuted)

        XCTAssertFalse(on.speech.spoken.isEmpty, "the fixture must trigger a warning")
        XCTAssertGreaterThan(on.speech.taps, 0)
        XCTAssertEqual(muted.speech.spoken, [])
        XCTAssertEqual(muted.speech.taps, 0)

        let onRows = try on.study.passes()
        let mutedRows = try muted.study.passes()
        XCTAssertEqual(onRows.count, 1)
        XCTAssertEqual(mutedRows.count, 1)
        XCTAssertEqual(onRows[0].condition, .warningsOn)
        XCTAssertEqual(mutedRows[0].condition, .warningsMuted)
        XCTAssertEqual(mutedRows[0].method, .manual)
        XCTAssertTrue(onRows[0].warningTriggered)
        XCTAssertTrue(mutedRows[0].warningTriggered)
        XCTAssertEqual(mutedRows[0].warningDistanceM, onRows[0].warningDistanceM)
        XCTAssertEqual(mutedRows[0].warningSpeedMPH, onRows[0].warningSpeedMPH)
        XCTAssertNotNil(mutedRows[0].entrySpeedMPH)
        XCTAssertNotNil(mutedRows[0].minSpeedMPH)
        XCTAssertEqual(mutedRows[0].curveID, "study-curve")
        XCTAssertEqual(mutedRows[0].advisoryMPH, advisorySpeedMPH(screeningRange(radiusFeet: 200, surface: .paved)))
        XCTAssertEqual(mutedRows[0].radiusFeet, 200)

        XCTAssertEqual(muted.passLogRows, 1, "the normal pass log still records the pass")
        XCTAssertEqual(on.passLogRows, 1)
    }

    func testStudyOffMeansNothingIsLoggedAndWarningsPlay() throws {
        let off = try runTrip(mode: .alwaysMuted, studyOn: false)
        XCTAssertFalse(off.speech.spoken.isEmpty)
        XCTAssertEqual(try off.study.passCount(), 0)
    }

    // MARK: Build gate (H3)

    func testADefaultBuildHasNoStudyAndNothingCanTurnItOn() {
        #if STUDY_ENABLED
        XCTAssertTrue(StudyBuild.isAvailable)
        #else
        XCTAssertFalse(StudyBuild.isAvailable, "Settings shows no Research section and no study session can start")
        #endif
        let defaults = freshDefaults()
        let built = StudySettings(defaults: defaults)
        built.agree()
        built.assignmentMode = .alwaysMuted
        XCTAssertEqual(built.isActive, StudyBuild.isAvailable)
        XCTAssertFalse(StudySettings(defaults: defaults, available: false).isActive, "stored consent and switch do nothing when the build has no study")
    }

    func testAnUnavailableStudyNeverMutesOrLogsATrip() throws {
        let control = try runTrip(mode: .alwaysOn, studyOn: false, available: false)
        XCTAssertFalse(control.speech.spoken.isEmpty)
        for mode in StudyAssignmentMode.allCases {
            for driverMode in [DriverMode.adult, .under18] {
                let run = try runTrip(mode: mode, studyOn: true, driverMode: driverMode, available: false)
                XCTAssertEqual(run.speech.spoken, control.speech.spoken, "\(mode) \(driverMode): warnings play as normal")
                XCTAssertEqual(try run.study.passCount(), 0, "nothing is logged to the study store")
                XCTAssertEqual(run.passLogRows, control.passLogRows)
            }
        }
        let available = try runTrip(mode: .alwaysMuted, available: true)
        XCTAssertTrue(available.speech.spoken.isEmpty, "the same trip does mute in a study build, so the gate is what stops it")
    }

    func testTeenTripsAreNeverMutedOrLogged() throws {
        let teen = try runTrip(mode: .alwaysMuted, driverMode: .under18)
        XCTAssertFalse(teen.speech.spoken.isEmpty)
        XCTAssertEqual(try teen.study.passCount(), 0)
    }

    func testRandomizedTripsAlternateAcrossTwoTrips() throws {
        let study = try makeStore()
        let settings = StudySettings(defaults: freshDefaults(), available: true)
        settings.agree()
        let engine = try makeEngine(study: study, settings: settings, speech: StudySpyPrompt())
        var conditions: [StudyCondition] = []
        for _ in 0..<4 {
            try engine.beginTrip(driverMode: .adult, startSensors: false)
            engine.endTrip()
            conditions = try study.randomizedConditions()
        }
        XCTAssertEqual(conditions.count, 4)
        XCTAssertNotEqual(conditions[0], conditions[1])
        XCTAssertNotEqual(conditions[2], conditions[3])
    }

    func testDeletingPassHistoryAlsoErasesStudyDataAndWithdrawsConsent() throws {
        let run = try runTrip(mode: .alwaysOn)
        XCTAssertEqual(try run.study.passCount(), 1)
        try run.engine.deletePassHistory()
        XCTAssertEqual(try run.study.passCount(), 0)
        XCTAssertFalse(run.engine.studySettings.isActive)
    }

    // MARK: Helpers

    private struct Run {
        var engine: TripEngine
        var speech: StudySpyPrompt
        var study: StudyStore
        var passLogRows: Int
    }

    private func runTrip(mode: StudyAssignmentMode, studyOn: Bool = true, driverMode: DriverMode = .adult, available: Bool = true) throws -> Run {
        let study = try makeStore()
        let settings = StudySettings(defaults: freshDefaults(), available: available)
        if studyOn { settings.agree() }
        settings.assignmentMode = mode
        let speech = StudySpyPrompt()
        let log = try PassLog(databaseURL: tempURL("passlog"))
        let engine = try makeEngine(study: study, settings: settings, speech: speech, log: log)
        try engine.beginTrip(driverMode: driverMode, startSensors: false)
        let curve = studyCurve()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0...16 {
            let moment = start.addingTimeInterval(Double(index))
            engine.handle(fix: fix(north: Double(index) * 20, speedMps: 20, at: moment), nearby: [curve], now: moment)
        }
        let tripID = try XCTUnwrap(engine.snapshot.tripID)
        return Run(engine: engine, speech: speech, study: study, passLogRows: try log.passes(forTrip: tripID).count)
    }

    private func makeEngine(study: StudyStore, settings: StudySettings, speech: StudySpyPrompt, log: PassLog? = nil) throws -> TripEngine {
        let engine = TripEngine(
            store: StudyEmptyStore(),
            passLog: try log ?? PassLog(databaseURL: tempURL("passlog")),
            speech: speech,
            studyStore: study
        )
        engine.studySettings = settings
        return engine
    }

    private func makeStore() throws -> StudyStore {
        let url = tempURL("study")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return try StudyStore(databaseURL: url)
    }

    private func tempURL(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString).sqlite")
    }

    private func freshDefaults() -> UserDefaults {
        let name = "study-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func sampleRecord() -> StudyPassRecord {
        StudyPassRecord(
            id: "p1", tripID: "t1", curveID: "c1", condition: .warningsMuted, method: .randomized,
            seed: UInt64.max, driverMode: "adult",
            hour: Date(timeIntervalSince1970: 1_795_888_800),
            warningTriggered: true, entrySpeedMPH: 41.25, minSpeedMPH: 30.1, warningSpeedMPH: 45,
            warningDistanceM: 120.5, warningGPSAccuracyM: 4, entryGPSAccuracyM: 3.5,
            advisoryMPH: 22, radiusFeet: 200, surface: "paved"
        )
    }

    private func emptyUpdate() -> TripUpdate {
        TripUpdate(
            prompt: nil, spokenLine: nil,
            gate: DriveGate(allowsSound: true, allowsCamera: false, allowsUpload: false),
            matchedCurveID: nil, matchConfidence: 0, matchStreak: 0, junctionAmbiguous: false,
            lookAheadMeters: nil, distanceMeters: nil, surface: nil, surfaceUI: nil, completed: []
        )
    }

    private func pass(_ id: String) -> CompletedPass {
        CompletedPass(
            curveID: id, direction: "N", effectiveSpeedMPH: 30, vLoMPH: 22.4, vHiMPH: 28, spoke: false,
            hourBucket: 12, late: false, surfaceUsed: .paved, radiusBand: "150-300", lookAheadMeters: 140,
            contextKey: "paved|150-300|day", onsetRadiusFeet: 200
        )
    }

    private func fix(north: Double = 0, speedMps: Double, at moment: Date) -> LocationFix {
        LocationFix(
            latitude: baseLat + north / Geo.metersPerDegreeLatitude, longitude: baseLon,
            speedMps: speedMps, speedAccuracyMps: 0, courseDegrees: 0,
            horizontalAccuracyMeters: 5, timestamp: moment
        )
    }

    private func studyCurve() -> Curve {
        var points: [MapPoint] = []
        var cursor = 200.0
        while cursor <= 240.01 {
            points.append(MapPoint(longitude: baseLon, latitude: baseLat + cursor / Geo.metersPerDegreeLatitude))
            cursor += 10
        }
        return Curve(
            id: "study-curve", county: "Benton", roadName: "Study Rd", surface: .paved, radiusFeet: 200,
            deflectionDegrees: 45, qualityFlags: "", roadClass: "County", roadDesign: "Single Carriageway",
            closedLoop: false, latitude: points[0].latitude, longitude: baseLon,
            minLatitude: points.first!.latitude, maxLatitude: points.last!.latitude,
            minLongitude: baseLon, maxLongitude: baseLon, coordinates: points
        )
    }
}

private final class StudyEmptyStore: CurveStore {
    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] { [] }
}

private final class StudySpyPrompt: PromptPlaying {
    var spoken: [String] = []
    var taps = 0
    func speakWarning(_ line: String) throws { spoken.append(line) }
    func playCurveTap() { taps += 1 }

    func testStudySheetsHaveDistinctIdentities() {
        let first = StudySheet.export(StudyExportFile(url: URL(fileURLWithPath: "/tmp/a.csv")))
        let second = StudySheet.export(StudyExportFile(url: URL(fileURLWithPath: "/tmp/b.csv")))
        XCTAssertNotEqual(StudySheet.consent.id, first.id)
        XCTAssertNotEqual(first.id, second.id)
    }
}
