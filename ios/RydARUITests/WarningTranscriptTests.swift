import XCTest

final class WarningTranscriptTests: XCTestCase {
    func testAdvisorySpeedsFromDriveTranscripts() {
        let transcript = [
            "Slow to 17 mph for the curve ahead.",
            "Curves ahead for the next 650 feet, keep it under 10 mph.",
            "Slow to 13 mph for the curve ahead.",
            "Slow to 12 mph for the curve ahead.",
            "Curves ahead for the next 900 feet, keep it under 15 mph.",
        ]
        XCTAssertEqual(transcript.compactMap(WarningTranscript.advisoryMPH), [17, 10, 13, 12, 15])
    }

    func testDistanceOnlyPhrasesAreNotSpeeds() {
        XCTAssertNil(WarningTranscript.advisoryMPH("Curves ahead for the next 500 feet."))
        XCTAssertNil(WarningTranscript.advisoryMPH("Curves ahead for the next quarter mile."))
        XCTAssertNil(WarningTranscript.advisoryMPH("Curves ahead for the next 2 miles."))
        XCTAssertNil(WarningTranscript.advisoryMPH("Slow to 500 feet."))
        XCTAssertEqual(WarningTranscript.advisoryMPH("Slow to 17."), 17)
    }

    func testGroupedCoverageUsesOnlyTheRange() throws {
        XCTAssertEqual(try XCTUnwrap(WarningTranscript.groupedRangeMeters(
            "Curves ahead for the next 900 feet, keep it under 15 mph.")), 274.32, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(WarningTranscript.groupedRangeMeters(
            "2 curves ahead over the next quarter mile, keep it under 15 mph.")), 402.336, accuracy: 0.001)
        XCTAssertNil(WarningTranscript.groupedRangeMeters("Slow to 15 mph for the curve ahead."))
    }
}
