// Core ML benchmark and parity dump for RydAR road-surface packages (WS19). macOS only.
//
//   swiftc -O tools/mac/coremlbench/main.swift -o /tmp/coremlbench
//   /tmp/coremlbench ios/RydAR/RoadSurface.mlpackage --out result.json [--images dir] [--iters 300] [--warmup 30]
//
// For each MLComputeUnits setting it records compile time, load times, first-prediction latency, steady-state
// latency (raw MLModel.prediction and the Vision path the app uses), and the three output heads for every
// PNG in --images (for numeric parity against a PyTorch/torch-evaluator reference). It also asks MLComputePlan
// which compute device each operation prefers and which operations the Neural Engine cannot run.
import CoreML
import CoreVideo
import Foundation
import ImageIO
import Vision

struct Options {
    var package = ""
    var out = "coremlbench.json"
    var images: String?
    var iters = 300
    var warmup = 30
}

func parse() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "--out": o.out = args.removeFirst()
        case "--images": o.images = args.removeFirst()
        case "--iters": o.iters = Int(args.removeFirst())!
        case "--warmup": o.warmup = Int(args.removeFirst())!
        default: o.package = a
        }
    }
    return o
}

func ms(_ ns: UInt64) -> Double { Double(ns) / 1_000_000.0 }
func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

func stats(_ xs: [Double]) -> [String: Double] {
    let s = xs.sorted()
    func q(_ p: Double) -> Double { s[min(s.count - 1, Int(p * Double(s.count)))] }
    return ["n": Double(s.count), "mean_ms": s.reduce(0, +) / Double(s.count), "p50_ms": q(0.5), "p95_ms": q(0.95), "p99_ms": q(0.99), "min_ms": s.first!, "max_ms": s.last!]
}

func pixelBuffer(png: URL?) -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, 224, 224, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
    let pb = buffer!
    CVPixelBufferLockBaseAddress(pb, [])
    defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    let ctx = CGContext(
        data: CVPixelBufferGetBaseAddress(pb), width: 224, height: 224, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    if let png, let src = CGImageSourceCreateWithURL(png as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: 224, height: 224))
    } else {
        let p = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<(CVPixelBufferGetBytesPerRow(pb) * 224) { p[i] = UInt8.random(in: 0...255) }
    }
    return pb
}

func heads(_ out: MLFeatureProvider) -> [String: [Double]] {
    var r: [String: [Double]] = [:]
    for name in ["material", "friction", "uneven"] {
        guard let arr = out.featureValue(for: name)?.multiArrayValue else { continue }
        r[name] = (0..<arr.count).map { arr[$0].doubleValue }
    }
    return r
}

func dirSize(_ url: URL) -> Int {
    var total = 0
    if let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
        for case let f as URL in e { total += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
    }
    return total
}

let o = parse()
let packageURL = URL(fileURLWithPath: o.package)
var report: [String: Any] = ["package": o.package, "iters": o.iters, "warmup": o.warmup]
report["package_bytes"] = dirSize(packageURL)

let tCompile = now()
let compiled = try MLModel.compileModel(at: packageURL)
report["compile_ms"] = ms(now() - tCompile)
report["mlmodelc_bytes"] = dirSize(compiled)

let imageURLs: [URL] = {
    guard let d = o.images else { return [] }
    return ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
}()

let unitSets: [(String, MLComputeUnits)] = [("cpuOnly", .cpuOnly), ("cpuAndGPU", .cpuAndGPU), ("cpuAndNeuralEngine", .cpuAndNeuralEngine), ("all", .all)]
var perUnit: [String: Any] = [:]
var parity: [String: Any] = [:]

for (name, units) in unitSets {
    let cfg = MLModelConfiguration()
    cfg.computeUnits = units
    var loads: [Double] = []
    var model: MLModel!
    for _ in 0..<4 {
        let t = now()
        model = try MLModel(contentsOf: compiled, configuration: cfg)
        loads.append(ms(now() - t))
    }
    let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pixelBuffer(png: imageURLs.first))])
    let tFirst = now()
    _ = try model.prediction(from: input)
    let first = ms(now() - tFirst)
    for _ in 0..<o.warmup { _ = try model.prediction(from: input) }
    var lat: [Double] = []
    for _ in 0..<o.iters {
        let t = now()
        _ = try model.prediction(from: input)
        lat.append(ms(now() - t))
    }
    var entry: [String: Any] = ["load_first_ms": loads[0], "load_next_median_ms": loads.dropFirst().sorted()[1], "first_prediction_ms": first, "predict": stats(lat)]

    let vnModel = try VNCoreMLModel(for: model)
    let request = VNCoreMLRequest(model: vnModel)
    request.imageCropAndScaleOption = .scaleFill
    let buf = pixelBuffer(png: imageURLs.first)
    var vlat: [Double] = []
    for i in 0..<(o.warmup + o.iters) {
        let t = now()
        try VNImageRequestHandler(cvPixelBuffer: buf, orientation: .up, options: [:]).perform([request])
        if i >= o.warmup { vlat.append(ms(now() - t)) }
    }
    entry["vision_path"] = stats(vlat)
    perUnit[name] = entry

    var outs: [String: Any] = [:]
    for url in imageURLs {
        let f = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pixelBuffer(png: url))])
        outs[url.lastPathComponent] = heads(try model.prediction(from: f))
    }
    parity[name] = outs
    print("\(name): p50 \(String(format: "%.3f", stats(lat)["p50_ms"]!)) ms, load \(String(format: "%.1f", loads[0])) ms")
}
report["compute_units"] = perUnit
report["outputs"] = parity

let planCfg = MLModelConfiguration()
planCfg.computeUnits = .all
let plan = try await MLComputePlan.load(contentsOf: compiled, configuration: planCfg)
if case .program(let program) = plan.modelStructure, let main = program.functions["main"] {
    var byOp: [String: [String: Int]] = [:]
    var notANE: [[String: Any]] = []
    var totalWeight = 0.0
    var weightByDevice: [String: Double] = [:]
    func deviceName(_ d: MLComputeDevice) -> String {
        switch d {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .neuralEngine: return "ANE"
        @unknown default: return "other"
        }
    }
    var opCount = 0
    for op in main.block.operations {
        guard let usage = plan.deviceUsage(for: op) else { continue }
        opCount += 1
        let pref = deviceName(usage.preferred)
        let supported = usage.supported.map(deviceName)
        byOp[op.operatorName, default: [:]][pref, default: 0] += 1
        let w = plan.estimatedCost(of: op)?.weight ?? 0
        totalWeight += w
        weightByDevice[pref, default: 0] += w
        if !supported.contains("ANE") { notANE.append(["op": op.operatorName, "preferred": pref, "supported": supported, "outputs": op.outputs.map { $0.name }]) }
    }
    report["compute_plan"] = [
        "operations_with_device": opCount,
        "preferred_device_by_op_type": byOp,
        "cost_weight_share_by_preferred_device": weightByDevice.mapValues { totalWeight > 0 ? $0 / totalWeight : 0 },
        "ops_not_supported_on_ane": notANE,
    ] as [String: Any]
} else {
    report["compute_plan"] = "not a mlProgram"
}

let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
try data.write(to: URL(fileURLWithPath: o.out))
try? FileManager.default.removeItem(at: compiled)
print("wrote", o.out)
