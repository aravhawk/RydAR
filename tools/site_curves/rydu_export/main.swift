import Foundation

enum RoadSurface: String { case paved, unpaved }
enum CurveDatabaseError: Error { case missingBundle, invalidCurveFile }

enum Geo {
    static var metersPerDegreeLatitude: Double { fatalError() }
    static func metersPerDegreeLongitude(_ latitude: Double) -> Double { fatalError() }
    static func degreeSpan(latitude: Double, radiusMeters: Double) -> (latitude: Double, longitude: Double) { fatalError() }
    static func distanceToCurve(latitude: Double, longitude: Double, curve: Curve) -> Double { fatalError() }
}
extension CoverageRegion {
    static var bundled: CoverageRegion? { fatalError() }
}
func canWarn(on curve: Curve) -> Bool { fatalError() }

precondition(CommandLine.arguments.count == 3)
let store = try RydUStore(fileURL: URL(fileURLWithPath: CommandLine.arguments[1]))
try store.dump(to: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
