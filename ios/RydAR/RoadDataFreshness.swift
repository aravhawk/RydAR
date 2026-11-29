import Foundation

/// What the Arkansas data inside the app says about itself. `extractDate` is the date of the
/// source download. It is null because the build did not record it; `bundledOn` is when this data
/// went into the app. See docs/DATA_UPDATES.md for how the next build records the real date.
struct BundledRoadDataInfo: Decodable, Equatable {
    struct Region: Decodable, Equatable {
        var source: String
        var bundledOn: String
        var extractDate: String?
    }

    var arkansas: Region
}

/// How old the road data is, in words a driver can use. Pack dates come from the manifest's
/// `sourceExtractDate`; Arkansas comes from `RoadDataInfo.json` in the app.
enum RoadDataFreshness {
    static let roadsChangeNote = "RydAR's roads are a saved snapshot. It does not know about construction, closures, detours, or new or re-aligned roads, so a curve can differ from what RydAR says. Drive for what you see."

    static func bundled(_ bundle: Bundle = .main) -> BundledRoadDataInfo? {
        guard let url = bundle.url(forResource: "RoadDataInfo", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BundledRoadDataInfo.self, from: data)
    }

    /// "2026-11-28" or a longer ISO timestamp, shown as a medium date. Nil when it is not a date.
    static func displayDate(_ iso: String?, locale: Locale = .current) -> String? {
        guard let iso, iso.count >= 10 else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: String(iso.prefix(10))) else { return nil }
        let out = DateFormatter()
        out.locale = locale
        out.timeZone = TimeZone(identifier: "UTC")
        out.dateStyle = .medium
        out.timeStyle = .none
        return out.string(from: date)
    }

    static func arkansasLine(_ info: BundledRoadDataInfo?, locale: Locale = .current) -> String {
        guard let region = info?.arkansas else { return String(localized: "Arkansas: built into this version of RydAR.") }
        if let extract = displayDate(region.extractDate, locale: locale) {
            return String(localized: "Arkansas: road data from \(extract), built into this version of RydAR.")
        }
        if let bundled = displayDate(region.bundledOn, locale: locale) {
            return String(localized: "Arkansas: built into RydAR on \(bundled). The source's own date was not recorded.")
        }
        return String(localized: "Arkansas: built into this version of RydAR.")
    }

    static func packLine(_ entry: StatePackEntry, locale: Locale = .current) -> String {
        if let extract = displayDate(entry.sourceExtractDate, locale: locale) {
            return String(localized: "\(entry.name): road data from \(extract).")
        }
        return String(localized: "\(entry.name): road data date not recorded.")
    }
}
