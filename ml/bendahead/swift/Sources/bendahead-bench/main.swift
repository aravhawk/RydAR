// Parity and latency check for the BendAhead ranker.
//
//   swift run -c release bendahead-bench <bendahead_ondevice.json> <parity_fixture.json> [iterations]
//
// Parity: every bend and score must match the Python export. Latency: wall time per
// road (resample, curvature, bend detection, profile, ensemble) and per forward pass,
// on whatever machine runs this. Run it on an iPhone (or an Apple-silicon Mac as a
// stand-in) for iPhone-class numbers; a Linux x86 run is not an iPhone number.
import BendAheadKit
import Foundation
#if canImport(Darwin)
import Darwin
#endif

struct FixtureBend: Decodable {
    var entry_index: Int
    var apex_index: Int
    var profile: [Double]
    var score: Double
    var onset_m: Double
    var fixed_score: Double?
}

struct FixtureRoad: Decodable {
    var points: [[Double]]
    var bends: [FixtureBend]
}

struct Fixture: Decodable { var roads: [FixtureRoad] }

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

func peakRSSBytes() -> Int? {
    #if os(Linux)
    guard let s = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return nil }
    for line in s.split(separator: "\n") where line.hasPrefix("VmHWM:") {
        let kb = line.split(separator: " ").compactMap { Int($0) }.first
        return kb.map { $0 * 1024 }
    }
    return nil
    #elseif canImport(Darwin)
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Int(usage.ru_maxrss)  // bytes on Darwin
    #else
    return nil
    #endif
}

func percentile(_ xs: [Double], _ p: Double) -> Double {
    let s = xs.sorted()
    return s[min(s.count - 1, Int(p * Double(s.count - 1)))]
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write("usage: bendahead-bench <weights.json> <parity_fixture.json> [iterations]\n".data(using: .utf8)!)
    exit(2)
}
let rssBefore = peakRSSBytes()
let ranker = try BendAheadRanker(jsonData: Data(contentsOf: URL(fileURLWithPath: args[1])))
let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
let iterations = args.count > 3 ? Int(args[3]) ?? 200 : 200
let roads = fixture.roads.map { $0.points.map { BendPoint(x: $0[0], y: $0[1]) } }

var maxProfileDiff = 0.0, maxScoreDiff = 0.0, maxOnsetDiff = 0.0, maxFixedDiff = 0.0
var mismatches: [String] = []
var bends = 0
for (i, road) in fixture.roads.enumerated() {
    let got = ranker.rank(roads[i])
    if got.count != road.bends.count {
        mismatches.append("road \(i): \(got.count) bends, Python \(road.bends.count)")
        continue
    }
    for (g, e) in zip(got, road.bends) {
        bends += 1
        if g.entryIndex != e.entry_index || g.apexIndex != e.apex_index {
            mismatches.append("road \(i): entry \(g.entryIndex)/\(e.entry_index) apex \(g.apexIndex)/\(e.apex_index)")
        }
        for (a, b) in zip(g.profile, e.profile) { maxProfileDiff = max(maxProfileDiff, abs(a - b)) }
        maxScoreDiff = max(maxScoreDiff, abs(g.priority - e.score))
        maxOnsetDiff = max(maxOnsetDiff, abs(g.onsetMetersBeforeEntry - e.onset_m))
    }
    let fixed = FixedBendRanker.rank(roads[i], config: ranker.geometry)
    for (f, e) in zip(fixed, road.bends) {
        if let want = e.fixed_score { maxFixedDiff = max(maxFixedDiff, abs(f.score - want)) }
    }
}
let parityOK = mismatches.isEmpty && maxProfileDiff < 1e-9 && maxScoreDiff < 1e-9 && maxOnsetDiff < 1e-7 && maxFixedDiff < 1e-9

var roadMicros: [Double] = []
var sink = 0.0
for _ in 0..<iterations {
    for road in roads {
        let t0 = now()
        let r = ranker.rank(road)
        let t1 = now()
        sink += r.first?.priority ?? 0
        roadMicros.append(Double(t1 - t0) / 1000)
    }
}
var forwardMicros: [Double] = []
let x = fixture.roads.first(where: { !$0.bends.isEmpty })?.bends[0].profile ?? [Double](repeating: 0.1, count: 41)
for _ in 0..<(iterations * 50) {
    let t0 = now()
    let (p, _) = ranker.score(x)
    let t1 = now()
    sink += p
    forwardMicros.append(Double(t1 - t0) / 1000)
}
let roadMeters = roads.map { pts -> Double in
    zip(pts, pts.dropFirst()).reduce(0) { $0 + (($1.1.x - $1.0.x) * ($1.1.x - $1.0.x) + ($1.1.y - $1.0.y) * ($1.1.y - $1.0.y)).squareRoot() }
}
#if os(Linux)
let platform = "Linux (not an iPhone)"
#elseif os(iOS)
let platform = "iOS"
#else
let platform = "macOS"
#endif
let report: [String: Any] = [
    "platform": platform,
    "license_status": ranker.licenseStatus,
    "parity_ok": parityOK,
    "parity_bends": bends,
    "parity_mismatches": mismatches,
    "max_profile_diff": maxProfileDiff,
    "max_score_diff": maxScoreDiff,
    "max_onset_diff_m": maxOnsetDiff,
    "max_fixed_score_diff": maxFixedDiff,
    "params": ranker.parameterCount,
    "weights_float64_bytes": ranker.parameterCount * 8,
    "road_mean_m": roadMeters.reduce(0, +) / Double(roadMeters.count),
    "road_us_median": percentile(roadMicros, 0.5),
    "road_us_p99": percentile(roadMicros, 0.99),
    "forward_us_median": percentile(forwardMicros, 0.5),
    "forward_us_p99": percentile(forwardMicros, 0.99),
    "peak_rss_bytes_before_load": rssBefore ?? -1,
    "peak_rss_bytes": peakRSSBytes() ?? -1,
    "sink": sink > -1 ? 0 : 1,
]
let out = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
print(String(data: out, encoding: .utf8)!)
exit(parityOK ? 0 : 1)
