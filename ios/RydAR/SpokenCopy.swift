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
        let limit = speed(mph: Double(limitMPH), down: true, spoken: true)
        let distance = distancePhrase(meters: endMeters, atLeast: true)
        switch language {
        case .english:
            if let count { return "\(count) curves ahead over the next \(distance), keep it under \(limit)." }
            return "Curves ahead for the next \(distance), keep it under \(limit)."
        case .spanish:
            if let count { return "\(count) curvas adelante durante \(distance). Mantenga menos de \(limit)." }
            return "Curvas adelante durante \(distance). Mantenga menos de \(limit)."
        }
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
        let m = shownMeters(meters)
        let round: (Double) -> Double = { atLeast ? ($0 - 1e-9).rounded(.up) : $0.rounded() }
        if distanceUnits == .metric {
            if m < 900 {
                let rounded = max(100, safeInt(round(m / 50)) * 50)
                return language == .spanish ? "\(rounded) metros" : "\(rounded) meters"
            }
            let km = round(m / 100) / 10
            if abs(km - 1) < 0.05 { return language == .spanish ? "un kilómetro" : "kilometer" }
            if abs(km - km.rounded()) < 0.001 {
                let whole = safeInt(km.rounded())
                return language == .spanish ? "\(whole) kilómetros" : "\(whole) kilometers"
            }
            return language == .spanish
                ? "\(decimal(km)) kilómetros"
                : String(format: "%.1f kilometers", km)
        }
        let miles = m / 1609.344
        let half = atLeast ? miles > 0.25 && miles <= 0.5 : miles >= 0.4 && miles < 0.65
        let quarter = atLeast ? miles >= 0.18 && miles <= 0.25 : miles >= 0.18 && miles < 0.4
        if half { return language == .spanish ? "media milla" : "half mile" }
        if quarter { return language == .spanish ? "un cuarto de milla" : "quarter mile" }
        if miles < 0.18 {
            let feet = m * 3.28084
            let rounded = max(100, safeInt(round(feet / 50)) * 50)
            return language == .spanish ? "\(rounded) pies" : "\(rounded) feet"
        }
        let tenths = round(miles * 10) / 10
        if abs(tenths - 1) < 0.05 { return language == .spanish ? "una milla" : "mile" }
        if abs(tenths - tenths.rounded()) < 0.001 {
            let whole = safeInt(tenths.rounded())
            return language == .spanish ? "\(whole) millas" : "\(whole) miles"
        }
        return language == .spanish
            ? "\(decimal(tenths)) millas"
            : String(format: "%.1f miles", tenths)
    }
}
