import XCTest
@testable import RydAR

final class RoadReportTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("reports-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
    }

    func testSaveRequiresWritableStorage() {
        for target in [nil, url.appendingPathComponent("missing-parent.json")] {
            let store = CurveReportStore(url: target)
            XCTAssertThrowsError(try store.add(kind: .roadChanged, curveID: nil, note: "Construction", appVersion: "1"))
        }
    }

    func testDeleteAllDistinguishesUnavailableStorageFromAnAlreadyMissingFile() throws {
        XCTAssertThrowsError(try CurveReportStore(url: nil).removeAll().get())
        let store = CurveReportStore(url: url)
        try store.removeAll().get()
        XCTAssertTrue(try store.all().isEmpty)
    }

    func testAddingCannotReplaceAnUnreadableReportList() throws {
        let original = Data("[{\"kind\":\"unknown\"}]".utf8)
        try original.write(to: url)
        let store = CurveReportStore(url: url)
        XCTAssertThrowsError(try store.all())
        XCTAssertThrowsError(try store.add(kind: .roadChanged, curveID: nil, note: "Construction", appVersion: "1"))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testRemovingCannotReplaceAnUnreadableReportList() throws {
        let store = CurveReportStore(url: url)
        let report = try store.add(kind: .wrongCurve, curveID: "007-2-3", note: "", appVersion: "1")
        let original = try Data(contentsOf: url).dropLast()
        try original.write(to: url)
        XCTAssertThrowsError(try store.remove(id: report.id))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testAReportKeepsTheCurveIDKindNoteAndOnlyTheDay() throws {
        let store = CurveReportStore(url: url)
        let when = Date(timeIntervalSince1970: 1_795_900_000)
        let report = try store.add(kind: .wrongCurve, curveID: " 007-2-3 ", note: "  gravel, not a curve  ", appVersion: "1.0.0", now: when)
        XCTAssertEqual(report.curveID, "007-2-3")
        XCTAssertEqual(report.note, "gravel, not a curve")
        XCTAssertEqual(report.createdOn.count, 10, "a day, never a time")
        XCTAssertEqual(try store.all(), [report])
        XCTAssertEqual(try CurveReportStore(url: url).all(), [report], "it survives a relaunch")
    }

    func testAReportCanDescribeAMissingCurveWithoutAnID() throws {
        let store = CurveReportStore(url: url)
        let report = try store.add(kind: .missingCurve, curveID: nil, note: "Sharp bend on Hwy 7 north of town", appVersion: "1.0.0")
        XCTAssertNil(report.curveID)
        XCTAssertThrowsError(try store.add(kind: .missingCurve, curveID: "", note: "   ", appVersion: "1.0.0")) { error in
            XCTAssertEqual(error as? CurveReportError, .empty)
        }
    }

    func testABadCurveIDIsRefusedAndTheNoteIsCapped() throws {
        let store = CurveReportStore(url: url)
        XCTAssertThrowsError(try store.add(kind: .wrongCurve, curveID: "not-an-id", note: "x", appVersion: "1")) { error in
            XCTAssertEqual(error as? CurveReportError, .badCurveID)
        }
        let long = String(repeating: "a", count: 1_000)
        let report = try store.add(kind: .roadChanged, curveID: nil, note: long, appVersion: "1")
        XCTAssertEqual(report.note.count, CurveReportStore.maxNoteLength)
    }

    func testTheListIsCappedRemovableAndDeletedWithResetAllData() throws {
        let store = CurveReportStore(url: url)
        for index in 0..<(CurveReportStore.maxReports + 5) {
            try store.add(kind: .speedTooLow, curveID: nil, note: "n\(index)", appVersion: "1")
        }
        XCTAssertEqual(try store.all().count, CurveReportStore.maxReports)
        XCTAssertEqual(try store.all().first?.note, "n5", "the oldest go first")
        let first = try XCTUnwrap(try store.all().first)
        try store.remove(id: first.id)
        XCTAssertEqual(try store.all().count, CurveReportStore.maxReports - 1)
        try store.removeAll().get()
        XCTAssertTrue(try store.all().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testTheEmailTemplateNamesTheSupportAddressAndDisclosesLocationRisk() throws {
        let store = CurveReportStore(url: url)
        try store.add(kind: .wrongCurve, curveID: "007-2-3", note: "No curve here", appVersion: "1.0.0")
        let reports = try store.all()
        let body = CurveReportMail.body(reports, appVersion: "1.0.0")
        XCTAssertTrue(body.contains("Curve ID: 007-2-3"))
        XCTAssertTrue(body.contains("No curve here"))
        XCTAssertTrue(body.contains("RydAR adds no name, route, or GPS trail to this draft."))
        let link = try XCTUnwrap(CurveReportMail.mailtoURL(reports, appVersion: "1.0.0"))
        XCTAssertEqual(link.scheme, "mailto")
        XCTAssertTrue(link.absoluteString.hasPrefix("mailto:\(CurveReportMail.recipient)"))
        XCTAssertEqual(CurveReportMail.recipient, "support@rydar.org")
        XCTAssertTrue(link.absoluteString.hasPrefix("mailto:support@rydar.org"))
        XCTAssertTrue(body.contains("sender address is visible"))
        XCTAssertTrue(body.contains("Curve IDs and notes may reveal locations"))
    }

    func testTheEmailKeepsOnlyTheNewestReports() throws {
        let store = CurveReportStore(url: url)
        for index in 0..<30 {
            try store.add(kind: .speedTooHigh, curveID: nil, note: "r\(index)", appVersion: "1")
        }
        let body = CurveReportMail.body(try store.all(), appVersion: "1")
        XCTAssertTrue(body.contains("Note: r29"))
        XCTAssertFalse(body.contains("Note: r9\n"))
    }

    // MARK: Data freshness

    func testDatesShowAsDatesAndBadOnesShowNothing() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(RoadDataFreshness.displayDate("2026-11-28", locale: us), "Nov 28, 2026")
        XCTAssertEqual(RoadDataFreshness.displayDate("2026-11-28T03:00:00Z", locale: us), "Nov 28, 2026")
        XCTAssertNil(RoadDataFreshness.displayDate(nil, locale: us))
        XCTAssertNil(RoadDataFreshness.displayDate("last week", locale: us))
        XCTAssertNil(RoadDataFreshness.displayDate("2026-13-45", locale: us))
    }

    func testTheBundledInfoFileDecodesAndPackDatesComeFromTheManifest() throws {
        let info = try XCTUnwrap(RoadDataFreshness.bundled(), "RoadDataInfo.json ships in the app")
        XCTAssertEqual(info.arkansas.bundledOn.count, 10)
        let us = Locale(identifier: "en_US")
        let entry = StatePackEntry(code: "AL", name: "Alabama", curves: 1, bytes: 1, sha256: "", url: "x", format: "rydc", sourceExtractDate: "2026-11-28", outline: nil)
        XCTAssertEqual(RoadDataFreshness.packLine(entry, locale: us), "Alabama: road data from Nov 28, 2026.")
        var undated = entry
        undated.sourceExtractDate = nil
        XCTAssertEqual(RoadDataFreshness.packLine(undated, locale: us), "Alabama: road data date not recorded.")
    }

    func testConstructionCopySaysRoadsAreASnapshot() {
        let note = RoadDataFreshness.roadsChangeNote
        XCTAssertTrue(note.contains("construction"))
        XCTAssertTrue(note.contains("closures"))
        XCTAssertTrue(note.contains("Drive for what you see"))
    }
}
