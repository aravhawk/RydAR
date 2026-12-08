import Foundation

enum WarningTranscript {
    private static let speedPattern = try! NSRegularExpression(
        pattern: #"(?<![.0-9])\b([0-9]+)\s+mph\b|\bslow to\s+([0-9]+)\b(?=\s*(?:$|[.!?]|for\b))"#,
        options: .caseInsensitive
    )

    static func advisoryMPH(_ line: String) -> Int? {
        let full = NSRange(line.startIndex..., in: line)
        guard let match = speedPattern.firstMatch(in: line, range: full) else { return nil }
        let capture = match.range(at: 1).location == NSNotFound ? 2 : 1
        guard let range = Range(match.range(at: capture), in: line) else { return nil }
        return Int(line[range])
    }

    static func groupedRangeMeters(_ line: String) -> Double? {
        let lower = line.lowercased()
        guard lower.contains("curves ahead"), let next = lower.range(of: " the next "),
              let comma = lower[next.upperBound...].firstIndex(of: ",") else { return nil }
        let phrase = lower[next.upperBound..<comma]
        switch phrase {
        case "quarter mile": return 1609.344 / 4
        case "half mile": return 1609.344 / 2
        case "mile": return 1609.344
        default:
            let parts = phrase.split(separator: " ")
            guard parts.count == 2, let length = Double(parts[0]), length.isFinite, length > 0 else { return nil }
            switch parts[1] {
            case "feet": return length * 0.3048
            case "mile", "miles": return length * 1609.344
            default: return nil
            }
        }
    }
}
