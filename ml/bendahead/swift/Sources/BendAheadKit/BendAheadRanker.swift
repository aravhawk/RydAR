import Foundation

/// One tanh hidden layer and two linear heads, as in `ml/bendahead/model.py`.
public struct BendNetWeights: Codable, Equatable {
    public var nIn: Int
    public var hidden: Int
    public var W: [[Double]]
    public var b: [Double]
    public var wc: [Double]
    public var bc: Double
    public var wr: [Double]
    public var br: Double
    public var onsetScaleM: Double
    public var onsetMaxM: Double

    enum CodingKeys: String, CodingKey {
        case nIn = "n_in", hidden, W, b, wc, bc, wr, br
        case onsetScaleM = "onset_scale_m", onsetMaxM = "onset_max_m"
    }

    var params: Int { hidden * nIn + 3 * hidden + 2 }

    /// (probability drivers slow before entry, onset meters before entry)
    func predict(_ x: [Double], scratch: inout [Double]) -> (Double, Double) {
        for j in 0..<hidden {
            var z = 0.0
            let row = W[j]
            for q in 0..<nIn { z += row[q] * x[q] }
            scratch[j] = tanh(z + b[j])
        }
        var logit = 0.0, reg = 0.0
        for j in 0..<hidden { logit += wc[j] * scratch[j] }
        for j in 0..<hidden { reg += wr[j] * scratch[j] }
        logit += bc
        reg += br
        let p: Double
        if logit >= 0 { p = 1 / (1 + exp(-logit)) } else { let e = exp(logit); p = e / (1 + e) }
        return (p, min(onsetMaxM, max(0, reg * onsetScaleM)))
    }
}

struct OnDeviceFile: Codable {
    var format: String
    var licenseStatus: String
    var distribution: String
    var geometry: BendGeometryConfig
    var models: [BendNetWeights]

    enum CodingKeys: String, CodingKey {
        case format, geometry, models, distribution
        case licenseStatus = "license_status"
    }
}

/// A bend on the road ahead and how high it should sit in a review or prefetch order.
///
/// `priority` orders bends. It is not a speed and not a gate: callers must not use it
/// to set, raise, or lower an advisory speed, or to suppress, delay, or silence a warning.
public struct RankedBend: Equatable {
    public var entryIndex: Int
    public var apexIndex: Int
    public var minRadiusM: Double
    public var deflectionDeg: Double
    public var priority: Double
    public var onsetMetersBeforeEntry: Double
    public var profile: [Double]
}

public enum BendAheadError: Error, Equatable {
    case unsupportedFormat(String)
    case shapeMismatch(String)
}

public final class BendAheadRanker {
    public let geometry: BendGeometryConfig
    public let models: [BendNetWeights]
    public let licenseStatus: String
    private var scratch: [Double]

    public var parameterCount: Int { models.reduce(0) { $0 + $1.params } }

    public init(jsonData: Data) throws {
        let file = try JSONDecoder().decode(OnDeviceFile.self, from: jsonData)
        guard file.format == "bendahead-ondevice-v1" else { throw BendAheadError.unsupportedFormat(file.format) }
        for m in file.models {
            guard m.nIn == file.geometry.profileStationsM.count, m.W.count == m.hidden, m.W.allSatisfy({ $0.count == m.nIn }),
                  m.b.count == m.hidden, m.wc.count == m.hidden, m.wr.count == m.hidden else {
                throw BendAheadError.shapeMismatch("model input does not match \(file.geometry.profileStationsM.count) stations")
            }
        }
        geometry = file.geometry
        models = file.models
        licenseStatus = file.licenseStatus
        scratch = [Double](repeating: 0, count: file.models.map(\.hidden).max() ?? 0)
    }

    /// Every bend on a travel-order polyline (local meters), scored by the seed ensemble.
    public func rank(_ points: [BendPoint]) -> [RankedBend] {
        let rp = BendGeometry.resample(points, step: geometry.stepM)
        let kappa = BendGeometry.signedCurvature(rp, config: geometry)
        return BendGeometry.detectBends(kappa, config: geometry).map { bend in
            let x = BendGeometry.profile(kappa, entry: bend.start, sign: bend.sign, config: geometry)
            let (p, onset) = score(x)
            return RankedBend(entryIndex: bend.start, apexIndex: bend.apex, minRadiusM: bend.minRadiusM,
                              deflectionDeg: bend.deflectionDeg, priority: p, onsetMetersBeforeEntry: onset, profile: x)
        }
    }

    public func score(_ profile: [Double]) -> (Double, Double) {
        var sp = 0.0, so = 0.0
        for m in models {
            let (p, o) = m.predict(profile, scratch: &scratch)
            sp += p
            so += o
        }
        let n = Double(models.count)
        return (sp / n, so / n)
    }
}
