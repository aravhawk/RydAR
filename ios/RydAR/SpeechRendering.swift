import Foundation

/// The text the synthesizer reads for a warning line. The line itself (`TripUpdate.spokenLine`, the drive
/// banner, the debug log, the replay) keeps its short units; only the utterance spells them out, so
/// "Slow to 25 mph" is read as "Slow to 25 miles per hour" instead of "M-P-H".
///
/// Only a speed unit written directly after a number is expanded: "<digits> mph", "<digits> km/h",
/// "<digits> kph", "<digits> kmh". Nothing else in the line changes. Spanish warning lines are already
/// written with full words when spoken (`SpokenCopy.speed(spoken: true)`), so they pass through, except
/// for a short unit, which is expanded to the Spanish words.
enum SpeechRendering {
    private static let pattern = try! NSRegularExpression(
        pattern: "(?<![\\p{L}\\p{N}.,])(\\d+)\\s(mph|km/h|kph|kmh)(?![\\p{L}\\p{N}/])",
        options: [.caseInsensitive]
    )

    static func utteranceText(for line: String, language: SpokenLanguage) -> String {
        let range = NSRange(line.startIndex..., in: line)
        let matches = pattern.matches(in: line, range: range)
        guard !matches.isEmpty else { return line }
        var out = line
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: out),
                  let numberRange = Range(match.range(at: 1), in: out),
                  let unitRange = Range(match.range(at: 2), in: out) else { continue }
            let number = String(out[numberRange])
            let metric = out[unitRange].lowercased() != "mph"
            let one = number == "1"
            out.replaceSubrange(whole, with: "\(number) \(unitWords(metric: metric, singular: one, language: language))")
        }
        return out
    }

    static func unitWords(metric: Bool, singular: Bool, language: SpokenLanguage) -> String {
        switch (language, metric) {
        case (.english, false): return singular ? "mile per hour" : "miles per hour"
        case (.english, true): return singular ? "kilometer per hour" : "kilometers per hour"
        case (.spanish, false): return singular ? "milla por hora" : "millas por hora"
        case (.spanish, true): return singular ? "kilómetro por hora" : "kilómetros por hora"
        }
    }
}
