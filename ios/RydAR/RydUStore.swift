import Foundation

/// Off keeps the shipping behavior. On reads the whole United States from one bundled file (us.rydu, format in
/// tools/rydu/README.md and docs/OFFLINE_US.md), with no state downloads. The shipped default is the one constant below.
enum OfflineUSFlag {
    static let defaultsKey = "rydar.offlineUS"
    static let defaultEnabled = true

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultEnabled
    }

    /// On and a readable file is in the bundle (its header and outlines parse): every state is already in the app, so state packs, their prompts and their
    /// downloads stay out of the way and the copy is US-wide. This is the one question the rest of the app asks.
    static func isActive(_ defaults: UserDefaults = .standard) -> Bool {
        isEnabled(defaults) && RydUStore.bundledCoverage != nil
    }
}

/// Reads us.rydu. It answers the same CurveStore calls as SQLiteCurveStore from one memory-mapped file:
/// a directory of blocks (a few dozen curves each, in map order) with their bounding boxes, and for each block an
/// entropy-coded stream that decodes on its own (RydUCodec.swift). A query decodes only the blocks whose boxes meet it.
///
/// A curve here carries exactly what the app reads: id, county, road name, surface, radius, rounded deflection,
/// the marker point, and its line, which is the stored polyline exactly (1e-5 degree lattice). Fields that only
/// decided canWarn come back empty because the builder leaves out every curve that fails canWarn.
final class RydUStore: CurveStore {
    static func bundleURL() -> URL? {
        Bundle.main.url(forResource: "us", withExtension: "rydu")
    }

    static func openBundled() throws -> RydUStore {
        guard let url = bundleURL() else { throw CurveDatabaseError.missingBundle }
        return try RydUStore(fileURL: url)
    }

    /// The outlines the file carries, read once without opening the rest. Nil when there is no bundled file.
    static let bundledCoverage: CoverageRegion? = {
        guard let url = bundleURL(), let data = try? Data(contentsOf: url, options: .alwaysMapped),
              let layout = Layout(data: data) else { return nil }
        guard let national = layout.coverage(in: data), let arkansas = CoverageRegion.bundled else { return nil }
        return national.merged(with: arkansas)
    }()

    private struct Group {
        var prefix: String
        var county: String
        var minLat: Double
        var maxLat: Double
        var minLon: Double
        var maxLon: Double
        var count: Int
    }

    private final class DecodedBlock {
        let curves: [RydUCurve]
        init(curves: [RydUCurve]) { self.curves = curves }
    }

    /// The fixed header and section table. Parsing it is all the coverage lookup needs.
    struct Layout {
        static let magic: [UInt8] = Array("RYDU".utf8)
        static let version: UInt8 = 1
        static let headerSize = 128
        static let sectionCount = 9
        var curves = 0
        var blocks = 0
        var groups = 0
        var names = 0
        var dictionaryWords = 0
        var namesPerStream = 0
        var wordsPerStream = 0
        var exactRadius = false
        var sections: [(offset: Int, length: Int)] = []

        init?(data: Data) {
            guard data.count >= Self.headerSize else { return nil }
            let ok: Bool = data.withUnsafeBytes { raw in
                let b = raw.bindMemory(to: UInt8.self)
                guard Array(b[0..<4]) == Self.magic, b[4] == Self.version, b[5] <= 1 else { return false }
                exactRadius = b[5] == 1
                func u32(_ at: Int) -> Int { Int(b[at]) | Int(b[at + 1]) << 8 | Int(b[at + 2]) << 16 | Int(b[at + 3]) << 24 }
                curves = u32(8)
                blocks = u32(12)
                groups = u32(16)
                names = u32(20)
                for s in 0..<Self.sectionCount {
                    sections.append((u32(24 + s * 8), u32(28 + s * 8)))
                }
                dictionaryWords = u32(24 + Self.sectionCount * 8)
                namesPerStream = u32(28 + Self.sectionCount * 8)
                wordsPerStream = u32(32 + Self.sectionCount * 8)
                return sections.allSatisfy { $0.offset >= Self.headerSize && $0.offset + $0.length <= data.count }
                    && namesPerStream > 0 && wordsPerStream > 0
            }
            if !ok { return nil }
        }

        func coverage(in data: Data) -> CoverageRegion? {
            let section = sections[8]
            guard section.length > 0 else { return nil }
            return data.withUnsafeBytes { raw -> CoverageRegion? in
                let bytes = UnsafeBufferPointer(rebasing: raw.bindMemory(to: UInt8.self)[section.offset..<(section.offset + section.length)])
                var reader = RydUBitReader(bytes: bytes)
                let ringCount = reader.gamma()
                var rings: [[Double]] = []
                for _ in 0..<ringCount {
                    let points = reader.gamma() + 3
                    var flat: [Double] = []
                    var x = 0
                    var y = 0
                    for _ in 0..<points {
                        x += reader.signed()
                        y += reader.signed()
                        flat.append(Double(x) / 1000)
                        flat.append(Double(y) / 1000)
                    }
                    rings.append(flat)
                }
                return CoverageRegion.from(flatRings: rings)
            }
        }
    }

    private let data: Data
    private let layout: Layout
    private let params: RydUParams
    private let groups: [Group]
    private let blockOffset: [Int]
    private let blockCount: [Int32]
    private let blockNameBase: [Int32]
    private let blockMinGroup: [Int32]
    private let blockMaxGroup: [Int32]
    private let blockMinX: [Int32]
    private let blockMaxX: [Int32]
    private let blockMinY: [Int32]
    private let blockMaxY: [Int32]
    /// Conservative bounds of each run of `pageSize` consecutive blocks (min of their mins, max of their maxes), so a
    /// rectangle query skips whole pages that no block in them could meet. Derived at open; the file format is unchanged.
    private static let pageSize = 64
    private let pageMinX: [Int32]
    private let pageMaxX: [Int32]
    private let pageMinY: [Int32]
    private let pageMaxY: [Int32]
    private let wordOffset: [Int]
    private let nameOffset: [Int]
    private let nameStreamFirstBlock: [Int]
    private let cache = NSCache<NSNumber, DecodedBlock>()
    private let lock = NSLock()
    /// Which block each curve of a decoded block lives in, so curve(id:) for a curve the app has just seen (a map tap, a
    /// debrief row, a pass from this trip) decodes one block instead of scanning the county. Keyed by group, zone and index.
    private var blockOfCurve: [UInt64: Int32] = [:]
    private var memoizedBlocks = Set<Int>()
    private let blockOfCurveLimit = 400_000
    private var wordStreams: [Int: [String]] = [:]
    private var nameStreams: [Int: [(words: [Int], firstBlock: Int)]] = [:]
    private var lowerWords: [String]?
    var curveCount: Int { layout.curves }

    init(fileURL: URL) throws {
        let data = try Data(contentsOf: fileURL, options: .alwaysMapped)
        guard let layout = Layout(data: data) else { throw CurveDatabaseError.invalidCurveFile }
        self.data = data
        self.layout = layout
        let parsed: (RydUParams, [Group])? = data.withUnsafeBytes { raw in
            let b = raw.bindMemory(to: UInt8.self)
            func i32(_ at: Int) -> Int { Int(Int32(truncatingIfNeeded: Int(b[at]) | Int(b[at + 1]) << 8 | Int(b[at + 2]) << 16 | Int(b[at + 3]) << 24)) }
            let p = layout.sections[0]
            let contexts = RydUParams.contextCount
            let bitmapLength = (contexts + 7) / 8
            guard p.length >= bitmapLength + RydUParams.weightCount * 4 + RydUParams.cosCount * 4 else { return nil }
            var priors = [UInt16](repeating: 32768, count: contexts)
            var cursor = p.offset + bitmapLength
            for t in 0..<contexts where b[p.offset + (t >> 3)] & UInt8(1 << (t & 7)) != 0 {
                guard cursor + 2 <= p.offset + p.length else { return nil }
                priors[t] = UInt16(b[cursor]) | UInt16(b[cursor + 1]) << 8
                cursor += 2
            }
            guard p.offset + p.length - cursor == RydUParams.weightCount * 4 + RydUParams.cosCount * 4 else { return nil }
            var weights: [Int32] = []
            for _ in 0..<RydUParams.weightCount { weights.append(Int32(i32(cursor))); cursor += 4 }
            var cosines: [Int32] = []
            for _ in 0..<RydUParams.cosCount { cosines.append(Int32(i32(cursor))); cursor += 4 }
            let g = layout.sections[1]
            var position = g.offset
            func varint() -> Int {
                var shift = 0
                var value = 0
                while position < g.offset + g.length {
                    let byte = Int(b[position]); position += 1
                    value |= (byte & 127) << shift
                    if byte < 128 { break }
                    shift += 7
                }
                return value
            }
            func string() -> String {
                let n = varint()
                defer { position += n }
                guard position + n <= g.offset + g.length else { return "" }
                return String(decoding: b[position..<(position + n)], as: UTF8.self)
            }
            var groups: [Group] = []
            for _ in 0..<layout.groups {
                let prefix = string()
                let county = string()
                guard position + 20 <= g.offset + g.length else { return nil }
                let minY = i32(position), maxY = i32(position + 4), minX = i32(position + 8), maxX = i32(position + 12), count = i32(position + 16)
                position += 20
                groups.append(Group(prefix: prefix, county: county, minLat: Double(minY) / 1e5, maxLat: Double(maxY) / 1e5,
                                    minLon: Double(minX) / 1e5, maxLon: Double(maxX) / 1e5, count: count))
            }
            return (RydUParams(priors: priors, weights: weights, cosQ: cosines), groups)
        }
        guard let parsed else { throw CurveDatabaseError.invalidCurveFile }
        var parsedParams = parsed.0
        parsedParams.exactRadius = layout.exactRadius
        params = parsedParams
        groups = parsed.1

        var offsets = [Int](repeating: 0, count: layout.blocks + 1)
        var counts = [Int32](repeating: 0, count: layout.blocks)
        var nameBases = [Int32](repeating: 0, count: layout.blocks)
        var minGroups = [Int32](repeating: 0, count: layout.blocks)
        var maxGroups = [Int32](repeating: 0, count: layout.blocks)
        var minXs = [Int32](repeating: 0, count: layout.blocks)
        var maxXs = [Int32](repeating: 0, count: layout.blocks)
        var minYs = [Int32](repeating: 0, count: layout.blocks)
        var maxYs = [Int32](repeating: 0, count: layout.blocks)
        let dir = layout.sections[6]
        data.withUnsafeBytes { raw in
            var reader = RydUBitReader(bytes: UnsafeBufferPointer(rebasing: raw.bindMemory(to: UInt8.self)[dir.offset..<(dir.offset + dir.length)]))
            var nameBase = 0, minGroup = 0, minX = 0, minY = 0
            for b in 0..<layout.blocks {
                offsets[b + 1] = offsets[b] + reader.gamma()
                counts[b] = Int32(reader.gamma() + 1)
                nameBase += reader.gamma()
                minGroup += reader.signed()
                let maxGroup = minGroup + reader.gamma()
                minX += reader.signed()
                minY += reader.signed()
                let maxX = minX + reader.gamma()
                let maxY = minY + reader.gamma()
                nameBases[b] = Int32(nameBase)
                minGroups[b] = Int32(minGroup); maxGroups[b] = Int32(maxGroup)
                minXs[b] = Int32(minX); maxXs[b] = Int32(maxX)
                minYs[b] = Int32(minY); maxYs[b] = Int32(maxY)
            }
        }
        blockOffset = offsets
        blockCount = counts
        blockNameBase = nameBases
        blockMinGroup = minGroups
        blockMaxGroup = maxGroups
        blockMinX = minXs
        blockMaxX = maxXs
        blockMinY = minYs
        blockMaxY = maxYs
        let pages = (layout.blocks + Self.pageSize - 1) / Self.pageSize
        var pMinX = [Int32](repeating: .max, count: pages), pMaxX = [Int32](repeating: .min, count: pages)
        var pMinY = [Int32](repeating: .max, count: pages), pMaxY = [Int32](repeating: .min, count: pages)
        for b in 0..<layout.blocks {
            let page = b / Self.pageSize
            pMinX[page] = min(pMinX[page], minXs[b]); pMaxX[page] = max(pMaxX[page], maxXs[b])
            pMinY[page] = min(pMinY[page], minYs[b]); pMaxY[page] = max(pMaxY[page], maxYs[b])
        }
        pageMinX = pMinX; pageMaxX = pMaxX; pageMinY = pMinY; pageMaxY = pMaxY

        let wordStreamCount = (layout.dictionaryWords + layout.wordsPerStream - 1) / layout.wordsPerStream
        let nameStreamCount = (layout.names + layout.namesPerStream - 1) / layout.namesPerStream
        var wordOffsets = [Int](repeating: 0, count: wordStreamCount + 1)
        let wi = layout.sections[2]
        data.withUnsafeBytes { raw in
            var reader = RydUBitReader(bytes: UnsafeBufferPointer(rebasing: raw.bindMemory(to: UInt8.self)[wi.offset..<(wi.offset + wi.length)]))
            for s in 0..<wordStreamCount { wordOffsets[s + 1] = wordOffsets[s] + reader.gamma() }
        }
        wordOffset = wordOffsets
        var nameOffsets = [Int](repeating: 0, count: nameStreamCount + 1)
        var firstBlocks = [Int](repeating: 0, count: nameStreamCount)
        let ni = layout.sections[4]
        data.withUnsafeBytes { raw in
            var reader = RydUBitReader(bytes: UnsafeBufferPointer(rebasing: raw.bindMemory(to: UInt8.self)[ni.offset..<(ni.offset + ni.length)]))
            for s in 0..<nameStreamCount {
                nameOffsets[s + 1] = nameOffsets[s] + reader.gamma()
                firstBlocks[s] = reader.gamma()
            }
        }
        nameOffset = nameOffsets
        nameStreamFirstBlock = firstBlocks
        cache.countLimit = 96
    }

    // MARK: CurveStore

    private init(sharingImmutableIndex source: RydUStore) {
        self.data = source.data
        self.layout = source.layout
        self.params = source.params
        self.groups = source.groups
        self.blockOffset = source.blockOffset
        self.blockCount = source.blockCount
        self.blockNameBase = source.blockNameBase
        self.blockMinGroup = source.blockMinGroup
        self.blockMaxGroup = source.blockMaxGroup
        self.blockMinX = source.blockMinX
        self.blockMaxX = source.blockMaxX
        self.blockMinY = source.blockMinY
        self.blockMaxY = source.blockMaxY
        self.pageMinX = source.pageMinX
        self.pageMaxX = source.pageMaxX
        self.pageMinY = source.pageMinY
        self.pageMaxY = source.pageMaxY
        self.wordOffset = source.wordOffset
        self.nameOffset = source.nameOffset
        self.nameStreamFirstBlock = source.nameStreamFirstBlock
        cache.countLimit = 96
    }

    /// Same immutable mapped index, independent query caches and locks.
    func isolatedSibling() -> RydUStore { RydUStore(sharingImmutableIndex: self) }

    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] {
        guard radiusMeters > 0, latitude.isFinite, longitude.isFinite else { return [] }
        let span = Geo.degreeSpan(latitude: latitude, radiusMeters: radiusMeters)
        let found = collect(
            minLatitude: latitude - span.latitude, maxLatitude: latitude + span.latitude,
            minLongitude: longitude - span.longitude, maxLongitude: longitude + span.longitude,
            limit: Int.max, includeCoordinates: true
        )
        return found
            .filter { Geo.distanceToCurve(latitude: latitude, longitude: longitude, curve: $0) <= radiusMeters }
            .sorted {
                let a = ($0.minLatitude, $0.maxLatitude, $0.minLongitude, $0.maxLongitude)
                let b = ($1.minLatitude, $1.maxLatitude, $1.minLongitude, $1.maxLongitude)
                if a != b { return a < b }
                return $0.id.compare($1.id, options: [.numeric, .literal]) == .orderedAscending
            }
    }

    func curves(minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double, limit: Int, includeCoordinates: Bool) -> [Curve] {
        guard limit > 0, minLatitude <= maxLatitude, minLongitude <= maxLongitude else { return [] }
        return collect(minLatitude: minLatitude, maxLatitude: maxLatitude, minLongitude: minLongitude, maxLongitude: maxLongitude,
                       limit: limit, includeCoordinates: includeCoordinates)
    }

    func counties() -> [CurveCounty] {
        var merged: [String: CurveCounty] = [:]
        for group in groups where group.count > 0 {
            let state = StateDirectory.name(countyFIPS: group.prefix)
            let key = "\(state ?? "")/\(group.county)"
            if var existing = merged[key] {
                existing.minLatitude = min(existing.minLatitude, group.minLat)
                existing.maxLatitude = max(existing.maxLatitude, group.maxLat)
                existing.minLongitude = min(existing.minLongitude, group.minLon)
                existing.maxLongitude = max(existing.maxLongitude, group.maxLon)
                existing.count += group.count
                merged[key] = existing
            } else {
                merged[key] = CurveCounty(name: group.county, minLatitude: group.minLat, maxLatitude: group.maxLat,
                                          minLongitude: group.minLon, maxLongitude: group.maxLon, count: group.count,
                                          state: state)
            }
        }
        return merged.values.sorted { ($0.state ?? "", $0.name) < ($1.state ?? "", $1.name) }
    }

    /// The outlines of covered places stored in the file.
    func coverage() -> CoverageRegion? { layout.coverage(in: data) }

    private static func curveKey(group: Int, zone: Int, index: Int) -> UInt64 {
        UInt64(group) << 48 | UInt64(zone & 0xFF) << 40 | UInt64(index & 0xFF_FFFF_FFFF)
    }

    /// Finds a curve by id. A curve in a block this store has decoded is found through blockOfCurve with one block decode
    /// (none when the block is still cached). Any other id is not in map order, so the blocks whose county range holds
    /// the id's county are decoded until the first hit (the blocks stay cached). A precise id locator would take about
    /// 0.75 bytes per curve (5 MB for the US); see docs/OFFLINE_US.md.
    func curve(id: String) -> Curve? {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let zone = Int(parts[1]), let index = Int(parts[2]), zone >= 0, index >= 0 else { return nil }
        let prefix = String(parts[0])
        let wanted = Set(groups.indices.filter { groups[$0].prefix == prefix })
        guard let lowest = wanted.min(), let highest = wanted.max() else { return nil }
        for g in wanted {
            lock.lock()
            let known = blockOfCurve[Self.curveKey(group: g, zone: zone, index: index)]
            lock.unlock()
            guard let known, let hit = decoded(Int(known)).curves.first(where: { $0.group == g && $0.zone == zone && $0.index == index }) else { continue }
            return makeCurve(hit, includeCoordinates: true)
        }
        for b in 0..<layout.blocks where Int(blockMinGroup[b]) <= highest && Int(blockMaxGroup[b]) >= lowest {
            let block = decoded(b)
            if let hit = block.curves.first(where: { wanted.contains($0.group) && $0.zone == zone && $0.index == index }) {
                return makeCurve(hit, includeCoordinates: true)
            }
        }
        return nil
    }

    func warmSearchIndex() { _ = searchWords() }

    // Compile the query once for the whole dictionary. Plain ASCII needs only a byte
    // comparison. Keep Foundation's canonical matching for all other text.
    struct SearchToken {
        private let text: String
        private let ascii: [UInt8]?

        init(_ text: String) {
            self.text = text
            ascii = !text.isEmpty && text.utf8.allSatisfy { $0 < 128 } ? Array(text.utf8) : nil
        }

        func matches(_ word: String) -> Bool {
            guard let ascii else { return word.contains(text) }
            return word.utf8.withContiguousStorageIfAvailable { bytes in
                guard bytes.allSatisfy({ $0 < 128 }) else { return word.contains(text) }
                guard bytes.count >= ascii.count else { return false }
                for start in 0...(bytes.count - ascii.count) where bytes[start] == ascii[0] {
                    if bytes[start...].starts(with: ascii) { return true }
                }
                return false
            } ?? word.contains(text)
        }
    }

    func searchRoads(_ query: String, limit: Int) -> [Curve] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: "_", with: "")
        guard needle.count >= 2, limit > 0 else { return [] }
        let longest = needle.components(separatedBy: " ").max { $0.count < $1.count } ?? needle
        let words = searchWords()
        let token = SearchToken(longest)
        // Name records already use dense dictionary ranks. Test them directly without hashing each word.
        var candidates = [Bool](repeating: false, count: words.count)
        for (rank, word) in words.enumerated() where token.matches(word) {
            candidates[rank] = true
        }
        guard candidates.contains(true) else { return [] }
        var found: [Curve] = []
        let streams = (layout.names + layout.namesPerStream - 1) / layout.namesPerStream
        for stream in 0..<streams {
            let names = nameStream(stream)
            for (offset, name) in names.enumerated() {
                guard name.words.contains(where: { candidates.indices.contains($0) && candidates[$0] }) else { continue }
                let id = stream * layout.namesPerStream + offset
                guard nameString(id).lowercased().contains(needle) else { continue }
                for c in decoded(name.firstBlock).curves where c.name == id {
                    found.append(makeCurve(c, includeCoordinates: false))
                    if found.count == limit { return found }
                }
            }
        }
        return found
    }

    // MARK: Blocks

    private func decoded(_ block: Int) -> DecodedBlock {
        if let hit = cache.object(forKey: NSNumber(value: block)) {
            remember(block, curves: hit.curves)
            return hit
        }
        let section = layout.sections[7]
        let curves: [RydUCurve] = data.withUnsafeBytes { raw in
            let base = raw.bindMemory(to: UInt8.self)
            let start = section.offset + blockOffset[block]
            let end = section.offset + blockOffset[block + 1]
            let slice = UnsafeBufferPointer(rebasing: base[start..<end])
            let io = RydUBitIO(priors: params.priors, bytes: slice)
            let coder = RydUBlockCoder(io: io, params: params, anchorX: Int(blockMinX[block]), anchorY: Int(blockMinY[block]), nameBase: Int(blockNameBase[block]))
            var out: [RydUCurve] = []
            out.reserveCapacity(Int(blockCount[block]))
            for k in 0..<Int(blockCount[block]) {
                var curve = RydUCurve()
                coder.code(&curve, first: k == 0)
                out.append(curve)
            }
            return out
        }
        let result = DecodedBlock(curves: curves)
        cache.setObject(result, forKey: NSNumber(value: block))
        remember(block, curves: curves)
        return result
    }

    /// Records where the curves of a decoded block are, once per block until the table is reset at its size limit.
    private func remember(_ block: Int, curves: [RydUCurve]) {
        lock.lock()
        defer { lock.unlock() }
        guard !memoizedBlocks.contains(block) else { return }
        if blockOfCurve.count + curves.count > blockOfCurveLimit {
            blockOfCurve.removeAll(keepingCapacity: true)
            memoizedBlocks.removeAll(keepingCapacity: true)
        }
        memoizedBlocks.insert(block)
        for c in curves { blockOfCurve[Self.curveKey(group: c.group, zone: c.zone, index: c.index)] = Int32(block) }
    }

    #if DEBUG
    /// Test oracle: the same query with every block checked, as before the page index.
    func curvesCheckingEveryBlock(minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double, limit: Int, includeCoordinates: Bool) -> [Curve] {
        collect(minLatitude: minLatitude, maxLatitude: maxLatitude, minLongitude: minLongitude, maxLongitude: maxLongitude,
                limit: limit, includeCoordinates: includeCoordinates, usePages: false)
    }
    #endif

    private func collect(minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double, limit: Int, includeCoordinates: Bool, usePages: Bool = true) -> [Curve] {
        let qMinX = Int((minLongitude * 1e5).rounded(.down)), qMaxX = Int((maxLongitude * 1e5).rounded(.up))
        let qMinY = Int((minLatitude * 1e5).rounded(.down)), qMaxY = Int((maxLatitude * 1e5).rounded(.up))
        var found: [Curve] = []
        for page in 0..<pageMinX.count {
            guard !usePages || (Int(pageMinX[page]) <= qMaxX && Int(pageMaxX[page]) >= qMinX
                  && Int(pageMinY[page]) <= qMaxY && Int(pageMaxY[page]) >= qMinY) else { continue }
        for b in (page * Self.pageSize)..<min(layout.blocks, (page + 1) * Self.pageSize) {
            guard Int(blockMinX[b]) <= qMaxX, Int(blockMaxX[b]) >= qMinX, Int(blockMinY[b]) <= qMaxY, Int(blockMaxY[b]) >= qMinY else { continue }
            for c in decoded(b).curves {
                guard let lowX = c.x.min(), let highX = c.x.max(), let lowY = c.y.min(), let highY = c.y.max(),
                      lowX <= qMaxX, highX >= qMinX, lowY <= qMaxY, highY >= qMinY else { continue }
                let lowLat = Double(lowY) / 1e5, highLat = Double(highY) / 1e5, lowLon = Double(lowX) / 1e5, highLon = Double(highX) / 1e5
                guard lowLat <= maxLatitude, highLat >= minLatitude, lowLon <= maxLongitude, highLon >= minLongitude else { continue }
                found.append(makeCurve(c, includeCoordinates: includeCoordinates))
            }
        }
        }
        found.sort { ($0.minLatitude, $0.id) < ($1.minLatitude, $1.id) }
        return found.count > limit ? Array(found.prefix(limit)) : found
    }

    private func makeCurve(_ record: RydUCurve, includeCoordinates: Bool) -> Curve {
        let lats = record.y.map { Double($0) / 1e5 }
        let lons = record.x.map { Double($0) / 1e5 }
        var marker = (lat: lats[0], lon: lons[0])
        if lats.count > 1 {
            var cumulative = [0.0]
            let scale = 111_320.0 * cos(lats[0] * .pi / 180)
            for index in 1..<lats.count {
                let east = (lons[index] - lons[index - 1]) * scale
                let north = (lats[index] - lats[index - 1]) * 111_320.0
                cumulative.append(cumulative[index - 1] + hypot(east, north))
            }
            let target = (cumulative.last ?? 0) * Double(record.marker) / 255
            var segment = 0
            while segment < lats.count - 2, cumulative[segment + 1] < target { segment += 1 }
            let span = cumulative[segment + 1] - cumulative[segment]
            let t = span > 1e-9 ? min(1, max(0, (target - cumulative[segment]) / span)) : 0
            marker = (lats[segment] + (lats[segment + 1] - lats[segment]) * t, lons[segment] + (lons[segment + 1] - lons[segment]) * t)
        }
        let group = groups[record.group]
        return Curve(
            id: "\(group.prefix)-\(record.zone)-\(record.index)",
            county: group.county,
            roadName: nameString(record.name),
            surface: record.paved == 1 ? .paved : .unpaved,
            radiusFeet: record.radius == 0 || params.exactRadius ? Double(bitPattern: record.radiusBits) : Double(record.radius) * 0.01,
            deflectionDegrees: Double(record.deflection),
            qualityFlags: "",
            roadClass: "",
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

    // MARK: Names

    private func wordStream(_ index: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if let hit = wordStreams[index] { return hit }
        let section = layout.sections[3]
        let start = index * layout.wordsPerStream
        let count = min(layout.wordsPerStream, layout.dictionaryWords - start)
        let words: [String] = data.withUnsafeBytes { raw in
            let base = raw.bindMemory(to: UInt8.self)
            let slice = UnsafeBufferPointer(rebasing: base[(section.offset + wordOffset[index])..<(section.offset + wordOffset[index + 1])])
            let io = RydUBitIO(priors: params.priors, bytes: slice)
            return RydUNameCoder.codeWords([], count: count, io: io).map { String(decoding: $0, as: UTF8.self) }
        }
        wordStreams[index] = words
        return words
    }

    private func nameStream(_ index: Int) -> [(words: [Int], firstBlock: Int)] {
        lock.lock()
        if let hit = nameStreams[index] { lock.unlock(); return hit }
        lock.unlock()
        let section = layout.sections[5]
        let start = index * layout.namesPerStream
        let count = min(layout.namesPerStream, layout.names - start)
        let names: [(words: [Int], firstBlock: Int)] = data.withUnsafeBytes { raw in
            let base = raw.bindMemory(to: UInt8.self)
            let slice = UnsafeBufferPointer(rebasing: base[(section.offset + nameOffset[index])..<(section.offset + nameOffset[index + 1])])
            let io = RydUBitIO(priors: params.priors, bytes: slice)
            return RydUNameCoder.codeNames([], count: count, firstBlockBase: nameStreamFirstBlock[index], io: io)
        }
        lock.lock()
        nameStreams[index] = names
        lock.unlock()
        return names
    }

    private func nameString(_ id: Int) -> String {
        guard id >= 0, id < layout.names else { return "" }
        let name = nameStream(id / layout.namesPerStream)[id % layout.namesPerStream]
        return name.words.map { rank in wordStream(rank / layout.wordsPerStream)[rank % layout.wordsPerStream] }.joined(separator: " ")
    }

    private func searchWords() -> [String] {
        lock.lock()
        if let hit = lowerWords { lock.unlock(); return hit }
        lock.unlock()
        var all: [String] = []
        for stream in 0..<((layout.dictionaryWords + layout.wordsPerStream - 1) / layout.wordsPerStream) {
            all += wordStream(stream).map { $0.lowercased() }
        }
        lock.lock()
        lowerWords = all
        lock.unlock()
        return all
    }
}

struct OfflineNationalCurveStore: CurveStore {
    let arkansas: any CurveStore
    let national: any CurveStore
    let arkansasRegion: CoverageRegion

    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] {
        if arkansasRegion.covers(latitude: latitude, longitude: longitude) {
            return arkansas.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
        }
        if arkansasRegion.covers(latitude: latitude, longitude: longitude, marginMeters: radiusMeters) {
            let legacy = arkansas.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
            var seen = Set(legacy.map(\.id))
            let supplemental = national.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
            return legacy + supplemental.filter { seen.insert($0.id).inserted }
        }
        return national.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
    }

    func curves(
        minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double,
        limit: Int, includeCoordinates: Bool
    ) -> [Curve] {
        let legacy = arkansas.curves(minLatitude: minLatitude, maxLatitude: maxLatitude, minLongitude: minLongitude,
                                     maxLongitude: maxLongitude, limit: limit, includeCoordinates: includeCoordinates)
        guard legacy.count < limit else { return legacy }
        return legacy + national.curves(minLatitude: minLatitude, maxLatitude: maxLatitude, minLongitude: minLongitude,
                                        maxLongitude: maxLongitude, limit: limit - legacy.count, includeCoordinates: includeCoordinates)
    }

    func curve(id: String) -> Curve? { arkansas.curve(id: id) ?? national.curve(id: id) }

    func counties() -> [CurveCounty] {
        let legacyState = StateDirectory.legacyBundledState
        let legacy = arkansas.counties().map { county -> CurveCounty in
            var tagged = county
            tagged.state = legacyState
            return tagged
        }
        return legacy + national.counties().filter { $0.state != legacyState }
    }

    func searchRoads(_ query: String, limit: Int) -> [Curve] {
        let legacy = arkansas.searchRoads(query, limit: limit)
        guard legacy.count < limit else { return legacy }
        return legacy + national.searchRoads(query, limit: limit - legacy.count)
    }

    func warmSearchIndex() {
        arkansas.warmSearchIndex()
        national.warmSearchIndex()
    }
}

/// Reads the plain gamma codes the builder writes for the directories (not the adaptive coder).
struct RydUBitReader {
    private let bytes: UnsafeBufferPointer<UInt8>
    private var position = 0

    init(bytes: UnsafeBufferPointer<UInt8>) { self.bytes = bytes }

    private mutating func bit() -> Int {
        let byte = position >> 3
        guard byte < bytes.count else { position += 1; return 0 }
        defer { position += 1 }
        return Int(bytes[byte] >> UInt8(7 - (position & 7))) & 1
    }

    mutating func gamma() -> Int {
        let byte = position >> 3
        let offset = position & 7
        if bytes.count - byte >= MemoryLayout<UInt64>.size {
            let raw = UnsafeRawBufferPointer(bytes)
            let word = UInt64(bigEndian: raw.loadUnaligned(fromByteOffset: byte, as: UInt64.self))
            let aligned = word << offset
            let width = 2 * aligned.leadingZeroBitCount + 1
            if width <= UInt64.bitWidth - offset {
                position += width
                return Int(aligned >> (UInt64.bitWidth - width)) - 1
            }
        }
        // Keep the scalar reader for incomplete windows and the historical cap/EOF semantics.
        var zeros = 0
        while bit() == 0, zeros < 40 { zeros += 1 }
        var value = 1
        for _ in 0..<zeros { value = value << 1 | bit() }
        return value - 1
    }

    mutating func signed() -> Int {
        let v = gamma()
        return v & 1 == 0 ? v / 2 : -((v + 1) / 2)
    }
}
