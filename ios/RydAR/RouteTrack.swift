import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A route the driver plans to take, as a polyline. It comes from a GPX file the driver imports or from a
/// route bundled with the app. RydAR never turns this into directions: it is only the line the Curve Brief
/// reads bends along. Nothing here reaches the live warning engine.
struct RouteTrack: Equatable {
    struct Point: Equatable {
        var latitude: Double
        var longitude: Double
    }

    var name: String
    var points: [Point]
    /// Meters from the start to each point, same count as `points`.
    let cumulativeMeters: [Double]

    var lengthMeters: Double { cumulativeMeters.last ?? 0 }

    init(name: String, points: [Point]) {
        self.name = name
        self.points = points
        var cumulative: [Double] = []
        cumulative.reserveCapacity(points.count)
        var total = 0.0
        for index in points.indices {
            if index > 0 {
                let a = points[index - 1]
                let b = points[index]
                total += Geo.distanceMeters(fromLat: a.latitude, fromLon: a.longitude, toLat: b.latitude, toLon: b.longitude)
            }
            cumulative.append(total)
        }
        cumulativeMeters = cumulative
    }

    /// The point `meters` along the route, clamped to its ends.
    func point(atMeters meters: Double) -> Point {
        guard let first = points.first else { return Point(latitude: 0, longitude: 0) }
        guard points.count > 1, meters > 0 else { return first }
        if meters >= lengthMeters { return points[points.count - 1] }
        var low = 0
        var high = cumulativeMeters.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if cumulativeMeters[mid] <= meters { low = mid } else { high = mid }
        }
        let span = cumulativeMeters[high] - cumulativeMeters[low]
        let t = span > 0 ? (meters - cumulativeMeters[low]) / span : 0
        let a = points[low]
        let b = points[high]
        return Point(latitude: a.latitude + (b.latitude - a.latitude) * t,
                     longitude: a.longitude + (b.longitude - a.longitude) * t)
    }
}

enum RouteImportError: Error, Equatable {
    case tooLarge
    case unreadable
    case noPoints
    case tooShort
    case tooManyPoints
}

/// Reads GPX 1.0 and 1.1. Track points win over route points, which win over waypoints, because a
/// recorded or exported track follows the road and loose waypoints may not. External entities are never
/// resolved. Points that are not real coordinates are dropped, and points closer than `minimumSpacing`
/// to the last kept one are thinned out.
enum GPXReader {
    static let maximumBytes = 25 * 1024 * 1024
    static let maximumPoints = 200_000
    static let minimumSpacingMeters = 5.0
    static let minimumLengthMeters = 100.0

    static func read(_ data: Data, fallbackName: String) throws -> RouteTrack {
        guard data.count <= maximumBytes else { throw RouteImportError.tooLarge }
        let delegate = GPXCollector()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse() || delegate.pointCount > 0 else { throw RouteImportError.unreadable }
        guard !delegate.overflow else { throw RouteImportError.tooManyPoints }
        let raw = [delegate.track, delegate.route, delegate.waypoints].first { $0.count >= 2 } ?? []
        guard raw.count >= 2 else { throw RouteImportError.noPoints }
        let kept = thin(raw)
        guard kept.count >= 2 else { throw RouteImportError.tooShort }
        let name = delegate.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let route = RouteTrack(name: (name?.isEmpty == false ? name! : fallbackName), points: kept)
        guard route.lengthMeters >= minimumLengthMeters else { throw RouteImportError.tooShort }
        return route
    }

    static func thin(_ points: [RouteTrack.Point]) -> [RouteTrack.Point] {
        var kept: [RouteTrack.Point] = []
        kept.reserveCapacity(points.count)
        for point in points {
            if let last = kept.last,
               Geo.distanceMeters(fromLat: last.latitude, fromLon: last.longitude,
                                  toLat: point.latitude, toLon: point.longitude) < minimumSpacingMeters {
                continue
            }
            kept.append(point)
        }
        if let last = points.last, let keptLast = kept.last, last != keptLast, kept.count >= 2 {
            kept[kept.count - 1] = last
        }
        return kept
    }
}

private final class GPXCollector: NSObject, XMLParserDelegate {
    var track: [RouteTrack.Point] = []
    var route: [RouteTrack.Point] = []
    var waypoints: [RouteTrack.Point] = []
    var name: String?
    var overflow = false
    private var depth: [String] = []
    private var text = ""

    var pointCount: Int { track.count + route.count + waypoints.count }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        depth.append(local)
        text = ""
        guard local == "trkpt" || local == "rtept" || local == "wpt" else { return }
        guard let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init),
              lat.isFinite, lon.isFinite, (-90...90).contains(lat), (-180...180).contains(lon) else { return }
        guard pointCount < GPXReader.maximumPoints else {
            overflow = true
            parser.abortParsing()
            return
        }
        let point = RouteTrack.Point(latitude: lat, longitude: lon)
        switch local {
        case "trkpt": track.append(point)
        case "rtept": route.append(point)
        default: waypoints.append(point)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if text.count < 200 { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = depth.popLast() ?? ""
        // The first <name> of the file, its track, or its route. Waypoint names label single points.
        if local == "name", name == nil, let parent = depth.last, parent == "metadata" || parent == "trk" || parent == "rte" {
            name = String(text.prefix(80))
        }
    }
}

/// Finds where on a route a point lies. Segments are bucketed in a coarse grid, so a lookup only
/// checks the few segments near the point.
struct RouteIndex {
    struct Projection {
        var offsetMeters: Double
        var alongMeters: Double
    }

    private let route: RouteTrack
    private let cellLatitude = 0.002
    private let cellLongitude = 0.0025
    private var cells: [Int64: [Int]] = [:]

    init(route: RouteTrack) {
        self.route = route
        let points = route.points
        guard points.count >= 2 else { return }
        for index in 0..<(points.count - 1) {
            let a = points[index]
            let b = points[index + 1]
            let rows = cell(latitude: min(a.latitude, b.latitude))...cell(latitude: max(a.latitude, b.latitude))
            let columns = cell(longitude: min(a.longitude, b.longitude))...cell(longitude: max(a.longitude, b.longitude))
            for row in rows { for column in columns { cells[key(row, column), default: []].append(index) } }
        }
    }

    private func cell(latitude: Double) -> Int { Int((latitude / cellLatitude).rounded(.down)) }
    private func cell(longitude: Double) -> Int { Int((longitude / cellLongitude).rounded(.down)) }
    private func key(_ row: Int, _ column: Int) -> Int64 { Int64(row) << 32 ^ Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: column))) }

    /// The nearest route point within about 200 m, or nil. Ties go to the earliest place on the route.
    func project(latitude: Double, longitude: Double) -> Projection? {
        let row = cell(latitude: latitude)
        let column = cell(longitude: longitude)
        var candidates = Set<Int>()
        for r in (row - 1)...(row + 1) {
            for c in (column - 1)...(column + 1) {
                if let list = cells[key(r, c)] { candidates.formUnion(list) }
            }
        }
        var best: Projection?
        for index in candidates.sorted() {
            let a = route.points[index]
            let b = route.points[index + 1]
            let scale = Geo.metersPerDegreeLongitude(a.latitude)
            let bx = (b.longitude - a.longitude) * scale
            let by = (b.latitude - a.latitude) * Geo.metersPerDegreeLatitude
            let px = (longitude - a.longitude) * scale
            let py = (latitude - a.latitude) * Geo.metersPerDegreeLatitude
            let length2 = bx * bx + by * by
            let t = length2 > 0 ? min(1, max(0, (px * bx + py * by) / length2)) : 0
            let dx = px - bx * t
            let dy = py - by * t
            let offset = (dx * dx + dy * dy).squareRoot()
            let along = route.cumulativeMeters[index] + t * length2.squareRoot()
            if best == nil || offset < best!.offsetMeters - 0.01 {
                best = Projection(offsetMeters: offset, alongMeters: along)
            }
        }
        return best
    }
}
