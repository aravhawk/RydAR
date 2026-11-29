import Foundation

/// Where RydAR has road data out of the box: the 75 Arkansas counties, read from the bundled
/// `ArkansasCounties.json`. The ring test itself lives in `CoverageRegion`, which downloaded
/// state packs share (see `StatePacks.swift`).
typealias ArkansasCoverage = CoverageRegion

extension CoverageRegion {
    /// Loaded once. Nil only if the bundled file is missing or unreadable.
    static let bundled: CoverageRegion? = {
        guard let url = Bundle.main.url(forResource: "ArkansasCounties", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }()
}
