import Foundation
import XCTest
@testable import RydAR

/// Linux mirror of the text half of ios/RydARTests/SpeechRenderingTests.swift (the voice half needs AVFoundation).
/// With RYDAR_PARITY_WARNINGS set to parity.sh warning dumps (colon-separated), also renders every recorded line.
final class SpeechRenderingLinuxTests: XCTestCase {
    func testEnglishAndSpanishUnits() {
        XCTAssertEqual(SpeechRendering.utteranceText(for: "Slow to 25 mph for the curve ahead.", language: .english),
                       "Slow to 25 miles per hour for the curve ahead.")
        XCTAssertEqual(SpeechRendering.utteranceText(for: "Slow to 1 mph for the curve ahead.", language: .english),
                       "Slow to 1 mile per hour for the curve ahead.")
        XCTAssertEqual(SpeechRendering.utteranceText(for: "Curves ahead for the next half mile, keep it under 20 km/h.", language: .english),
                       "Curves ahead for the next half mile, keep it under 20 kilometers per hour.")
        XCTAssertEqual(SpeechRendering.utteranceText(for: "Reduzca a 40 km/h para la curva que viene.", language: .spanish),
                       "Reduzca a 40 kilómetros por hora para la curva que viene.")
        for unchanged in ["Sharp turn ahead. Slow down.", "25mph", "2.5 mph", "x25 mph", "Reduzca a 25 millas por hora para la curva que viene."] {
            XCTAssertEqual(SpeechRendering.utteranceText(for: unchanged, language: .english), unchanged)
        }
    }

    func testEveryRecordedParityLine() throws {
        guard let paths = ProcessInfo.processInfo.environment["RYDAR_PARITY_WARNINGS"] else { throw XCTSkip("set RYDAR_PARITY_WARNINGS") }
        let banned = try NSRegularExpression(pattern: "\\b(mph|kph|kmh)\\b|km/h", options: [.caseInsensitive])
        var counts: [String: Int] = [:]
        var total = 0
        for path in paths.split(separator: ":") {
            for raw in try String(contentsOfFile: String(path), encoding: .utf8).split(separator: "\n") {
                let row = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as! [String: Any]
                let line = row["line"] as! String
                let spoken = SpeechRendering.utteranceText(for: line, language: .english)
                XCTAssertNil(banned.firstMatch(in: spoken, range: NSRange(spoken.startIndex..., in: spoken)), spoken)
                XCTAssertEqual(line.replacingOccurrences(of: " mph", with: " U"),
                               spoken.replacingOccurrences(of: " miles per hour", with: " U").replacingOccurrences(of: " mile per hour", with: " U"))
                counts[line == spoken ? "unchanged" : "expanded", default: 0] += 1
                total += 1
            }
        }
        print("RYDAR-SPEECH-PARITY lines=\(total) \(counts)")
        XCTAssertGreaterThan(total, 0)
    }
}
