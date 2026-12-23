import Foundation

/// The languages the spoken warning and the drive screen's built sentences are written in.
/// Everything else on screen comes from the String Catalog.
enum SpokenLanguage: String, CaseIterable {
    case english = "en"
    case spanish = "es"

    static func resolve(_ code: String) -> SpokenLanguage {
        let family = code.replacingOccurrences(of: "_", with: "-").split(separator: "-").first?.lowercased()
        return family == "es" ? .spanish : .english
    }

    /// The language the app runs in: the device's first language that the app has a translation for.
    static var current: SpokenLanguage {
        resolve(Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// Used when the device has no voice for the exact region.
    var fallbackVoiceTag: String {
        self == .spanish ? "es-US" : "en-US"
    }

    /// The voice language for a warning written in this language. The device's own region is kept when it is
    /// the same language ("es-MX" for Spanish text); otherwise the text's own fallback, so Spanish text is never
    /// read by an English voice (for example a pt-BR device, where the app falls back to Spanish).
    func voiceLanguage(deviceCode: String) -> String {
        let normalized = deviceCode.replacingOccurrences(of: "_", with: "-")
        let family = normalized.split(separator: "-").first?.lowercased()
        return family == rawValue ? normalized : fallbackVoiceTag
    }
}

/// Builds every sentence the app speaks or shows with numbers in it. The words, the units
/// and the number phrasing change with the language. The decision to warn never does.
struct SpokenCopy {
    var language: SpokenLanguage
    var speedUnits: UnitSystem
    var distanceUnits: UnitSystem
    var locale: Locale

    static var current: SpokenCopy {
        SpokenCopy(
            language: .current,
            speedUnits: .current,
            distanceUnits: .currentDistance,
            locale: .current
        )
    }

    /// A speed for the screen ("40 km/h") or for the voice ("40 kilómetros por hora").
    func speed(mph: Double, down: Bool = false, spoken: Bool = false) -> String {
        let value = speedUnits == .imperial ? mph : mph * kilometersPerMile
        let shown = safeInt(down ? value.rounded(.down) : value.rounded())
        return "\(shown) \(speedUnitName(count: shown, spoken: spoken))"
    }

    func speedUnitName(count: Int, spoken: Bool) -> String {
        switch (language, speedUnits) {
        case (.spanish, .imperial) where spoken:
            return count == 1 ? "milla por hora" : "millas por hora"
        case (.spanish, .metric) where spoken:
            return count == 1 ? "kilómetro por hora" : "kilómetros por hora"
        case (_, .imperial):
            return "mph"
        case (_, .metric):
            return "km/h"
        }
    }

    func curveWarning(advisoryMPH: Int) -> String {
        let limit = speed(mph: Double(advisoryMPH), down: true, spoken: true)
        switch language {
        case .english: return "Slow to \(limit) for the curve ahead."
        case .spanish: return "Reduzca a \(limit) para la curva que viene."
        }
    }

    func groupedWarning(limitMPH: Int, endMeters: Double, count: Int? = nil) -> String {
        groupedWarningDetails(limitMPH: limitMPH, endMeters: endMeters, count: count).line
    }

    func groupedWarningDetails(limitMPH: Int, endMeters: Double, count: Int? = nil) -> (line: String, endMeters: Double) {
        let limit = speed(mph: Double(limitMPH), down: true, spoken: true)
        let distance = formattedDistance(meters: endMeters, atLeast: true)
        let line: String
        switch language {
        case .english:
            if let count {
                line = "\(count) curves ahead over the next \(distance.text), keep it under \(limit)."
            } else {
                line = "Curves ahead for the next \(distance.text), keep it under \(limit)."
            }
        case .spanish:
            if let count {
                line = "\(count) curvas adelante durante \(distance.text). Mantenga menos de \(limit)."
            } else {
                line = "Curvas adelante durante \(distance.text). Mantenga menos de \(limit)."
            }
        }
        return (line, distance.meters)
    }

    func groupedNotice(limitMPH: Int) -> String {
        let limit = speed(mph: Double(limitMPH), down: true)
        switch language {
        case .english: return "Keep it under \(limit)"
        case .spanish: return "Mantenga menos de \(limit)"
        }
    }

    func suggestedNotice(limitMPH: Int) -> String {
        let limit = speed(mph: Double(limitMPH), down: true)
        switch language {
        case .english: return "Suggested speed: \(limit)"
        case .spanish: return "Velocidad sugerida: \(limit)"
        }
    }

    private func decimal(_ value: Double) -> String {
        String(format: "%.1f", locale: locale, value)
    }

    /// A distance inside a sentence. English reads "half mile" and "quarter mile"; Spanish reads
    /// "media milla" and "un cuarto de milla". Decimals follow the device's separator in Spanish.
    /// With atLeast, every rounding goes up, so the phrase never names less road than `meters`.
    func distancePhrase(meters: Double, atLeast: Bool = false) -> String {
        formattedDistance(meters: meters, atLeast: atLeast).text
    }

    private func formattedDistance(meters: Double, atLeast: Bool) -> (text: String, meters: Double) {
        let m = shownMeters(meters)
        let round: (Double) -> Double = { atLeast ? ($0 - 1e-9).rounded(.up) : $0.rounded() }
        if distanceUnits == .metric {
            if m < 900 {
                let rounded = max(100, safeInt(round(m / 50)) * 50)
                return (language == .spanish ? "\(rounded) metros" : "\(rounded) meters", Double(rounded))
            }
            let km = round(m / 100) / 10
            if abs(km - 1) < 0.05 { return (language == .spanish ? "un kilómetro" : "kilometer", 1000) }
            if abs(km - km.rounded()) < 0.001 {
                let whole = safeInt(km.rounded())
                return (language == .spanish ? "\(whole) kilómetros" : "\(whole) kilometers", Double(whole) * 1000)
            }
            let text = language == .spanish
                ? "\(decimal(km)) kilómetros"
                : String(format: "%.1f kilometers", km)
            return (text, km * 1000)
        }
        let miles = m / 1609.344
        let half = atLeast ? miles > 0.25 && miles <= 0.5 : miles >= 0.4 && miles < 0.65
        let quarter = atLeast ? miles >= 0.18 && miles <= 0.25 : miles >= 0.18 && miles < 0.4
        if half { return (language == .spanish ? "media milla" : "half mile", 1609.344 / 2) }
        if quarter { return (language == .spanish ? "un cuarto de milla" : "quarter mile", 1609.344 / 4) }
        if miles < 0.18 {
            let feet = m * 3.28084
            let rounded = max(100, safeInt(round(feet / 50)) * 50)
            return (language == .spanish ? "\(rounded) pies" : "\(rounded) feet", Double(rounded) * 0.3048)
        }
        let tenths = round(miles * 10) / 10
        if abs(tenths - 1) < 0.05 { return (language == .spanish ? "una milla" : "mile", 1609.344) }
        if abs(tenths - tenths.rounded()) < 0.001 {
            let whole = safeInt(tenths.rounded())
            return (language == .spanish ? "\(whole) millas" : "\(whole) miles", Double(whole) * 1609.344)
        }
        let text = language == .spanish
            ? "\(decimal(tenths)) millas"
            : String(format: "%.1f miles", tenths)
        return (text, tenths * 1609.344)
    }
}
