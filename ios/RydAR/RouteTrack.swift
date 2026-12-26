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
    case disconnected
    case oversparse
    case tooLong
    case tooComplex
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
        let parsed = parser.parse()
        guard !delegate.overflow else { throw RouteImportError.tooManyPoints }
        // Never claim a partially parsed or non-GPX file describes a route.
        guard parsed, delegate.isGPXRoot else { throw RouteImportError.unreadable }
        let raw = try delegate.routePoints()
        guard raw.count >= 2 else { throw RouteImportError.noPoints }
        let kept = thin(raw)
        guard kept.count >= 2 else { throw RouteImportError.tooShort }
        let route = RouteTrack(name: delegate.name ?? fallbackName, points: kept)
        guard route.lengthMeters >= minimumLengthMeters else { throw RouteImportError.tooShort }
        if let error = RouteIndex.validationError(route) { throw error }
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
    private var trackSegments: [[RouteTrack.Point]] = []
    private var routeSegments: [[RouteTrack.Point]] = []
    private var waypoints: [RouteTrack.Point] = []
    var name: String?
    var overflow = false
    private(set) var isGPXRoot = false
    private var depth: [String] = []
    private var text = ""

    private var pointCount = 0

    // Do not invent a road between disconnected tracks, track segments, or separate routes.
    // Rejoins at the same coordinate (within the existing 5 m thinning tolerance) are harmless.
    private func continuous(_ segments: [[RouteTrack.Point]]) throws -> [RouteTrack.Point] {
        var joined: [RouteTrack.Point] = []
        joined.reserveCapacity(segments.reduce(0) { $0 + $1.count })
        for segment in segments where !segment.isEmpty {
            if let previous = joined.last, let first = segment.first,
               Geo.distanceMeters(fromLat: previous.latitude, fromLon: previous.longitude,
                                  toLat: first.latitude, toLon: first.longitude) > GPXReader.minimumSpacingMeters {
                throw RouteImportError.disconnected
            }
            joined.append(contentsOf: segment)
        }
        return joined
    }

    func routePoints() throws -> [RouteTrack.Point] {
        if trackSegments.reduce(0, { $0 + $1.count }) >= 2 { return try continuous(trackSegments) }
        if routeSegments.reduce(0, { $0 + $1.count }) >= 2 { return try continuous(routeSegments) }
        return waypoints
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if depth.isEmpty { isGPXRoot = local == "gpx" }
        depth.append(local)
        text = ""
        guard isGPXRoot else { return }
        // Track groups are separated even if a track omits trkseg. Empty segments are ignored.
        if depth == ["gpx", "trk"] || depth == ["gpx", "trk", "trkseg"] { trackSegments.append([]) }
        if depth == ["gpx", "rte"] { routeSegments.append([]) }
        guard local == "trkpt" || local == "rtept" || local == "wpt" else { return }
        guard let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init),
              lat.isFinite, lon.isFinite, (-90...90).contains(lat), (-180...180).contains(lon) else { return }
        guard pointCount < GPXReader.maximumPoints else {
            overflow = true
            parser.abortParsing()
            return
        }
        let point = RouteTrack.Point(latitude: lat, longitude: lon)
        // Only read points belonging to their declared GPX geometry, not lookalike extension elements.
        if depth == ["gpx", "trk", "trkseg", "trkpt"] || depth == ["gpx", "trk", "trkpt"] {
            guard !trackSegments.isEmpty else { return }
            trackSegments[trackSegments.count - 1].append(point)
        } else if depth == ["gpx", "rte", "rtept"] {
            guard !routeSegments.isEmpty else { return }
            routeSegments[routeSegments.count - 1].append(point)
        } else if depth == ["gpx", "wpt"] {
            waypoints.append(point)
        } else {
            return
        }
        pointCount += 1
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if text.count < 200 { text += String(string.prefix(200 - text.count)) }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = depth.popLast() ?? ""
        // GPX 1.0 names the file directly under gpx, 1.1 under metadata.
        guard local == "name", name == nil,
              depth == ["gpx"] || depth == ["gpx", "metadata"] || depth == ["gpx", "trk"] || depth == ["gpx", "rte"] else { return }
        let candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !candidate.isEmpty { name = String(candidate.prefix(80)) }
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
    private static let cellLatitude = 0.002
    private static let cellLongitude = 0.0025
    // Even with just two legal XML coordinates, a diagonal segment could otherwise allocate billions of
    // cells. Bound all work before inserting the first cell. 8,000 km allows dense coast-to-coast tracks;
    // 10 km is a deliberately generous upper bound for consecutive road points, not invented directions.
    static let maximumRouteMeters = 8_000_000.0
    static let maximumSegmentMeters = 10_000.0
    // Twice the 200,000-point input cap. Each short ordinary segment contributes about one or
    // two cells; do not allow long diagonal boxes to multiply the mobile memory budget.
    static let maximumIndexCells = GPXReader.maximumPoints * 2
    private var cells: [Int64: [Int]] = [:]
    private(set) var isUsable = false

    static func validationError(_ route: RouteTrack) -> RouteImportError? {
        guard route.points.count >= 2,
              route.points.count == route.cumulativeMeters.count,
              route.points.count <= GPXReader.maximumPoints else { return .tooManyPoints }
        guard route.lengthMeters.isFinite, route.lengthMeters <= maximumRouteMeters else { return .tooLong }
        guard route.points.allSatisfy({ $0.latitude.isFinite && $0.longitude.isFinite
            && (-90...90).contains($0.latitude) && (-180...180).contains($0.longitude) }) else {
            return .unreadable
        }
        var memberships = 0
        for i in 0..<(route.points.count - 1) {
            let a = route.points[i], b = route.points[i + 1]
            let segmentMeters = route.cumulativeMeters[i + 1] - route.cumulativeMeters[i]
            // The current projection uses unwrapped longitude: reject date-line jumps rather than
            // drawing a false chord across the world or indexing an enormous rectangle.
            guard segmentMeters.isFinite, segmentMeters <= maximumSegmentMeters,
                  abs(a.longitude - b.longitude) < 180 else { return .oversparse }
            let rows = abs(cell(latitude: a.latitude) - cell(latitude: b.latitude)) + 1
            let columns = abs(cell(longitude: a.longitude) - cell(longitude: b.longitude)) + 1
            // Divide before multiplying, then subtract before adding; no unchecked size arithmetic.
            let remaining = maximumIndexCells - memberships
            guard rows <= remaining / columns else { return .tooComplex }
            memberships += rows * columns
        }
        return nil
    }

    init(route: RouteTrack) {
        self.route = route
        let points = route.points
        guard Self.validationError(route) == nil else { return }
        for index in 0..<(points.count - 1) {
            if Task.isCancelled { cells.removeAll(); return }
            let a = points[index]
            let b = points[index + 1]
            let rows = Self.cell(latitude: min(a.latitude, b.latitude))...Self.cell(latitude: max(a.latitude, b.latitude))
            let columns = Self.cell(longitude: min(a.longitude, b.longitude))...Self.cell(longitude: max(a.longitude, b.longitude))
            for row in rows { for column in columns { cells[key(row, column), default: []].append(index) } }
        }
        isUsable = true
    }

    private static func cell(latitude: Double) -> Int { Int((latitude / cellLatitude).rounded(.down)) }
    private static func cell(longitude: Double) -> Int { Int((longitude / cellLongitude).rounded(.down)) }
    private func key(_ row: Int, _ column: Int) -> Int64 { Int64(row) << 32 ^ Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: column))) }

    /// The nearest route point within about 200 m, or nil. Ties go to the earliest place on the route.
    func project(latitude: Double, longitude: Double) -> Projection? {
        guard isUsable, latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        let row = Self.cell(latitude: latitude)
        let column = Self.cell(longitude: longitude)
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

// A distinct request identifier is needed even if the route is identical and only cruise speed changed.
struct BriefComputationGeneration {
    private var token: UInt64 = 0

    mutating func begin() -> UInt64 {
        token &+= 1
        return token
    }

    mutating func invalidate() { token &+= 1 }
    func isCurrent(_ candidate: UInt64) -> Bool { candidate == token }
}
