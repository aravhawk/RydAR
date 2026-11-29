import Foundation

// rydu-build: builds a RYDU file (the whole US) from the per-state exports written by tools/rydu/export_records.py.
//
//   rydu-build build  --export DIR --out FILE [--block 64] [--stats FILE.json] [--verify]
//   rydu-build verify --export DIR --file FILE
//
// The coder is ios/RydAR/RydUCodec.swift, the same file the app decodes with.

struct Source {
    var group: [Int32] = []
    var zone: [Int32] = []
    var index: [Int32] = []
    var chain: [Int64] = []
    var name: [Int32] = []
    var paved: [UInt8] = []
    var radius: [Int32] = []
    var radiusBits: [UInt64] = []
    var deflection: [Int16] = []
    var marker: [UInt8] = []
    var start: [Int32] = []
    var px: [Int32] = []
    var py: [Int32] = []
    var groupKeys: [String] = []
    var groupCounty: [String] = []
    var names: [String] = []
    var count: Int { group.count }

    func curve(_ i: Int, name: Int) -> RydUCurve {
        let a = Int(start[i]), b = Int(start[i + 1])
        return RydUCurve(group: Int(group[i]), zone: Int(zone[i]), index: Int(index[i]), name: name, paved: Int(paved[i]),
                         radius: Int(radius[i]), radiusBits: radiusBits[i], deflection: Int(deflection[i]), marker: Int(marker[i]),
                         x: px[a..<b].map { Int($0) }, y: py[a..<b].map { Int($0) })
    }
}

func readExports(_ directory: String) -> Source {
    var source = Source()
    var groupIndex: [String: Int32] = [:]
    var nameIndex: [String: Int32] = [:]
    var rawGroups: [(String, String)] = []
    let files = (try! FileManager.default.contentsOfDirectory(atPath: directory)).filter { $0.hasSuffix(".tsv") }.sorted()
    source.start.append(0)
    for (fileNumber, file) in files.enumerated() {
        let data = try! Data(contentsOf: URL(fileURLWithPath: directory + "/" + file))
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            var position = 0
            let end = bytes.count
            func field() -> (Int, Int) {
                let s = position
                while position < end, bytes[position] != 9, bytes[position] != 10 { position += 1 }
                let e = position
                position += 1
                return (s, e)
            }
            func string(_ f: (Int, Int)) -> String { String(decoding: bytes[f.0..<f.1], as: UTF8.self) }
            func int(_ f: (Int, Int)) -> Int {
                var v = 0
                var negative = false
                var p = f.0
                if p < f.1, bytes[p] == 45 { negative = true; p += 1 }
                while p < f.1 { v = v * 10 + Int(bytes[p] - 48); p += 1 }
                return negative ? -v : v
            }
            _ = field() // header line
            while position < end {
                let fips = string(field())
                let zone = int(field())
                let index = int(field())
                let chain = int(field())
                let county = string(field())
                let name = unescapeName(string(field()))
                let paved = int(field())
                let radius = int(field())
                let deflection = int(field())
                let marker = int(field())
                let exactField = field()
                let exactBits: UInt64 = exactField.0 < exactField.1 && (radius == 0 || exactRadiusMode) ? Double(string(exactField))!.bitPattern : 0
                let key = fips + "\t" + county
                var g = groupIndex[key]
                if g == nil { g = Int32(rawGroups.count); groupIndex[key] = g; rawGroups.append((fips, county)) }
                var n = nameIndex[name]
                if n == nil { n = Int32(source.names.count); nameIndex[name] = n; source.names.append(name) }
                source.group.append(g!)
                source.zone.append(Int32(zone))
                source.index.append(Int32(index))
                source.chain.append(Int64(fileNumber) << 32 | Int64(chain))
                source.name.append(n!)
                source.paved.append(UInt8(paved))
                source.radius.append(Int32(radius))
                source.radiusBits.append(exactBits)
                source.deflection.append(Int16(deflection))
                source.marker.append(UInt8(marker))
                var coordinates = 0
                var tokenStart = position
                var lineEnd = position
                while lineEnd < end, bytes[lineEnd] != 10 { lineEnd += 1 }
                position = tokenStart
                while position <= lineEnd {
                    var e = position
                    while e < lineEnd, bytes[e] != 32 { e += 1 }
                    let value = int((position, e))
                    if coordinates % 2 == 0 { source.px.append(Int32(value)) } else { source.py.append(Int32(value)) }
                    coordinates += 1
                    position = e + 1
                }
                tokenStart = 0
                position = lineEnd + 1
                source.start.append(Int32(source.px.count))
            }
        }
    }
    let order = rawGroups.indices.sorted { rawGroups[$0] < rawGroups[$1] }
    var remap = [Int32](repeating: 0, count: rawGroups.count)
    for (new, old) in order.enumerated() { remap[old] = Int32(new) }
    source.group = source.group.map { remap[Int($0)] }
    source.groupKeys = order.map { rawGroups[$0].0 }
    source.groupCounty = order.map { rawGroups[$0].1 }
    return source
}

func hilbertKey(_ xIn: Int, _ yIn: Int, bits: Int = 20) -> Int {
    var x = xIn, y = yIn, d = 0
    var s = 1 << (bits - 1)
    let mask = (1 << bits) - 1
    while s > 0 {
        let rx = (x & s) != 0 ? 1 : 0
        let ry = (y & s) != 0 ? 1 : 0
        d += s * s * ((3 * rx) ^ ry)
        if ry == 0 {
            if rx == 1 { x = mask - x; y = mask - y }
            swap(&x, &y)
        }
        s >>= 1
    }
    return d
}

struct BitWriter {
    var bytes: [UInt8] = []
    var current = 0
    var used = 0
    mutating func bit(_ b: Int) {
        current = current << 1 | b
        used += 1
        if used == 8 { bytes.append(UInt8(current)); current = 0; used = 0 }
    }
    mutating func bits(_ v: Int, _ n: Int) { for s in stride(from: n - 1, through: 0, by: -1) { bit((v >> s) & 1) } }
    mutating func gamma(_ v: Int) {
        let n1 = v + 1
        let n = Int.bitWidth - n1.leadingZeroBitCount - 1
        for _ in 0..<n { bit(0) }
        bits(n1, n + 1)
    }
    mutating func signed(_ v: Int) { gamma(v >= 0 ? v * 2 : -v * 2 - 1) }
    mutating func finish() -> [UInt8] {
        if used > 0 { bits(0, 8 - used) }
        return bytes
    }
}

func le32(_ v: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> ($0 * 8)) } }
func le16(_ v: Int) -> [UInt8] { (0..<2).map { UInt8(truncatingIfNeeded: v >> ($0 * 8)) } }
func varint(_ value: Int) -> [UInt8] {
    var v = value
    var out: [UInt8] = []
    while v >= 128 { out.append(UInt8(v & 127) | 128); v >>= 7 }
    out.append(UInt8(v))
    return out
}

struct Block {
    var curves: [Int]
    var nameBase = 0
    var minGroup = 0, maxGroup = 0
    var minX = 0, maxX = 0, minY = 0, maxY = 0
}

func solveLeastSquares(_ A: [[Double]], _ B: [[Double]]) -> [[Double]] {
    // Solves A X = B for X (A is n x n, B is n x 2) by Gaussian elimination with a small ridge.
    let n = A.count
    var a = A
    var b = B
    for i in 0..<n { a[i][i] += 1e-6 }
    for col in 0..<n {
        var pivot = col
        for row in col..<n where abs(a[row][col]) > abs(a[pivot][col]) { pivot = row }
        a.swapAt(col, pivot); b.swapAt(col, pivot)
        let p = a[col][col]
        for row in 0..<n where row != col {
            let f = a[row][col] / p
            if f == 0 { continue }
            for k in col..<n { a[row][k] -= f * a[col][k] }
            b[row][0] -= f * b[col][0]; b[row][1] -= f * b[col][1]
        }
    }
    var result: [[Double]] = []
    for i in 0..<n {
        let diagonal: Double = a[i][i]
        result.append([b[i][0] / diagonal, b[i][1] / diagonal])
    }
    return result
}

func trainWeights(_ source: Source, cosines: [Int32]) -> [Int32] {
    var weights = [Int32](repeating: 0, count: RydUParams.weightCount)
    for m in 1...RydUParams.maxSteps {
        let n = 2 * m
        var A = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        var B = [[Double]](repeating: [0, 0], count: n)
        var f = [Double](repeating: 0, count: n)
        let stride = max(1, source.count / 400_000)
        var i = 0
        while i < source.count {
            let a = Int(source.start[i]), e = Int(source.start[i + 1])
            let c = Double(cosines[min(90, abs(Int(source.py[a])) / 100_000)]) / 4096
            if e - a > m + 1 {
                for k in (a + m + 1)..<e {
                    for j in 0..<m {
                        f[2 * j] = Double(Int(source.px[k - 1 - j]) - Int(source.px[k - 2 - j])) * c
                        f[2 * j + 1] = Double(Int(source.py[k - 1 - j]) - Int(source.py[k - 2 - j]))
                    }
                    let tx = Double(Int(source.px[k]) - Int(source.px[k - 1])) * c
                    let ty = Double(Int(source.py[k]) - Int(source.py[k - 1]))
                    for r in 0..<n {
                        for q in 0..<n { A[r][q] += f[r] * f[q] }
                        B[r][0] += f[r] * tx
                        B[r][1] += f[r] * ty
                    }
                }
            }
            i += stride
        }
        let X = solveLeastSquares(A, B)
        let offset = RydUParams.weightOffset(steps: m)
        for j in 0..<m {
            for target in 0..<2 {
                for feature in 0..<2 {
                    weights[offset + j * 4 + target * 2 + feature] = Int32((X[2 * j + feature][target] * 4096).rounded())
                }
            }
        }
    }
    return weights
}

// MARK: build

func coverageBlob(_ path: String?) -> [UInt8] {
    guard let path, let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let packs = json["packs"] as? [[String: Any]] else { return [] }
    var rings: [[Double]] = []
    for pack in packs {
        for ring in (pack["outline"] as? [[Double]]) ?? [] where ring.count >= 6 { rings.append(ring) }
    }
    var w = BitWriter()
    w.gamma(rings.count)
    for ring in rings {
        let points = ring.count / 2
        w.gamma(points - 3)
        var x = 0, y = 0
        for k in 0..<points {
            let nx = Int((ring[2 * k] * 1000).rounded()), ny = Int((ring[2 * k + 1] * 1000).rounded())
            w.signed(nx - x); w.signed(ny - y)
            x = nx; y = ny
        }
    }
    return w.finish()
}

let args = CommandLine.arguments
let exactRadiusMode = args.contains("--exact-radius")

/// The export escapes backslash, tab, newline and carriage return in road names, so a name survives the tab separated line.
func unescapeName(_ text: String) -> String {
    guard text.contains("\\") else { return text }
    var out = ""
    var escaped = false
    for ch in text {
        if escaped {
            out.append(ch == "t" ? "\t" : (ch == "n" ? "\n" : (ch == "r" ? "\r" : ch)))
            escaped = false
        } else if ch == "\\" {
            escaped = true
        } else {
            out.append(ch)
        }
    }
    return out
}

func build(exportDir: String, outPath: String, blockSize: Int, statsPath: String?, coveragePath: String?, verify: Bool) {
    let started = Date()
    let source = readExports(exportDir)
    print("read \(source.count) curves, \(source.groupKeys.count) groups, \(source.names.count) names in \(Int(Date().timeIntervalSince(started))) s")

    // chains: runs of consecutive curves with the same chain key, ordered by the Hilbert key of the run's first start point
    var chains: [(first: Int, count: Int, key: Int)] = []
    var i = 0
    while i < source.count {
        var j = i + 1
        while j < source.count, source.chain[j] == source.chain[i] { j += 1 }
        let a = Int(source.start[i])
        let key = hilbertKey((Int(source.px[a]) + 18_000_000) >> 7, (Int(source.py[a]) + 9_000_000) >> 7)
        chains.append((i, j - i, key))
        i = j
    }
    chains.sort { ($0.key, $0.first) < ($1.key, $1.first) }
    var order: [Int] = []
    order.reserveCapacity(source.count)
    for chain in chains { for k in 0..<chain.count { order.append(chain.first + k) } }

    var blocks: [Block] = []
    var names: [String] = []
    var nameIds: [Int32: Int] = [:]
    var assigned = [Int](repeating: 0, count: source.count)
    var nameFirstBlock: [Int] = []
    var nameSource: [Int32] = []
    var position = 0
    while position < order.count {
        let chunk = Array(order[position..<min(order.count, position + blockSize)])
        var block = Block(curves: chunk)
        block.nameBase = names.count
        block.minX = Int.max; block.minY = Int.max; block.maxX = Int.min; block.maxY = Int.min
        block.minGroup = Int.max; block.maxGroup = Int.min
        for c in chunk {
            block.minGroup = min(block.minGroup, Int(source.group[c])); block.maxGroup = max(block.maxGroup, Int(source.group[c]))
            for p in Int(source.start[c])..<Int(source.start[c + 1]) {
                block.minX = min(block.minX, Int(source.px[p])); block.maxX = max(block.maxX, Int(source.px[p]))
                block.minY = min(block.minY, Int(source.py[p])); block.maxY = max(block.maxY, Int(source.py[p]))
            }
        }
        var previousName = -1
        var previousPaved = -1
        for (k, c) in chunk.enumerated() {
            let continues = k > 0 && Int(source.name[c]) == previousName && Int(source.paved[c]) == previousPaved
            let key = source.name[c]
            if !continues, nameIds[key] == nil {
                nameIds[key] = names.count
                names.append(source.names[Int(key)])
                nameFirstBlock.append(blocks.count)
                nameSource.append(key)
            }
            assigned[c] = nameIds[key]!
            previousName = Int(source.name[c]); previousPaved = Int(source.paved[c])
        }
        blocks.append(block)
        position += blockSize
    }
    print("\(chains.count) chains, \(blocks.count) blocks, \(names.count) unique names")

    var params = RydUParams.defaults
    params.exactRadius = exactRadiusMode
    params.weights = trainWeights(source, cosines: params.cosQ)

    func encodeAll(params: RydUParams, collect: Bool, trackCosts: Bool) -> (streams: [[UInt8]], counts: [UInt32], costs: [Double]) {
        var streams = [[UInt8]](repeating: [], count: blocks.count)
        let workers = ProcessInfo.processInfo.activeProcessorCount
        var partialCounts = [[UInt32]](repeating: [], count: workers)
        var partialCosts = [[Double]](repeating: [Double](repeating: 0, count: 32), count: workers)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: workers) { w in
            var counts = [UInt32](repeating: 0, count: RydUParams.contextCount * 2)
            var costs = [Double](repeating: 0, count: 32)
            var local: [(Int, [UInt8])] = []
            var b = w
            while b < blocks.count {
                let block = blocks[b]
                let io = RydUBitIO(priors: params.priors)
                if collect { io.counts = [UInt32](repeating: 0, count: RydUParams.contextCount * 2) }
                io.trackCosts = trackCosts
                let coder = RydUBlockCoder(io: io, params: params, anchorX: block.minX, anchorY: block.minY, nameBase: block.nameBase)
                for (k, c) in block.curves.enumerated() {
                    var curve = source.curve(c, name: assigned[c])
                    coder.code(&curve, first: k == 0)
                }
                local.append((b, io.finish()))
                if collect, let ic = io.counts { for t in 0..<counts.count { counts[t] &+= ic[t] } }
                if trackCosts { for t in 0..<32 { costs[t] += io.costs[t] } }
                b += workers
            }
            lock.lock()
            for (b, s) in local { streams[b] = s }
            partialCounts[w] = counts
            partialCosts[w] = costs
            lock.unlock()
        }
        var counts = [UInt32](repeating: 0, count: RydUParams.contextCount * 2)
        var costs = [Double](repeating: 0, count: 32)
        for w in 0..<workers {
            if collect { for t in 0..<counts.count { counts[t] &+= partialCounts[w][t] } }
            for t in 0..<32 { costs[t] += partialCosts[w][t] }
        }
        return (streams, counts, costs)
    }

    // words and names
    var wordCounts: [[UInt8]: Int] = [:]
    var tokens: [[[UInt8]]] = []
    for name in names {
        let parts = name.split(separator: " ", omittingEmptySubsequences: false).map { Array($0.utf8) }
        tokens.append(parts)
        for w in parts { wordCounts[w, default: 0] += 1 }
    }
    let dictionary = wordCounts.keys.sorted { (wordCounts[$0]!, $1.lexicographicallyPrecedes($0) ? 1 : 0) > (wordCounts[$1]!, $0.lexicographicallyPrecedes($1) ? 1 : 0) }
    var rankOf: [[UInt8]: Int] = [:]
    for (r, w) in dictionary.enumerated() { rankOf[w] = r }
    let nameRanks = tokens.map { $0.map { rankOf[$0]! } }
    print("\(dictionary.count) dictionary words, \(dictionary.reduce(0) { $0 + $1.count + 1 }) B raw")

    struct TextStreams { var words: [[UInt8]] = []; var names: [[UInt8]] = []; var counts: [UInt32] = []; var wordBits = 0.0; var nameBits = 0.0 }
    func encodeText(params: RydUParams, collect: Bool) -> TextStreams {
        var result = TextStreams()
        result.counts = [UInt32](repeating: 0, count: RydUParams.contextCount * 2)
        var start = 0
        while start < dictionary.count {
            let n = min(RydUNameCoder.wordsPerStream, dictionary.count - start)
            let io = RydUBitIO(priors: params.priors)
            if collect { io.counts = result.counts }
            io.trackCosts = true
            io.field = 20
            _ = RydUNameCoder.codeWords(Array(dictionary[start..<(start + n)]), count: n, io: io)
            result.words.append(io.finish())
            if collect { result.counts = io.counts! }
            result.wordBits += io.costs[20]
            start += n
        }
        start = 0
        while start < names.count {
            let n = min(RydUNameCoder.namesPerStream, names.count - start)
            let io = RydUBitIO(priors: params.priors)
            if collect { io.counts = result.counts }
            io.trackCosts = true
            io.field = 21
            let items = (start..<(start + n)).map { (words: nameRanks[$0], firstBlock: nameFirstBlock[$0]) }
            _ = RydUNameCoder.codeNames(items, count: n, firstBlockBase: nameFirstBlock[start], io: io)
            result.names.append(io.finish())
            if collect { result.counts = io.counts! }
            result.nameBits += io.costs[21]
            start += n
        }
        return result
    }

    let trainStarted = Date()
    let pass1 = encodeAll(params: params, collect: true, trackCosts: false)
    let text1 = encodeText(params: params, collect: true)
    for t in 0..<RydUParams.contextCount {
        let n0 = Double(pass1.counts[t * 2] &+ text1.counts[t * 2]), n1 = Double(pass1.counts[t * 2 + 1] &+ text1.counts[t * 2 + 1])
        let p = (n1 + 0.4) / (n0 + n1 + 0.8)
        params.priors[t] = UInt16(min(65535 - 64, max(64, Int(p * 65536))))
    }
    print("pass 1 (priors) \(Int(Date().timeIntervalSince(trainStarted))) s, untrained size \(pass1.streams.reduce(0) { $0 + $1.count }) B")
    let pass2 = encodeAll(params: params, collect: false, trackCosts: true)
    let text2 = encodeText(params: params, collect: false)
    let textBytes = text2.words.reduce(0) { $0 + $1.count } + text2.names.reduce(0) { $0 + $1.count }
    print("names: words \(text2.words.reduce(0) { $0 + $1.count }) B, name table \(text2.names.reduce(0) { $0 + $1.count }) B (\(String(format: "%.2f", Double(textBytes) / Double(source.count))) B/curve)")
    let streamBytes = pass2.streams.reduce(0) { $0 + $1.count }
    print("pass 2 trained size \(streamBytes) B = \(String(format: "%.2f", Double(streamBytes) / Double(source.count))) B/curve")
    var fieldReport: [String: Double] = [:]
    for f in RydUField.allCases {
        let bits = pass2.costs[f.rawValue] / Double(source.count)
        fieldReport[f.label] = bits
        print("  " + f.label.padding(toLength: 24, withPad: " ", startingAt: 0) + String(format: "%7.2f bits/curve", bits))
    }

    // sections
    var paramsBlob: [UInt8] = []
    var bitmap = [UInt8](repeating: 0, count: (params.priors.count + 7) / 8)
    var explicitPriors: [UInt8] = []
    for (t, p) in params.priors.enumerated() where p != 32768 {
        bitmap[t >> 3] |= UInt8(1 << (t & 7))
        explicitPriors += le16(Int(p))
    }
    paramsBlob += bitmap
    paramsBlob += explicitPriors
    for w in params.weights { paramsBlob += le32(Int(w)) }
    for c in params.cosQ { paramsBlob += le32(Int(c)) }

    var groupsBlob: [UInt8] = []
    var groupBox = [[Int]](repeating: [Int.max, Int.min, Int.max, Int.min, 0], count: source.groupKeys.count)
    for c in 0..<source.count {
        let g = Int(source.group[c])
        for p in Int(source.start[c])..<Int(source.start[c + 1]) {
            groupBox[g][0] = min(groupBox[g][0], Int(source.py[p])); groupBox[g][1] = max(groupBox[g][1], Int(source.py[p]))
            groupBox[g][2] = min(groupBox[g][2], Int(source.px[p])); groupBox[g][3] = max(groupBox[g][3], Int(source.px[p]))
        }
        groupBox[g][4] += 1
    }
    for g in 0..<source.groupKeys.count {
        let k = Array(source.groupKeys[g].utf8), n = Array(source.groupCounty[g].utf8)
        groupsBlob += varint(k.count) + k + varint(n.count) + n
        for v in groupBox[g] { groupsBlob += le32(v) }
    }

    var wordIndex = BitWriter()
    for stream in text2.words { wordIndex.gamma(stream.count) }
    let wordIndexBlob = wordIndex.finish()
    var wordData: [UInt8] = []
    for stream in text2.words { wordData += stream }
    var nameIndex = BitWriter()
    for (k, stream) in text2.names.enumerated() {
        nameIndex.gamma(stream.count)
        nameIndex.gamma(nameFirstBlock[k * RydUNameCoder.namesPerStream])
    }
    let nameIndexBlob = nameIndex.finish()
    var nameData: [UInt8] = []
    for stream in text2.names { nameData += stream }
    let namesBlob = wordIndexBlob + wordData + nameIndexBlob + nameData

    var dir = BitWriter()
    var offset = 0
    var previous = Block(curves: [])
    for (b, block) in blocks.enumerated() {
        dir.gamma(pass2.streams[b].count)
        dir.gamma(block.curves.count - 1)
        dir.gamma(block.nameBase - previous.nameBase)
        dir.signed(block.minGroup - previous.minGroup)
        dir.gamma(block.maxGroup - block.minGroup)
        dir.signed(block.minX - previous.minX)
        dir.signed(block.minY - previous.minY)
        dir.gamma(block.maxX - block.minX)
        dir.gamma(block.maxY - block.minY)
        previous = block
        offset += pass2.streams[b].count
    }
    let dirBlob = dir.finish()
    var dataBlob: [UInt8] = []
    dataBlob.reserveCapacity(streamBytes)
    for s in pass2.streams { dataBlob += s }

    let coverage = coverageBlob(coveragePath)
    let sections = [paramsBlob, groupsBlob, wordIndexBlob, wordData, nameIndexBlob, nameData, dirBlob, dataBlob, coverage]
    var header: [UInt8] = Array("RYDU".utf8)
    header += [1, exactRadiusMode ? 1 : 0]
    header += le16(blockSize)
    header += le32(source.count)
    header += le32(blocks.count)
    header += le32(source.groupKeys.count)
    header += le32(names.count)
    var position2 = 128
    for s in sections { header += le32(position2) + le32(s.count); position2 += s.count }
    header += le32(dictionary.count)
    header += le32(RydUNameCoder.namesPerStream)
    header += le32(RydUNameCoder.wordsPerStream)
    header += [UInt8](repeating: 0, count: 128 - header.count)
    var file = Data(header)
    for s in sections { file.append(contentsOf: s) }
    try! file.write(to: URL(fileURLWithPath: outPath))
    print("wrote \(outPath): \(file.count) B = \(String(format: "%.2f", Double(file.count) / Double(source.count))) B/curve; sections params \(paramsBlob.count) groups \(groupsBlob.count) names \(namesBlob.count) (words \(wordData.count) + \(wordIndexBlob.count), table \(nameData.count) + \(nameIndexBlob.count)) dir \(dirBlob.count) data \(dataBlob.count) coverage \(coverage.count)")

    if let statsPath {
        let stats: [String: Any] = [
            "curves": source.count, "blocks": blocks.count, "chains": chains.count, "names": names.count, "groups": source.groupKeys.count,
            "bytes_total": file.count, "bytes_per_curve": Double(file.count) / Double(source.count),
            "bytes_params": paramsBlob.count, "bytes_groups": groupsBlob.count, "bytes_names": namesBlob.count, "bytes_words": wordData.count + wordIndexBlob.count, "bytes_name_table": nameData.count + nameIndexBlob.count,
            "bytes_directory": dirBlob.count, "bytes_blocks": dataBlob.count,
            "bits_per_curve_by_field": fieldReport, "block_size": blockSize,
        ]
        try! JSONSerialization.data(withJSONObject: stats, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: statsPath))
    }

    if verify {
        var bad = 0
        let workers = ProcessInfo.processInfo.activeProcessorCount
        let lock = NSLock()
        var offsets = [Int](repeating: 0, count: blocks.count + 1)
        for b in 0..<blocks.count { offsets[b + 1] = offsets[b] + pass2.streams[b].count }
        DispatchQueue.concurrentPerform(iterations: workers) { w in
            var b = w
            var mine = 0
            while b < blocks.count {
                let block = blocks[b]
                dataBlob.withUnsafeBufferPointer { buffer in
                    let slice = UnsafeBufferPointer(rebasing: buffer[offsets[b]..<offsets[b + 1]])
                    let io = RydUBitIO(priors: params.priors, bytes: slice)
                    let coder = RydUBlockCoder(io: io, params: params, anchorX: block.minX, anchorY: block.minY, nameBase: block.nameBase)
                    for (k, c) in block.curves.enumerated() {
                        var decoded = RydUCurve()
                        coder.code(&decoded, first: k == 0)
                        if decoded != source.curve(c, name: assigned[c]) { mine += 1 }
                    }
                }
                b += workers
            }
            lock.lock(); bad += mine; lock.unlock()
        }
        print("verify: \(bad) of \(source.count) curves differ")
        if bad > 0 { exit(1) }
    }
}

func option(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
switch args.count > 1 ? args[1] : "" {
case "build":
    build(exportDir: option("--export")!, outPath: option("--out")!, blockSize: Int(option("--block") ?? "64")!, statsPath: option("--stats"), coveragePath: option("--coverage"), verify: args.contains("--verify"))
default:
    print("usage: rydu-build build --export DIR --out FILE [--block 64] [--stats FILE] [--verify]")
    exit(2)
}
