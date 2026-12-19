import Foundation

/// Geometry constants. They must match `ml/bendahead/geometry.py`; the exported
/// weights file carries the Python values and `BendAheadRanker` checks them.
public struct BendGeometryConfig: Codable, Equatable {
    public var stepM: Double = 1.0
    public var curvatureHalfWindowM: Double = 10.0
    public var bendOnCurvature: Double = 1.0 / 150.0
    public var bendMinDeflectionDeg: Double = 15.0
    public var bendMaxMinRadiusM: Double = 100.0
    public var bendMergeGapM: Double = 4.0
    public var profileStationsM: [Double] = (-20...20).map { Double($0 * 4) }
    public var profileSmoothM: Double = 2.0
    public var curvatureScale: Double = 50.0

    public init() {}

    enum CodingKeys: String, CodingKey {
        case stepM = "step_m"
        case curvatureHalfWindowM = "curvature_half_window_m"
        case bendOnCurvature = "bend_on_curvature"
        case bendMinDeflectionDeg = "bend_min_deflection_deg"
        case bendMaxMinRadiusM = "bend_max_min_radius_m"
        case bendMergeGapM = "bend_merge_gap_m"
        case profileStationsM = "profile_stations_m"
        case profileSmoothM = "profile_smooth_m"
        case curvatureScale = "curvature_scale"
    }
}

public struct BendPoint: Equatable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct DetectedBend: Equatable {
    public var start: Int
    public var end: Int
    public var apex: Int
    public var sign: Int
    public var minRadiusM: Double
    public var deflectionDeg: Double
    public var lengthM: Double
}

/// Python's round(): halves go to the even neighbor.
@inline(__always) func pyRound(_ v: Double) -> Int { Int(v.rounded(.toNearestOrEven)) }

@inline(__always) func dist(_ a: BendPoint, _ b: BendPoint) -> Double {
    let dx = a.x - b.x, dy = a.y - b.y
    return (dx * dx + dy * dy).squareRoot()
}

func wrapAngle(_ angle: Double) -> Double {
    var a = angle
    while a > Double.pi { a -= 2 * Double.pi }
    while a <= -Double.pi { a += 2 * Double.pi }
    return a
}

public enum BendGeometry {
    /// Points every `step` meters along a travel-order polyline.
    public static func resample(_ points: [BendPoint], step: Double) -> [BendPoint] {
        var clean: [BendPoint] = []
        clean.reserveCapacity(points.count)
        for p in points where clean.isEmpty || dist(p, clean[clean.count - 1]) > 1e-6 {
            clean.append(p)
        }
        guard clean.count >= 2 else { return clean }
        var total = 0.0
        for i in 0..<(clean.count - 1) { total += dist(clean[i], clean[i + 1]) }
        var out = [clean[0]]
        out.reserveCapacity(Int(total / step) + 2)
        var seg = 0
        var segStart = 0.0
        var segLen = dist(clean[0], clean[1])
        var s = step
        while s <= total + 1e-9 {
            while s > segStart + segLen && seg < clean.count - 2 {
                segStart += segLen
                seg += 1
                segLen = dist(clean[seg], clean[seg + 1])
            }
            let u = segLen == 0 ? 0.0 : min(1.0, (s - segStart) / segLen)
            let a = clean[seg], b = clean[seg + 1]
            out.append(BendPoint(x: a.x + u * (b.x - a.x), y: a.y + u * (b.y - a.y)))
            s += step
        }
        return out
    }

    public static func signedCurvature(_ points: [BendPoint], config: BendGeometryConfig) -> [Double] {
        let n = points.count
        guard n >= 3 else { return [Double](repeating: 0, count: n) }
        var hd = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            hd[i] = atan2(points[i + 1].y - points[i].y, points[i + 1].x - points[i].x)
        }
        let h = max(1, pyRound(config.curvatureHalfWindowM / config.stepM))
        var out = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let a = max(0, i - h)
            let b = min(hd.count - 1, i + h - 1)
            if b <= a { continue }
            out[i] = wrapAngle(hd[b] - hd[a]) / (Double(b - a) * config.stepM)  // midpoint to midpoint
        }
        return out
    }

    public static func detectBends(_ kappa: [Double], config: BendGeometryConfig) -> [DetectedBend] {
        var runs: [(Int, Int, Int)] = []
        var i = 0
        let n = kappa.count
        let on = config.bendOnCurvature
        while i < n {
            if abs(kappa[i]) >= on {
                let sign = kappa[i] > 0 ? 1 : -1
                var j = i
                while j + 1 < n && abs(kappa[j + 1]) >= on && (kappa[j + 1] > 0) == (sign > 0) { j += 1 }
                runs.append((i, j, sign))
                i = j + 1
            } else {
                i += 1
            }
        }
        let gap = pyRound(config.bendMergeGapM / config.stepM)
        var merged: [(Int, Int, Int)] = []
        for r in runs {
            if let last = merged.last, last.2 == r.2, r.0 - last.1 - 1 <= gap {
                merged[merged.count - 1].1 = r.1
            } else {
                merged.append(r)
            }
        }
        var bends: [DetectedBend] = []
        for (start, end, sign) in merged {
            var top = 0.0
            var sum = 0.0
            for k in start...end {
                top = max(top, abs(kappa[k]))
                sum += kappa[k]
            }
            // First sample within 1e-12 of the peak, as in geometry.py (plateaus; float rounding).
            var apex = start
            while abs(kappa[apex]) < top - 1e-12 { apex += 1 }
            let peak = abs(kappa[apex])
            guard peak > 0 else { continue }
            let rmin = 1.0 / peak
            let deg = abs(sum * config.stepM) * (180.0 / Double.pi)
            if deg < config.bendMinDeflectionDeg || rmin > config.bendMaxMinRadiusM { continue }
            bends.append(DetectedBend(start: start, end: end, apex: apex, sign: sign, minRadiusM: rmin,
                                      deflectionDeg: deg, lengthM: Double(end - start + 1) * config.stepM))
        }
        return bends
    }

    /// Bend-relative curvature at fixed stations around entry, in travel order.
    public static func profile(_ kappa: [Double], entry: Int, sign: Int, config: BendGeometryConfig) -> [Double] {
        let half = pyRound(config.profileSmoothM / config.stepM)
        var out: [Double] = []
        out.reserveCapacity(config.profileStationsM.count)
        for off in config.profileStationsM {
            let c = entry + pyRound(off / config.stepM)
            let lo = c - half, hi = c + half
            var sum = 0.0
            var count = 0
            var k = max(0, lo)
            while k <= min(kappa.count - 1, hi) {
                sum += kappa[k]
                count += 1
                k += 1
            }
            let mean = count > 0 ? sum / Double(hi - lo + 1) : 0.0
            out.append(asinh(Double(sign) * mean * config.curvatureScale))
        }
        return out
    }
}
