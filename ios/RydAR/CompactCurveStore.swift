import Foundation

/// Reads curves.rydc, the compact road file written by tools/compact (format notes in
/// tools/compact/README.md). It answers the same CurveStore calls as SQLiteCurveStore,
/// from one memory-mapped file with a tile directory instead of an SQLite B-tree.
///
/// What a curve carries here: id, county, road name, surface, radius, rounded deflection, the
/// marker point, a bounding box, and its line, rebuilt from a start point plus constant-curvature
/// arcs. Fields the app only used to decide canWarn come back empty, because the builder
/// leaves out every curve that fails canWarn. Rebuilt lines stay within the builder's
/// tolerance (0.5 m by default) of the source line.
final class CompactCurveStore: CurveStore {
    static let defaultsKey = "rydar.compactCurves"

    /// Turned on from a debug build or a test with UserDefaults.standard.set(true, forKey:).
    /// Off means the shipping SQLite file is used, exactly as before.
    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    static func bundleURL() -> URL? {
        Bundle.main.url(forResource: "curves", withExtension: "rydc")
    }

    /// The compact file in the app bundle. Throws if it is missing or unreadable.
    static func openBundled() throws -> CompactCurveStore {
        guard let url = bundleURL() else { throw CurveDatabaseError.missingBundle }
        return try CompactCurveStore(fileURL: url)
    }

    private struct Group {
        var prefix: String
        var county: String
        var minLat: Double
        var maxLat: Double
        var minLon: Double
        var maxLon: Double
        var count: Int
    }

    private struct Decoded {
        var group = 0
        var a = 0
        var b = 0
        var nameIndex = 0
        var paved = false
        var radiusFeet = 0.0
        var deflection = 0.0
        var markerFraction = 0.0
        var lats: [Double] = []
        var lons: [Double] = []
    }

    private struct SearchIndex {
        var keys: [String] = []
        var start: [Int] = []
        var count: [Int] = []
        var refs: [UInt32] = []
        var ids: [UInt64] = []
        var idRefs: [UInt32] = []
    }

    private static let posBits = 14
    private static let headingBits = 10
    private static let markerBits = 8
    private static let metersPerDegreeLatitude = 111_320.0
    private static let stepMeters = 5.0

    private let data: Data
    private let lock = NSLock()
    private var searchIndex: SearchIndex?

    private let tileDegrees: Double
    private let extentLatitude: Double
    private let extentLongitude: Double
    private let lengthUnit: Double
    private let turnUnit: Double
    private let radiusUnit: Double
    private let groups: [Group]
    private let nameOffsets: [Int]
    private let nameSection: Int
    private let tileKeys: [UInt32]
    private let tileCounts: [Int32]
    private let tileOffsets: [Int]
    private let tileNameBase: [Int32]
    private let tileFirstGroup: [Int32]
    private let tileFirstA: [Int32]
    private let tileFirstB: [Int32]
    let curveCount: Int

    init(fileURL: URL) throws {
        let data = try Data(contentsOf: fileURL, options: .alwaysMapped)
        self.data = data
        let parsed: Parsed? = data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            return Self.parse(base, count: raw.count)
        }
        guard let parsed else { throw CurveDatabaseError.invalidCurveFile }
        tileDegrees = parsed.tileDegrees
        extentLatitude = parsed.extentLatitude
        extentLongitude = parsed.extentLongitude
        lengthUnit = parsed.lengthUnit
        turnUnit = parsed.turnUnit
        radiusUnit = parsed.radiusUnit
        groups = parsed.groups
        nameOffsets = parsed.nameOffsets
        nameSection = parsed.nameSection
        tileKeys = parsed.tileKeys
        tileCounts = parsed.tileCounts
        tileOffsets = parsed.tileOffsets
        tileNameBase = parsed.tileNameBase
        tileFirstGroup = parsed.tileFirstGroup
        tileFirstA = parsed.tileFirstA
        tileFirstB = parsed.tileFirstB
        curveCount = parsed.curveCount
    }

    // MARK: CurveStore

    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] {
        guard radiusMeters > 0, latitude.isFinite, longitude.isFinite else { return [] }
        let span = Geo.degreeSpan(latitude: latitude, radiusMeters: radiusMeters)
        let found = collect(
            minLatitude: latitude - span.latitude,
            maxLatitude: latitude + span.latitude,
            minLongitude: longitude - span.longitude,
            maxLongitude: longitude + span.longitude,
            limit: Int.max,
            includeCoordinates: true
        )
        return found.filter {
            Geo.distanceToCurve(latitude: latitude, longitude: longitude, curve: $0) <= radiusMeters
        }
    }

    func curves(
        minLatitude: Double,
        maxLatitude: Double,
        minLongitude: Double,
        maxLongitude: Double,
        limit: Int,
        includeCoordinates: Bool
    ) -> [Curve] {
        guard limit > 0, minLatitude <= maxLatitude, minLongitude <= maxLongitude else { return [] }
        return collect(
            minLatitude: minLatitude,
            maxLatitude: maxLatitude,
            minLongitude: minLongitude,
            maxLongitude: maxLongitude,
            limit: limit,
            includeCoordinates: includeCoordinates
        )
    }

    func counties() -> [CurveCounty] {
        var merged: [String: CurveCounty] = [:]
        for group in groups where group.count > 0 {
            if var existing = merged[group.county] {
                existing.minLatitude = min(existing.minLatitude, group.minLat)
                existing.maxLatitude = max(existing.maxLatitude, group.maxLat)
                existing.minLongitude = min(existing.minLongitude, group.minLon)
                existing.maxLongitude = max(existing.maxLongitude, group.maxLon)
                existing.count += group.count
                merged[group.county] = existing
            } else {
                merged[group.county] = CurveCounty(
                    name: group.county,
                    minLatitude: group.minLat,
                    maxLatitude: group.maxLat,
                    minLongitude: group.minLon,
                    maxLongitude: group.maxLon,
                    count: group.count
                )
            }
        }
        return merged.values.sorted { $0.name < $1.name }
    }

    func curve(id: String) -> Curve? {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let a = Int(parts[1]), let b = Int(parts[2]) else { return nil }
        guard a >= 0, b >= 0, a < Self.idLimit, b < Self.idLimit,
              let group = groups.firstIndex(where: { $0.prefix == String(parts[0]) }),
              let index = ensureSearchIndex() else { return nil }
        let key = Self.idKey(group: group, a: a, b: b)
        var low = 0
        var high = index.ids.count
        while low < high {
            let middle = (low + high) / 2
            if index.ids[middle] < key { low = middle + 1 } else { high = middle }
        }
        guard low < index.ids.count, index.ids[low] == key else { return nil }
        let ref = index.idRefs[low]
        return data.withUnsafeBytes { raw -> Curve? in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var full: Curve?
            var position = 0
            decodeTile(Int(ref >> 12), base: base, geometry: true) { record in
                if position == Int(ref & 0xFFF) { full = self.makeCurve(record, base: base, includeCoordinates: true) }
                position += 1
            }
            return full
        }
    }

    private static let idLimit = 1 << 24

    private static func idKey(group: Int, a: Int, b: Int) -> UInt64 {
        UInt64(group) << 48 | UInt64(a) << 24 | UInt64(b)
    }

    /// Builds the road-name list and the id lookup once, in one pass over the file. Safe to call
    /// off the main thread. curve(id:) and searchRoads build it on first use if nobody has.
    func warmSearchIndex() {
        _ = ensureSearchIndex()
    }

    func searchRoads(_ query: String, limit: Int) -> [Curve] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: "_", with: "")
        guard needle.count >= 2, limit > 0, let index = ensureSearchIndex() else { return [] }
        var refs: [UInt32] = []
        outer: for key in index.keys.indices where index.keys[key].contains(needle) {
            let begin = index.start[key]
            for position in begin..<(begin + index.count[key]) {
                refs.append(index.refs[position])
                if refs.count == limit { break outer }
            }
        }
        return data.withUnsafeBytes { raw -> [Curve] in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return [] }
            var found: [Curve] = []
            for ref in refs {
                let tile = Int(ref >> 12)
                let wantedIndex = Int(ref & 0xFFF)
                var position = 0
                decodeTile(tile, base: base, geometry: true) { record in
                    if position == wantedIndex {
                        found.append(self.makeCurve(record, base: base, includeCoordinates: false))
                    }
                    position += 1
                }
            }
            return found
        }
    }

    // MARK: Lookup

    private func collect(
        minLatitude: Double,
        maxLatitude: Double,
        minLongitude: Double,
        maxLongitude: Double,
        limit: Int,
        includeCoordinates: Bool
    ) -> [Curve] {
        func tileIndex(_ degrees: Double) -> Int? {
            Int(exactly: (degrees / tileDegrees).rounded(.down))
        }
        guard let south = tileIndex(minLatitude - extentLatitude + 90),
              let north = tileIndex(maxLatitude + extentLatitude + 90),
              let west = tileIndex(minLongitude - extentLongitude + 180),
              let east = tileIndex(maxLongitude + extentLongitude + 180) else { return [] }
        let latLow = max(0, south), latHigh = min(65_535, north)
        let lonLow = max(0, west), lonHigh = min(65_535, east)
        guard latLow <= latHigh, latHigh - latLow < 2_000, lonLow <= lonHigh else { return [] }
        return data.withUnsafeBytes { raw -> [Curve] in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return [] }
            var found: [Curve] = []
            var lastRow: Int?
            for row in latLow...latHigh {
                if let lastRow, row > lastRow { break }
                let highKey = UInt32((row << 16) | lonHigh)
                var tile = lowerBound(UInt32((row << 16) | lonLow))
                while tile < tileKeys.count, tileKeys[tile] <= highKey {
                    decodeTile(tile, base: base, geometry: true) { record in
                        guard let lowLat = record.lats.min(), let highLat = record.lats.max(),
                              let lowLon = record.lons.min(), let highLon = record.lons.max(),
                              lowLat <= maxLatitude, highLat >= minLatitude,
                              lowLon <= maxLongitude, highLon >= minLongitude else { return }
                        found.append(self.makeCurve(record, base: base, includeCoordinates: includeCoordinates))
                    }
                    tile += 1
                }
                // Tiles use the start point, but results sort by minimum latitude. Once we have
                // enough, finish the rows whose curves can still reach back into this row.
                if lastRow == nil, found.count >= limit {
                    lastRow = row + Int(ceil(extentLatitude / tileDegrees))
                }
            }
            found.sort { ($0.minLatitude, $0.id) < ($1.minLatitude, $1.id) }
            return found.count > limit ? Array(found.prefix(limit)) : found
        }
    }

    private func lowerBound(_ key: UInt32) -> Int {
        var low = 0
        var high = tileKeys.count
        while low < high {
            let middle = (low + high) / 2
            if tileKeys[middle] < key { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private func ensureSearchIndex() -> SearchIndex? {
        lock.lock()
        if let ready = searchIndex {
            lock.unlock()
            return ready
        }
        lock.unlock()
        let built: SearchIndex? = data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var entries: [(name: Int32, group: Int32, a: Int32, b: Int32, ref: UInt32)] = []
            var idEntries: [(key: UInt64, ref: UInt32)] = []
            entries.reserveCapacity(curveCount)
            idEntries.reserveCapacity(curveCount)
            var nameKeys: [String?] = Array(repeating: nil, count: nameOffsets.count)
            for tile in tileKeys.indices {
                var position = 0
                decodeTile(tile, base: base, geometry: false) { record in
                    defer { position += 1 }
                    let ref = UInt32(tile << 12 | position)
                    if record.a >= 0, record.b >= 0, record.a < Self.idLimit, record.b < Self.idLimit {
                        idEntries.append((Self.idKey(group: record.group, a: record.a, b: record.b), ref))
                    }
                    if nameKeys[record.nameIndex] == nil {
                        nameKeys[record.nameIndex] = self.name(record.nameIndex, base: base).lowercased()
                    }
                    guard nameKeys[record.nameIndex] != "" else { return }
                    entries.append((Int32(record.nameIndex), Int32(record.group), Int32(record.a), Int32(record.b), ref))
                }
            }
            entries.sort {
                let left = nameKeys[Int($0.name)] ?? ""
                let right = nameKeys[Int($1.name)] ?? ""
                if left != right { return left < right }
                if $0.group != $1.group { return groups[Int($0.group)].prefix < groups[Int($1.group)].prefix }
                if $0.a != $1.a { return $0.a < $1.a }
                return $0.b < $1.b
            }
            var index = SearchIndex()
            idEntries.sort { $0.key < $1.key }
            index.ids = idEntries.map(\.key)
            index.idRefs = idEntries.map(\.ref)
            for entry in entries {
                let key = nameKeys[Int(entry.name)] ?? ""
                if index.keys.last != key {
                    index.keys.append(key)
                    index.start.append(index.refs.count)
                    index.count.append(0)
                }
                index.refs.append(entry.ref)
                index.count[index.count.count - 1] += 1
            }
            return index
        }
        guard let built else { return nil }
        lock.lock()
        if searchIndex == nil { searchIndex = built }
        let ready = searchIndex
        lock.unlock()
        return ready
    }

    // MARK: Decoding

    private func name(_ index: Int, base: UnsafePointer<UInt8>) -> String {
        guard index >= 0, index < nameOffsets.count else { return "" }
        var position = nameSection + nameOffsets[index]
        var length = 0
        var shift = 0
        while position < data.count {
            let byte = Int(base[position])
            position += 1
            length |= (byte & 0x7F) << shift
            if byte & 0x80 == 0 { break }
            shift += 7
        }
        guard position + length <= data.count else { return "" }
        return String(decoding: UnsafeBufferPointer(start: base + position, count: length), as: UTF8.self)
    }

    private func makeCurve(_ record: Decoded, base: UnsafePointer<UInt8>, includeCoordinates: Bool) -> Curve {
        let lats = record.lats
        let lons = record.lons
        var marker = (lat: lats[0], lon: lons[0])
        if lats.count > 1 {
            var cumulative = [0.0]
            let scale = Self.metersPerDegreeLatitude * cos(lats[0] * .pi / 180)
            for index in 1..<lats.count {
                let east = (lons[index] - lons[index - 1]) * scale
                let north = (lats[index] - lats[index - 1]) * Self.metersPerDegreeLatitude
                cumulative.append(cumulative[index - 1] + hypot(east, north))
            }
            let target = (cumulative.last ?? 0) * record.markerFraction
            var segment = 0
            while segment < lats.count - 2, cumulative[segment + 1] < target { segment += 1 }
            let span = cumulative[segment + 1] - cumulative[segment]
            let t = span > 1e-9 ? min(1, max(0, (target - cumulative[segment]) / span)) : 0
            marker = (
                lats[segment] + (lats[segment + 1] - lats[segment]) * t,
                lons[segment] + (lons[segment + 1] - lons[segment]) * t
            )
        }
        let group = groups[record.group]
        return Curve(
            id: "\(group.prefix)-\(record.a)-\(record.b)",
            county: group.county,
            roadName: name(record.nameIndex, base: base),
            surface: record.paved ? .paved : .unpaved,
            radiusFeet: record.radiusFeet,
            deflectionDegrees: record.deflection,
            qualityFlags: "",
            roadClass: "",
            roadDesign: "",
            closedLoop: false,
            latitude: marker.lat,
            longitude: marker.lon,
            minLatitude: lats.min() ?? marker.lat,
            maxLatitude: lats.max() ?? marker.lat,
            minLongitude: lons.min() ?? marker.lon,
            maxLongitude: lons.max() ?? marker.lon,
            coordinates: includeCoordinates ? zip(lons, lats).map { MapPoint(longitude: $0, latitude: $1) } : []
        )
    }

    /// Walks one tile's records in file order. With geometry false the arcs are parsed but not
    /// expanded into points, which is enough for id and name scans.
    private func decodeTile(
        _ tile: Int,
        base: UnsafePointer<UInt8>,
        geometry: Bool,
        _ visit: (Decoded) -> Void
    ) {
        var bits = RydcBits(base: base, count: data.count, bitPosition: tileOffsets[tile] * 8)
        let tileLatitude = Double(tileKeys[tile] >> 16) * tileDegrees - 90
        let tileLongitude = Double(tileKeys[tile] & 0xFFFF) * tileDegrees - 180
        let scale = Double(1 << Self.posBits)
        var group = Int(tileFirstGroup[tile])
        var idA = Int(tileFirstA[tile])
        var idB = Int(tileFirstB[tile])
        var nextNew = Int(tileNameBase[tile])
        var previousName = 0
        for index in 0..<Int(tileCounts[tile]) {
            if index > 0 {
                group += bits.signed(0)
                idA += bits.signed(0)
                idB += bits.signed(0)
            }
            var record = Decoded()
            let symbol = bits.expGolomb(0)
            if symbol == 0 {
                record.nameIndex = previousName
            } else if symbol == 1 {
                record.nameIndex = nextNew
                nextNew += 1
            } else {
                record.nameIndex = symbol - 2
            }
            previousName = record.nameIndex
            let latCode = bits.read(Self.posBits)
            let lonCode = bits.read(Self.posBits)
            let heading = bits.read(Self.headingBits)
            record.paved = bits.read(1) == 1
            record.radiusFeet = Double(bits.read(16)) * radiusUnit
            record.deflection = Double(bits.read(9))
            record.markerFraction = Double(bits.read(Self.markerBits)) / Double((1 << Self.markerBits) - 1)
            let pieceCount = bits.expGolomb(0) + 1
            record.group = group
            record.a = idA
            record.b = idB
            if bits.overrun || group < 0 || group >= groups.count || pieceCount > 10_000 { return }
            var pieces: [(length: Double, turn: Double)] = []
            if geometry { pieces.reserveCapacity(pieceCount) }
            for _ in 0..<pieceCount {
                let lengthCode = bits.expGolomb(3)
                let turnCode = bits.signed(3)
                if geometry {
                    pieces.append((Double(lengthCode) * lengthUnit, Double(turnCode) * turnUnit * .pi / 180))
                }
            }
            if bits.overrun { return }
            if geometry {
                let startLat = tileLatitude + Double(latCode) * tileDegrees / scale
                let startLon = tileLongitude + Double(lonCode) * tileDegrees / scale
                expand(startLat: startLat, startLon: startLon, heading: heading, pieces: pieces, into: &record)
            }
            visit(record)
        }
    }

    private func expand(
        startLat: Double,
        startLon: Double,
        heading: Int,
        pieces: [(length: Double, turn: Double)],
        into record: inout Decoded
    ) {
        let lonScale = Self.metersPerDegreeLatitude * cos(startLat * .pi / 180)
        var theta = Double(heading) * (2 * Double.pi / Double(1 << Self.headingBits))
        var x = 0.0
        var y = 0.0
        record.lats = [startLat]
        record.lons = [startLon]
        for piece in pieces {
            if piece.length == 0 {
                theta += piece.turn
                continue
            }
            let steps = max(1, Int((piece.length / Self.stepMeters + 0.5).rounded(.down)))
            let originX = x
            let originY = y
            for step in 1...steps {
                let s = piece.length * Double(step) / Double(steps)
                if abs(piece.turn) < 1e-9 {
                    x = originX + s * sin(theta)
                    y = originY + s * cos(theta)
                } else {
                    let curvature = piece.turn / piece.length
                    x = originX + (cos(theta) - cos(theta + curvature * s)) / curvature
                    y = originY + (sin(theta + curvature * s) - sin(theta)) / curvature
                }
                record.lons.append(startLon + x / lonScale)
                record.lats.append(startLat + y / Self.metersPerDegreeLatitude)
            }
            theta += piece.turn
        }
    }

    // MARK: Header

    private struct Parsed {
        var tileDegrees = 0.0
        var extentLatitude = 0.0
        var extentLongitude = 0.0
        var lengthUnit = 0.0
        var turnUnit = 0.0
        var radiusUnit = 0.0
        var groups: [Group] = []
        var nameOffsets: [Int] = []
        var nameSection = 0
        var tileKeys: [UInt32] = []
        var tileCounts: [Int32] = []
        var tileOffsets: [Int] = []
        var tileNameBase: [Int32] = []
        var tileFirstGroup: [Int32] = []
        var tileFirstA: [Int32] = []
        var tileFirstB: [Int32] = []
        var curveCount = 0
    }

    private static func parse(_ base: UnsafePointer<UInt8>, count: Int) -> Parsed? {
        guard count >= 64, base[0] == 0x52, base[1] == 0x59, base[2] == 0x44, base[3] == 0x43, base[4] == 1 else {
            return nil
        }
        func u16(_ at: Int) -> Int { Int(base[at]) | Int(base[at + 1]) << 8 }
        func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
        func i32(_ at: Int) -> Int { Int(Int32(truncatingIfNeeded: u32(at))) }
        guard Int(base[5]) == posBits, Int(base[6]) == headingBits, Int(base[7]) == markerBits else { return nil }
        var parsed = Parsed()
        parsed.tileDegrees = Double(u16(8)) / 1e4
        let groupCount = u16(10)
        parsed.curveCount = u32(12)
        let tileCount = u32(16)
        let nameCount = u32(20)
        parsed.extentLatitude = Double(u32(24)) / 1e6
        parsed.extentLongitude = Double(u32(28)) / 1e6
        parsed.lengthUnit = Double(u32(32)) / 1000
        parsed.turnUnit = Double(u32(36)) / 1000
        parsed.radiusUnit = Double(u32(40)) / 1000
        let groupsAt = u32(44)
        let namesAt = u32(48)
        let directoryAt = u32(52)
        let tilesAt = u32(56)
        guard parsed.tileDegrees > 0, groupsAt < count, namesAt < count, directoryAt < count, tilesAt <= count else {
            return nil
        }

        func varint(_ position: inout Int) -> Int {
            var value = 0
            var shift = 0
            while position < count {
                let byte = Int(base[position])
                position += 1
                value |= (byte & 0x7F) << shift
                if byte & 0x80 == 0 { break }
                shift += 7
            }
            return value
        }
        func string(_ position: inout Int) -> String {
            let length = varint(&position)
            guard position + length <= count else { return "" }
            defer { position += length }
            return String(decoding: UnsafeBufferPointer(start: base + position, count: length), as: UTF8.self)
        }

        var position = groupsAt
        for _ in 0..<groupCount {
            let prefix = string(&position)
            let county = string(&position)
            guard position + 20 <= count else { return nil }
            parsed.groups.append(Group(
                prefix: prefix,
                county: county,
                minLat: Double(i32(position)) / 1e6,
                maxLat: Double(i32(position + 4)) / 1e6,
                minLon: Double(i32(position + 8)) / 1e6,
                maxLon: Double(i32(position + 12)) / 1e6,
                count: u32(position + 16)
            ))
            position += 20
        }
        position = namesAt
        parsed.nameSection = namesAt
        parsed.nameOffsets.reserveCapacity(nameCount)
        for _ in 0..<nameCount {
            parsed.nameOffsets.append(position - namesAt)
            let length = varint(&position)
            position += length
            guard position <= count else { return nil }
        }
        var bits = RydcBits(base: base, count: count, bitPosition: directoryAt * 8)
        var key = 0
        var byteOffset = tilesAt
        var nameBase = 0
        var first = (group: 0, a: 0, b: 0)
        parsed.tileKeys.reserveCapacity(tileCount)
        for _ in 0..<tileCount {
            key += bits.expGolomb(4)
            let tileCurves = bits.expGolomb(0) + 1
            let length = bits.expGolomb(4)
            let newNames = bits.expGolomb(0)
            first.group += bits.signed(0)
            first.a += bits.signed(4)
            first.b += bits.signed(4)
            if bits.overrun || byteOffset + length > count || tileCurves > 4_000 { return nil }
            parsed.tileKeys.append(UInt32(truncatingIfNeeded: key))
            parsed.tileCounts.append(Int32(tileCurves))
            parsed.tileOffsets.append(byteOffset)
            parsed.tileNameBase.append(Int32(nameBase))
            parsed.tileFirstGroup.append(Int32(first.group))
            parsed.tileFirstA.append(Int32(first.a))
            parsed.tileFirstB.append(Int32(first.b))
            byteOffset += length
            nameBase += newNames
        }
        return parsed
    }
}

extension CompactCurveStore: @unchecked Sendable {}

/// Reads the pack's bit stream, most significant bit first. Reading past the end sets overrun
/// and returns zeros, so a damaged file ends a tile instead of trapping.
private struct RydcBits {
    let base: UnsafePointer<UInt8>
    let count: Int
    var bitPosition: Int
    var overrun = false

    init(base: UnsafePointer<UInt8>, count: Int, bitPosition: Int) {
        self.base = base
        self.count = count
        self.bitPosition = bitPosition
    }

    mutating func read(_ width: Int) -> Int {
        var value = 0
        var left = width
        while left > 0 {
            let byteIndex = bitPosition >> 3
            guard byteIndex < count else {
                overrun = true
                return 0
            }
            let available = 8 - (bitPosition & 7)
            let take = min(available, left)
            let shift = available - take
            value = (value << take) | ((Int(base[byteIndex]) >> shift) & ((1 << take) - 1))
            bitPosition += take
            left -= take
        }
        return value
    }

    mutating func expGolomb(_ k: Int) -> Int {
        var zeros = 0
        while read(1) == 0 {
            zeros += 1
            if overrun || zeros > 40 {
                overrun = true
                return 0
            }
        }
        let tail = read(zeros + k)
        return ((1 << (zeros + k)) | tail) - (1 << k)
    }

    mutating func signed(_ k: Int) -> Int {
        let raw = expGolomb(k)
        return raw & 1 == 0 ? raw >> 1 : -((raw + 1) >> 1)
    }
}

/// Offline national coverage keeps the bundled Arkansas store and ignores separately installed state packs.
enum BundledCurveStore {
    static func open(
        defaults: UserDefaults = .standard,
        packs: StatePackStore? = StatePackStore.shared,
        sharingNationalIndexFrom source: (any CurveStore)? = nil
    ) throws -> any CurveStore {
        let offline: RydUStore?
        if OfflineUSFlag.isEnabled(defaults) {
            if let prior = (source as? OfflineNationalCurveStore)?.national as? RydUStore {
                offline = prior.isolatedSibling()
            } else {
                offline = try? RydUStore.openBundled()
            }
        } else {
            offline = nil
        }
        let bundled: any CurveStore
        if CompactCurveStore.isEnabled, let compact = try? CompactCurveStore.openBundled() {
            bundled = compact
        } else {
            bundled = try SQLiteCurveStore.openBundled()
        }
        if let offline, let arkansas = CoverageRegion.bundled {
            return OfflineNationalCurveStore(arkansas: bundled, national: offline, arkansasRegion: arkansas)
        }
        return compose(bundled: bundled, defaults: defaults, packs: packs)
    }

    /// Multi-state coverage: installed state packs join the bundled store, including packs installed
    /// later. With the flag off this returns `bundled` itself.
    static func compose(
        bundled: any CurveStore,
        defaults: UserDefaults = .standard,
        packs: StatePackStore? = StatePackStore.shared
    ) -> any CurveStore {
        guard MultiStateFlag.isEnabled(defaults), let packs else { return bundled }
        return MultiStateCurveStore(primary: bundled, packs: packs)
    }
}
