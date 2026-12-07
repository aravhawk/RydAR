import Foundation

// RYDU: the whole-US curve file. This file is the entropy coder and the per-block curve model.
// It is shared byte for byte by the app reader (RydUStore.swift) and the builder (tools/rydu), so the
// encoder and the decoder are the same code and cannot drift. Everything the decoder computes is integer
// arithmetic (no libm, no floating point), so a block decodes to the same curves on Linux, macOS and iOS.
// Format description: tools/rydu/README.md and docs/OFFLINE_US.md.

// MARK: Range coder

/// A binary adaptive range coder (the LZMA construction) with 12 bit probabilities. Each context holds two
/// estimators, fast and slow, and codes with their mean.
final class RydUBitIO {
    let encoding: Bool
    private(set) var out: [UInt8] = []
    private var low: UInt64 = 0
    private var range: UInt32 = 0xFFFF_FFFF
    private var cache: UInt8 = 0
    private var cacheSize = 1
    private var input: UnsafeBufferPointer<UInt8>
    private var position = 0
    private var code: UInt32 = 0

    var fast: [UInt16]
    var slow: [UInt16]
    var counts: [UInt32]?
    var costs = [Double](repeating: 0, count: 32)
    var field = 0
    var trackCosts = false

    static let fastShift: UInt16 = 4
    static let slowShift: UInt16 = 7

    init(priors: [UInt16]) {
        encoding = true
        input = UnsafeBufferPointer(start: nil, count: 0)
        fast = priors
        slow = priors
    }

    /// Decodes from the given bytes, which must outlive the object. Bytes past the end read as zero.
    init(priors: [UInt16], bytes: UnsafeBufferPointer<UInt8>) {
        encoding = false
        input = bytes
        fast = priors
        slow = priors
        for _ in 0..<4 { code = code << 8 | UInt32(nextByte()) }
    }

    @inline(__always) private func nextByte() -> UInt8 {
        defer { position += 1 }
        return position < input.count ? input[position] : 0
    }

    @inline(__always) private func p12(_ context: Int) -> UInt32 {
        let mixed = (UInt32(fast[context]) + UInt32(slow[context])) >> 5
        return min(4095, max(1, mixed))
    }

    private func shiftLow() {
        if low < 0xFF00_0000 || low >= (1 << 32) {
            var temp = cache
            repeat {
                out.append(temp &+ UInt8(truncatingIfNeeded: low >> 32))
                temp = 0xFF
                cacheSize -= 1
            } while cacheSize != 0
            cache = UInt8((low >> 24) & 0xFF)
        }
        cacheSize += 1
        low = (low & 0x00FF_FFFF) << 8
    }

    /// Codes one bit under a context. The encoder returns the bit it was given. The decoder ignores the argument and returns the decoded bit.
    @inline(__always) func bit(_ context: Int, _ value: Int) -> Int {
        let p = p12(context)
        let bound = (range >> 12) * p
        var result = value
        if encoding {
            if trackCosts {
                let q = Double(value == 1 ? p : 4096 - p) / 4096
                costs[field] -= log2(q)
            }
            if value == 1 {
                range = bound
            } else {
                low += UInt64(bound)
                range -= bound
            }
            while range < (1 << 24) {
                range <<= 8
                shiftLow()
            }
        } else {
            if code < bound {
                range = bound
                result = 1
            } else {
                code -= bound
                range -= bound
                result = 0
            }
            while range < (1 << 24) {
                range <<= 8
                code = code << 8 | UInt32(nextByte())
            }
        }
        if counts != nil { counts![context * 2 + result] &+= 1 }
        if result == 1 {
            fast[context] &+= (65535 &- fast[context]) >> Self.fastShift
            slow[context] &+= (65535 &- slow[context]) >> Self.slowShift
        } else {
            fast[context] &-= fast[context] >> Self.fastShift
            slow[context] &-= slow[context] >> Self.slowShift
        }
        return result
    }

    @inline(__always) func bypass(_ value: Int) -> Int {
        var result = value
        let bound = range >> 1
        if encoding {
            if trackCosts { costs[field] += 1 }
            if value == 1 {
                range = bound
            } else {
                low += UInt64(bound)
                range -= bound
            }
            while range < (1 << 24) {
                range <<= 8
                shiftLow()
            }
        } else {
            if code < bound {
                range = bound
                result = 1
            } else {
                code -= bound
                range -= bound
                result = 0
            }
            while range < (1 << 24) {
                range <<= 8
                code = code << 8 | UInt32(nextByte())
            }
        }
        return result
    }

    /// Ends the stream and returns its bytes. The leading zero byte of the construction is dropped, the final value
    /// is the one with the most trailing zero bits inside the interval, and trailing zero bytes are cut
    /// (the decoder reads zeros past the end).
    func finish() -> [UInt8] {
        var chosen = low
        for shift in stride(from: 32, through: 1, by: -1) {
            let mask: UInt64 = (1 << UInt64(shift)) - 1
            let candidate = (low + mask) & ~mask
            if candidate <= low + UInt64(range) - 1 {
                chosen = candidate
                break
            }
        }
        low = chosen
        for _ in 0..<5 { shiftLow() }
        var bytes = Array(out.dropFirst())
        while bytes.last == 0 { bytes.removeLast() }
        return bytes
    }

    // MARK: Integer codes

    static let gammaContexts = 88

    /// Elias-gamma with adaptive contexts for v >= 0. Uses 88 contexts from base.
    func gamma(_ v: Int, _ base: Int) -> Int {
        if encoding {
            let n1 = v + 1
            let n = Int.bitWidth - n1.leadingZeroBitCount - 1
            for i in 0..<n { _ = bit(base + min(i, 15), 1) }
            _ = bit(base + min(n, 15), 0)
            if n >= 1 {
                let top = (n1 >> (n - 1)) & 1
                _ = bit(base + 16 + min(n, 23) * 3, top)
                if n >= 2 {
                    let second = (n1 >> (n - 2)) & 1
                    _ = bit(base + 16 + min(n, 23) * 3 + 1 + top, second)
                    var shift = n - 3
                    while shift >= 0 {
                        _ = bypass((n1 >> shift) & 1)
                        shift -= 1
                    }
                }
            }
            return v
        }
        var n = 0
        while bit(base + min(n, 15), 0) == 1 { n += 1 }
        var n1 = 1
        if n >= 1 {
            let top = bit(base + 16 + min(n, 23) * 3, 0)
            n1 = n1 << 1 | top
            if n >= 2 {
                let second = bit(base + 16 + min(n, 23) * 3 + 1 + top, 0)
                n1 = n1 << 1 | second
                var remaining = n - 2
                while remaining > 0 {
                    n1 = n1 << 1 | bypass(0)
                    remaining -= 1
                }
            }
        }
        return n1 - 1
    }

    static let signedContexts = 90

    /// Signed integer: the magnitude with gamma, then a sign bit. 90 contexts from base.
    func signed(_ v: Int, _ base: Int) -> Int {
        let magnitude = gamma(abs(v), base)
        if magnitude == 0 { return 0 }
        let negative = bit(base + 88, v < 0 ? 1 : 0)
        return negative == 1 ? -magnitude : magnitude
    }

    /// A fixed width value as a binary tree, most significant bit first. 2^bits contexts from base.
    func tree(_ v: Int, bits: Int, _ base: Int) -> Int {
        var node = 1
        for shift in stride(from: bits - 1, through: 0, by: -1) {
            let b = bit(base + node, (v >> shift) & 1)
            node = node << 1 | b
        }
        return node - (1 << bits)
    }
}

// MARK: Parameters carried in the file header

struct RydUParams {
    /// Prior probability (16 bit, probability of a 1) per context, trained by the builder on the data it packs.
    var priors: [UInt16]
    /// Step predictor weights (Q12). For m previous steps, 4 weights per step: [target east/north][feature east/north].
    var weights: [Int32]
    /// cos(latitude) in Q12 for 0 to 90 degrees.
    var cosQ: [Int32]
    /// Set from the file header: every curve then carries its radius as the exact double (the code plus a bit-pattern delta).
    var exactRadius = false

    static let maxSteps = 8
    static let cosCount = 91
    static func weightOffset(steps m: Int) -> Int {
        var offset = 0
        for k in 1..<max(m, 1) { offset += 4 * k }
        return offset
    }
    static var weightCount: Int { (1...maxSteps).reduce(0) { $0 + 4 * $1 } }
    static var contextCount: Int { RydULayout.shared.total }

    static var defaults: RydUParams {
        var weights = [Int32](repeating: 0, count: weightCount)
        for m in 1...maxSteps {
            let offset = weightOffset(steps: m)
            let first: Int32 = m == 1 ? 4096 : 6144
            for a in 0..<2 { weights[offset + a * 2 + a] = first }
            if m >= 2 { for a in 0..<2 { weights[offset + 4 + a * 2 + a] = -2048 } }
        }
        let cosines = (0..<cosCount).map { Int32((cos(Double($0) * .pi / 180) * 4096).rounded()) }
        return RydUParams(priors: [UInt16](repeating: 32768, count: contextCount), weights: weights, cosQ: cosines)
    }
}

/// Context numbering. Both sides build it the same way, so a context is the same number in the encoder and the decoder.
struct RydULayout {
    let cont: Int
    let sameZone: Int
    let groupSame: Int
    let groupDelta: Int
    let nameKind: Int
    let nameRank: Int
    let nameOld: Int
    let paved: Int
    let indexDelta: Int
    let posCont: Int
    let posNear: Int
    let posAnchor: Int
    let nverts: Int
    let stepX: Int
    let stepY: Int
    let ringSign: Int
    let escape: Int
    let radiusK: Int
    let radiusSmall: Int
    let radiusTop: Int
    let deflection: Int
    let marker: Int
    let wordChar: Int
    let nameMore: Int
    let nameRankWord: Int
    let nameBlock: Int
    let total: Int

    static let stages = 6
    static let setSize = 10

    init() {
        var next = 0
        func take(_ n: Int) -> Int { defer { next += n }; return next }
        cont = take(4)
        sameZone = take(4)
        groupSame = take(4)
        groupDelta = take(RydUBitIO.signedContexts * 2)
        nameKind = take(8)
        nameRank = take(64)
        nameOld = take(RydUBitIO.gammaContexts)
        paved = take(4)
        indexDelta = take(RydUBitIO.signedContexts * 5)
        posCont = take(RydUBitIO.signedContexts * 2)
        posNear = take(RydUBitIO.signedContexts * 8)
        posAnchor = take(RydUBitIO.gammaContexts * 2)
        nverts = take(RydUBitIO.gammaContexts * 2)
        stepX = take(RydULayout.stages * 8 * 3 * 3 * RydULayout.setSize)
        stepY = take(RydULayout.stages * 8 * 3 * 3 * 3 * RydULayout.setSize)
        ringSign = take(8)
        escape = take(RydUBitIO.gammaContexts)
        radiusK = take(32)
        radiusSmall = take(32)
        radiusTop = take(32 * 16)
        deflection = take(32 * 12)
        marker = take(32 * 3)
        wordChar = take(64 * 256)
        nameMore = take(16)
        nameRankWord = take(RydUBitIO.gammaContexts * 3)
        nameBlock = take(RydUBitIO.gammaContexts)
        total = next
    }

    static let shared = RydULayout()
}

enum RydUField: Int, CaseIterable {
    case chain, zone, group, name, paved, index, position, vertexCount, firstStep, steps, radius, deflection, marker
    var label: String {
        switch self {
        case .chain: return "continuation flag"
        case .zone: return "id zone"
        case .group: return "county group"
        case .name: return "road name reference"
        case .paved: return "paved bit"
        case .index: return "id index"
        case .position: return "start position"
        case .vertexCount: return "vertex count"
        case .firstStep: return "first step"
        case .steps: return "later vertices"
        case .radius: return "radius"
        case .deflection: return "deflection"
        case .marker: return "marker"
        }
    }
}

// MARK: Curve record and model

struct RydUCurve: Equatable {
    var group = 0
    var zone = 0
    var index = 0
    var name = 0
    var paved = 0
    var radius = 0
    /// The radius as a double's bit pattern, used only when radius is 0 (no 0.01 ft code keeps every spoken output).
    var radiusBits: UInt64 = 0
    static let radiusUnit = 0.01
    var deflection = 0
    var marker = 0
    /// Longitude and latitude in 1e-5 degrees.
    var x: [Int] = []
    var y: [Int] = []
}

func rydUIntegerSquareRoot(_ n: Int) -> Int {
    if n < 2 { return max(0, n) }
    var guess = Int(Double(n).squareRoot())
    while guess * guess > n { guess -= 1 }
    while (guess + 1) * (guess + 1) <= n { guess += 1 }
    return guess
}

/// Encodes or decodes the curves of one block. One instance per block: the adaptive state starts from the priors
/// and the previous-curve state starts empty, so every block decodes on its own.
final class RydUBlockCoder {
    private let io: RydUBitIO
    private let params: RydUParams
    private let L = RydULayout.shared
    private let anchorX: Int
    private let anchorY: Int
    private let nameBase: Int

    private var previous: RydUCurve?
    private var previousCont = 0
    private var previousStart: (x: Int, y: Int)?
    private var recentNames: [Int] = []
    private var newNames = 0
    private var previousPaved = 0
    private var indexBucket = 0
    private var positionBucket = 0

    private static func magnitudeBucket(_ v: Int) -> Int {
        let bits = Int.bitWidth - abs(v).leadingZeroBitCount
        return bits <= 6 ? 0 : (bits <= 10 ? 1 : (bits <= 14 ? 2 : 3))
    }

    /// 5 m in lattice units (5 / 1.1132 m per 1e-5 degree) in Q12.
    static let ringLength = 18398
    static let recentLimit = 16

    init(io: RydUBitIO, params: RydUParams, anchorX: Int, anchorY: Int, nameBase: Int) {
        self.io = io
        self.params = params
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.nameBase = nameBase
    }

    /// Names this block introduced (indexes nameBase ..< nameBase + introducedNames).
    var introducedNames: Int { newNames }

    @inline(__always) private func at(_ field: RydUField) { io.field = field.rawValue }

    /// Codes one curve. When decoding, the argument is overwritten.
    func code(_ c: inout RydUCurve, first: Bool) {
        let enc = io.encoding
        var continues = 0
        at(.chain)
        if !first, let p = previous {
            let would = enc && c.name == p.name && c.paved == p.paved ? 1 : 0
            continues = io.bit(L.cont + previousCont, would)
        }
        let p = previous

        if continues == 1, let p = p {
            at(.zone)
            c.zone = io.bit(L.sameZone + 2, enc && c.zone == p.zone ? 1 : 0) == 1 ? p.zone : io.gamma(enc ? c.zone : 0, L.escape)
            at(.group)
            let sameGroup = io.bit(L.groupSame + 2, enc && c.group == p.group ? 1 : 0)
            c.group = sameGroup == 1 ? p.group : p.group + io.signed(enc ? c.group - p.group : 0, L.groupDelta)
            c.name = p.name
            c.paved = p.paved
            at(.index)
            c.index = p.index + io.signed(enc ? c.index - p.index : 0, L.indexDelta)
        } else {
            at(.zone)
            if let p = p {
                c.zone = io.bit(L.sameZone, enc && c.zone == p.zone ? 1 : 0) == 1 ? p.zone : io.gamma(enc ? c.zone : 0, L.escape)
            } else {
                c.zone = io.gamma(enc ? c.zone : 0, L.escape)
            }
            at(.group)
            if let p = p {
                let sameGroup = io.bit(L.groupSame, enc && c.group == p.group ? 1 : 0)
                c.group = sameGroup == 1 ? p.group : p.group + io.signed(enc ? c.group - p.group : 0, L.groupDelta + RydUBitIO.signedContexts)
            } else {
                c.group = io.gamma(enc ? c.group : 0, L.escape)
            }
            at(.name)
            codeName(&c)
            at(.paved)
            c.paved = io.bit(L.paved + previousPaved, enc ? c.paved : 0)
            at(.index)
            if let p = p {
                let delta = io.signed(enc ? c.index - p.index : 0, L.indexDelta + RydUBitIO.signedContexts * (1 + indexBucket))
                c.index = p.index + delta
                indexBucket = Self.magnitudeBucket(delta)
            } else {
                c.index = io.gamma(enc ? c.index : 0, L.escape)
            }
        }

        at(.position)
        var startX = 0
        var startY = 0
        if continues == 1, let p = p {
            let endX = p.x[p.x.count - 1]
            let endY = p.y[p.y.count - 1]
            let lastX = endX - p.x[p.x.count - 2]
            let lastY = endY - p.y[p.y.count - 2]
            let predictedX = endX + lastX * 8
            let predictedY = endY + lastY * 8
            startX = predictedX + io.signed(enc ? c.x[0] - predictedX : 0, L.posCont)
            startY = predictedY + io.signed(enc ? c.y[0] - predictedY : 0, L.posCont + RydUBitIO.signedContexts)
        } else if let s = previousStart {
            let stepX = io.signed(enc ? c.x[0] - s.x : 0, L.posNear + RydUBitIO.signedContexts * 2 * positionBucket)
            let stepY = io.signed(enc ? c.y[0] - s.y : 0, L.posNear + RydUBitIO.signedContexts * (2 * positionBucket + 1))
            startX = s.x + stepX
            startY = s.y + stepY
            positionBucket = Self.magnitudeBucket(max(abs(stepX), abs(stepY)))
        } else {
            startX = anchorX + io.gamma(enc ? c.x[0] - anchorX : 0, L.posAnchor)
            startY = anchorY + io.gamma(enc ? c.y[0] - anchorY : 0, L.posAnchor + RydUBitIO.gammaContexts)
        }
        at(.vertexCount)
        let count = 2 + io.gamma(enc ? c.x.count - 2 : 0, L.nverts + continues * RydUBitIO.gammaContexts)

        let cosQ = Int(params.cosQ[min(90, abs(startY) / 100_000)])
        var xs = [startX]
        var ys = [startY]
        xs.reserveCapacity(count)
        ys.reserveCapacity(count)
        var scale = 0
        for k in 1..<count {
            at(k == 1 ? .firstStep : .steps)
            var hint: (x: Int, y: Int)?
            if k == 1, continues == 1, let p = p {
                hint = (p.x[p.x.count - 1] - p.x[p.x.count - 2], p.y[p.y.count - 1] - p.y[p.y.count - 2])
            }
            let actualX = enc ? c.x[k] - xs[k - 1] : 0
            let actualY = enc ? c.y[k] - ys[k - 1] : 0
            let (dx, dy, spread) = codeStep(k: k, hint: hint, hinted: continues == 1, xs: xs, ys: ys, cosQ: cosQ, scale: scale, actualX: actualX, actualY: actualY)
            scale = spread
            xs.append(xs[k - 1] + dx)
            ys.append(ys[k - 1] + dy)
        }

        let deflectionOverflow = enc ? max(0, c.deflection - 511) : 0
        at(.radius)
        c.radius = codeRadius(enc ? c.radius : 0)
        if c.radius == 0 {
            var bitsValue: UInt64 = 0
            for shift in stride(from: 63, through: 0, by: -1) {
                bitsValue = bitsValue << 1 | UInt64(io.bypass(enc ? Int((c.radiusBits >> UInt64(shift)) & 1) : 0))
            }
            c.radiusBits = bitsValue
        } else if params.exactRadius {
            let base = (Double(c.radius) * RydUCurve.radiusUnit).bitPattern
            let delta = enc ? Int64(bitPattern: c.radiusBits &- base) : 0
            let zigzag = UInt64(bitPattern: (delta << 1) ^ (delta >> 63))
            let length = enc ? UInt64.bitWidth - zigzag.leadingZeroBitCount : 0
            var codedLength = 0
            for shift in stride(from: 6, through: 0, by: -1) {
                codedLength = codedLength << 1 | io.bypass(enc ? (length >> shift) & 1 : 0)
            }
            var magnitude: UInt64 = codedLength == 0 ? 0 : 1
            if codedLength > 1 {
                for shift in stride(from: codedLength - 2, through: 0, by: -1) {
                    magnitude = magnitude << 1 | UInt64(io.bypass(enc ? Int((zigzag >> UInt64(shift)) & 1) : 0))
                }
            }
            let signedDelta = Int64(bitPattern: magnitude >> 1) ^ -Int64(bitPattern: magnitude & 1)
            c.radiusBits = base &+ UInt64(bitPattern: signedDelta)
        }
        at(.deflection)
        let radiusBucket = c.radius < 10_000 ? 0 : (c.radius < 20_000 ? 1 : (c.radius < 30_000 ? 2 : 3))
        let lengthBucket = count <= 8 ? 0 : (count <= 13 ? 1 : 2)
        c.deflection = codeSmall(enc ? min(c.deflection, 511) : 0, base: L.deflection + 32 * (radiusBucket * 3 + lengthBucket), bits: 9)
        if c.deflection == 511 { c.deflection += io.gamma(enc ? deflectionOverflow : 0, L.escape) }
        at(.marker)
        c.marker = codeSmall(enc ? c.marker : 0, base: L.marker + 32 * lengthBucket, bits: 8)
        if !enc {
            c.x = xs
            c.y = ys
        }
        previous = c
        previousCont = continues
        previousStart = (startX, startY)
        previousPaved = c.paved
    }

    private func codeName(_ c: inout RydUCurve) {
        let enc = io.encoding
        var rank = Self.recentLimit
        if enc, let found = recentNames.firstIndex(of: c.name) { rank = found }
        let coded = io.tree(rank, bits: 5, L.nameRank)
        if coded < Self.recentLimit && coded < recentNames.count {
            c.name = recentNames[coded]
        } else {
            let isNew = io.bit(L.nameKind, enc && c.name >= nameBase + newNames ? 1 : 0)
            if isNew == 1 {
                c.name = nameBase + newNames
                newNames += 1
            } else {
                c.name = nameBase + newNames - 1 - io.gamma(enc ? nameBase + newNames - 1 - c.name : 0, L.nameOld)
            }
        }
        if let existing = recentNames.firstIndex(of: c.name) { recentNames.remove(at: existing) }
        recentNames.insert(c.name, at: 0)
        if recentNames.count > Self.recentLimit { recentNames.removeLast() }
    }

    /// The radius code (up to 16 bits): its bit length, then the four bits under the leading one with context, the rest raw.
    private func codeRadius(_ value: Int) -> Int {
        let enc = io.encoding
        let length = io.tree(enc ? Int.bitWidth - value.leadingZeroBitCount : 0, bits: 5, L.radiusK)
        if length <= 1 { return length }
        var result = 1
        var modelled = 1
        for position in stride(from: length - 2, through: 0, by: -1) {
            let b = enc ? (value >> position) & 1 : 0
            if modelled <= 4 {
                result = result << 1 | io.bit(L.radiusTop + length * 16 + (result & 15), b)
                modelled += 1
            } else {
                result = result << 1 | io.bypass(b)
            }
        }
        return result
    }

    private func codeSmall(_ value: Int, base: Int, bits: Int) -> Int {
        let enc = io.encoding
        let modelled = min(5, bits)
        let low = bits - modelled
        var result = io.tree(enc ? value >> low : 0, bits: modelled, base)
        for shift in stride(from: low - 1, through: 0, by: -1) {
            result = result << 1 | io.bypass(enc ? (value >> shift) & 1 : 0)
        }
        return result
    }

    /// One vertex step. Returns the step and a small noise class for the next step's context.
    private func codeStep(k: Int, hint: (x: Int, y: Int)?, hinted: Bool, xs: [Int], ys: [Int], cosQ: Int, scale: Int, actualX: Int, actualY: Int) -> (Int, Int, Int) {
        let enc = io.encoding
        let ringLength = Self.ringLength
        var steps: [(x: Int, y: Int)] = []
        if k >= 2 {
            let m = min(k - 1, RydUParams.maxSteps)
            for j in 1...m { steps.append((xs[k - j] - xs[k - j - 1], ys[k - j] - ys[k - j - 1])) }
        } else if let h = hint {
            steps.append(h)
        }
        var predictedX = 0
        var predictedY = 0
        var havePrediction = false
        if !steps.isEmpty {
            let offset = RydUParams.weightOffset(steps: steps.count)
            var sumX = 0
            var sumY = 0
            for (j, step) in steps.enumerated() {
                let fx = step.x * cosQ
                let fy = step.y * 4096
                let w = offset + j * 4
                sumX += Int(params.weights[w]) * fx + Int(params.weights[w + 1]) * fy
                sumY += Int(params.weights[w + 2]) * fx + Int(params.weights[w + 3]) * fy
            }
            sumX = (sumX + 2048) >> 12
            sumY = (sumY + 2048) >> 12
            let magnitude = rydUIntegerSquareRoot(sumX * sumX + sumY * sumY)
            if magnitude > 0 {
                sumX = sumX * ringLength / magnitude
                sumY = sumY * ringLength / magnitude
                predictedX = sumX * 4096 / max(cosQ, 1)
                predictedY = sumY
                havePrediction = true
            }
        }
        if !havePrediction {
            let dx = codeSymbol(enc ? actualX : 0, base: L.stepX + (5 * 8 * 3 * 3) * RydULayout.setSize)
            let metricX = dx * cosQ
            let magnitude = rydUIntegerSquareRoot(max(0, ringLength * ringLength - metricX * metricX))
            let ring = (magnitude + 2048) >> 12
            let negative = io.bit(L.ringSign, enc && actualY < 0 ? 1 : 0)
            let residual = codeSymbol(enc ? abs(actualY) - ring : 0, base: L.stepY + (5 * 8 * 3 * 3 * 3) * RydULayout.setSize)
            let magnitudeY = max(0, ring + residual)
            return (dx, negative == 1 ? -magnitudeY : magnitudeY, min(2, abs(residual)))
        }
        let stage = k == 1 ? (hinted ? 0 : 3) : (k == 2 ? 1 : 2)
        var bend = 0
        if steps.count >= 2 {
            let cross = abs(steps[0].x * steps[1].y - steps[0].y * steps[1].x)
            bend = cross <= 1 ? 0 : (cross <= 5 ? 1 : 2)
        }
        let floorX = predictedX >> 12
        let fracX = (predictedX & 4095) >> 9
        let setX = (((stage * 8 + fracX) * 3 + scale) * 3 + bend) * RydULayout.setSize
        let rx = codeSymbol(enc ? actualX - floorX : 0, base: L.stepX + setX)
        let floorY = predictedY >> 12
        let fracY = (predictedY & 4095) >> 9
        let rxBucket = rx == 0 ? 0 : (rx > 0 ? 1 : 2)
        let setY = ((((stage * 8 + fracY) * 3 + scale) * 3 + bend) * 3 + rxBucket) * RydULayout.setSize
        let ry = codeSymbol(enc ? actualY - floorY : 0, base: L.stepY + setY)
        return (floorX + rx, floorY + ry, min(2, (abs(rx) + abs(ry) + 1) / 2))
    }

    /// A small signed residual: zero flag, sign, unary magnitude with context, gamma escape. 10 contexts from base.
    private func codeSymbol(_ value: Int, base: Int) -> Int {
        let enc = io.encoding
        if io.bit(base, enc && value == 0 ? 1 : 0) == 1 { return 0 }
        let negative = io.bit(base + 1, enc && value < 0 ? 1 : 0)
        let magnitude = enc ? abs(value) : 0
        var m = 1
        while m <= 7 {
            if io.bit(base + 1 + m, enc && magnitude == m ? 1 : 0) == 1 { return negative == 1 ? -m : m }
            m += 1
        }
        let extra = io.gamma(enc ? magnitude - 8 : 0, L.escape)
        return negative == 1 ? -(8 + extra) : 8 + extra
    }
}

// MARK: Road names

/// Road names are stored as sequences of words. A national dictionary lists the words by frequency (rank 0 is the most
/// common), a name is a list of ranks, and the name table lists names in the order the blocks first use them.
/// Both are cut into small independent streams so a lookup decodes only the streams it needs.
enum RydUNameCoder {
    static let namesPerStream = 64
    static let wordsPerStream = 128

    /// Words as UTF-8 byte strings, each ended by a zero byte, with the previous byte as context.
    static func codeWords(_ words: [[UInt8]], count: Int, io: RydUBitIO) -> [[UInt8]] {
        let L = RydULayout.shared
        var out: [[UInt8]] = []
        var previous = 0
        for i in 0..<count {
            var word: [UInt8] = []
            previous = 0
            var position = 0
            while true {
                let actual = io.encoding ? (position < words[i].count ? Int(words[i][position]) : 0) : 0
                var node = 1
                for shift in stride(from: 7, through: 0, by: -1) {
                    node = node << 1 | io.bit(L.wordChar + (previous & 63) * 256 + node, (actual >> shift) & 1)
                }
                let byte = node & 255
                if byte == 0 { break }
                word.append(UInt8(byte))
                previous = byte
                position += 1
            }
            out.append(word)
        }
        return out
    }

    /// Names as word rank lists, each with the index of the first block that uses it (non-decreasing).
    static func codeNames(_ names: [(words: [Int], firstBlock: Int)], count: Int, firstBlockBase: Int, io: RydUBitIO) -> [(words: [Int], firstBlock: Int)] {
        let L = RydULayout.shared
        var out: [(words: [Int], firstBlock: Int)] = []
        var block = firstBlockBase
        for i in 0..<count {
            var words: [Int] = []
            var previousRank = 0
            var position = 0
            while true {
                let more: Int
                if position == 0 {
                    more = 1
                } else {
                    let rankClass = previousRank < 2 ? 0 : (previousRank < 16 ? 1 : (previousRank < 256 ? 2 : 3))
                    more = io.bit(L.nameMore + min(position - 1, 3) * 4 + rankClass, io.encoding && position < names[i].words.count ? 1 : 0)
                }
                if more == 0 { break }
                let rank = io.gamma(io.encoding ? names[i].words[position] : 0, L.nameRankWord + min(position, 2) * RydUBitIO.gammaContexts)
                words.append(rank)
                previousRank = rank
                position += 1
            }
            block += io.gamma(io.encoding ? names[i].firstBlock - block : 0, L.nameBlock)
            out.append((words, block))
        }
        return out
    }
}
