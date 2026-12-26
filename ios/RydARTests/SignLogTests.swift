import XCTest
@testable import RydAR

/// Gap G4. The expected CSV below is also tools/advisory_validation/example_app_export.csv, and
/// tools/tests/test_sign_log_csv.py checks that the file loads in validate.py and matches this text.
private let goldenCSV = """
lat,lon,advisory_mph,photo_filename,heading,notes
35.847435,-94.455221,35,app-log-0001,271,
35.770748,-94.431796,30,app-log-0002,130,"after the bridge, gravel shoulder"
35.980727,-94.201054,40,app-log-0003,,"sign says ""WINDING ROAD"" too"

"""

final class SignLogTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func sign(_ lat: Double, _ lon: Double, _ mph: Int, heading: Double?, notes: String, minute: Double) -> PostedSignEntry {
        PostedSignEntry(
            id: UUID(), latitude: lat, longitude: lon, headingDegrees: heading,
            advisoryMPH: mph, notes: notes, loggedAt: start.addingTimeInterval(minute * 60)
        )
    }

    private lazy var goldenEntries: [PostedSignEntry] = {
        [
            sign(35.980727, -94.201054, 40, heading: nil, notes: "sign says \"WINDING ROAD\" too", minute: 2),
            sign(35.847435, -94.455221, 35, heading: 271.2, notes: "", minute: 0),
            sign(35.770748, -94.431796, 30, heading: 130.4, notes: "after the bridge, gravel shoulder", minute: 1),
        ]
    }()

    func testTheHeaderMatchesTheValidationTemplate() {
        XCTAssertEqual(SignLogCSV.header, "lat,lon,advisory_mph,photo_filename,heading,notes")
    }

    func testTheExportMatchesTheGoldenFileInOrderOfLogging() {
        XCTAssertEqual(SignLogCSV.csv(goldenEntries), goldenCSV)
    }

    func testNotesCannotBreakARowOrAColumn() {
        XCTAssertEqual(SignLogCSV.field("plain"), "plain")
        XCTAssertEqual(SignLogCSV.field("a,b"), "\"a,b\"")
        XCTAssertEqual(SignLogCSV.field("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(SignLogCSV.field("line one\nline two\r\nthree"), "line one line two three")
        XCTAssertEqual(SignLogCSV.field("# not a comment"), "\"# not a comment\"")
        XCTAssertEqual(SignLogCSV.field("  padded  "), "padded")
    }

    func testHeadingIsWrappedIntoZeroTo360() {
        XCTAssertTrue(SignLogCSV.row(sign(36, -94, 25, heading: 365, notes: "", minute: 0), number: 1).contains(",5,"))
        XCTAssertTrue(SignLogCSV.row(sign(36, -94, 25, heading: nil, notes: "", minute: 0), number: 1).hasSuffix(",25,app-log-0001,,"))
    }

    func testAnImpreciseLocationOrAnImpossibleNumberIsRefused() {
        func make(accuracy: Double, mph: Int) -> Result<PostedSignEntry, SignLogError> {
            SignLogCSV.entry(latitude: 36, longitude: -94, horizontalAccuracy: accuracy, heading: 10, advisoryMPH: mph, notes: "")
        }
        XCTAssertEqual(make(accuracy: 80, mph: 25), .failure(.locationNotPrecise))
        XCTAssertEqual(make(accuracy: -1, mph: 25), .failure(.locationNotPrecise))
        XCTAssertEqual(make(accuracy: 8, mph: 3), .failure(.advisoryOutOfRange))
        XCTAssertEqual(make(accuracy: 8, mph: 90), .failure(.advisoryOutOfRange))
        if case .success(let entry) = make(accuracy: 8, mph: 25) {
            XCTAssertEqual(entry.headingDegrees, 10)
        } else {
            XCTFail("a precise fix and a real number should be logged")
        }
        if case .success(let entry) = SignLogCSV.entry(latitude: 36, longitude: -94, horizontalAccuracy: 8, heading: -1, advisoryMPH: 25, notes: "") {
            XCTAssertNil(entry.headingDegrees)
        } else {
            XCTFail("a missing heading should not stop a log")
        }
    }

    @MainActor
    func testSignReadoutRejectsUnrepresentableSensorValues() {
        XCTAssertEqual(SignLogScreen.roundedReading(6.8), 7)
        XCTAssertEqual(SignLogScreen.roundedReading(0), 0)
        for value in [-1, Double.nan, .infinity, .greatestFiniteMagnitude] {
            XCTAssertNil(SignLogScreen.roundedReading(value))
        }
    }

    func testUnreadableLogCannotBeReplacedByTheNextSign() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("log.json")
        let store = SignLogStore(url: url)
        try store.save(goldenEntries)
        let truncated = Data(try Data(contentsOf: url).dropLast())
        try truncated.write(to: url)

        XCTAssertThrowsError(try store.save(store.load() + [sign(36, -94, 25, heading: nil, notes: "", minute: 3)]))
        XCTAssertEqual(try Data(contentsOf: url), truncated)
    }

    func testTheLogStaysOnThePhoneAndRoundTrips() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("signlog-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SignLogStore(url: directory.appendingPathComponent("log.json"))
        XCTAssertTrue(try store.load().isEmpty)
        try store.save(goldenEntries)
        XCTAssertEqual(try store.load(), goldenEntries)
        let file = try store.exportCSV(goldenEntries, to: directory)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), goldenCSV)
        store.deleteAll()
        XCTAssertTrue(try store.load().isEmpty)
    }
}
