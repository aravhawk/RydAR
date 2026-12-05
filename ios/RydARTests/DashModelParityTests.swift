import CoreML
import CoreVideo
import XCTest
@testable import RydAR

/// Checks the bundled second dash model (`RoadSurfaceV2`) against the PyTorch checkpoint it was converted from,
/// and prints how long one prediction takes on this machine. The expected probabilities come from
/// ml/ws17/check_package.py's checkpoint path (PyTorch fp32, temperature applied) on three deterministic
/// test images; the images are drawn by `pattern` below, which is the same formula as the Python side.
final class DashModelParityTests: XCTestCase {
    private static let expected: [DashModelChoice: [[[Double]]]] = [
        .best: [[[0.9461, 0.0539, 0], [0.2961, 0.031, 0.0453, 0.6276, 0], [0.933, 0.0402, 0.0268, 0]],
            [[0.9478, 0.0522, 0], [0.125, 0.4348, 0.0776, 0.3626, 0], [0.9499, 0.0325, 0.0176, 0]],
            [[0.9669, 0.0331, 0], [0.0303, 0.1733, 0.748, 0.0485, 0], [0.9332, 0.0196, 0.0472, 0]]],
        .clearedOnly: [[[0.931, 0.0689, 0.0001], [0.1626, 0.8366, 0.0003, 0.0004, 0.0001], [0.8681, 0.0742, 0.0576, 0]],
            [[0.8453, 0.1547, 0], [0.6057, 0.3936, 0.0003, 0.0004, 0], [0.2399, 0.6679, 0.0921, 0]],
            [[0.9451, 0.0544, 0.0005], [0.431, 0.5656, 0.001, 0.0013, 0.0011], [0.8073, 0.0677, 0.1248, 0.0002]]],
    ]

    private func pattern(_ k: Int, x: Int, y: Int, c: Int) -> UInt8 {
        let v: Int
        switch k {
        case 0: v = (x + y) / 2 + 20 * c
        case 1: v = ((x / 16 + y / 16) % 2) * 160 + 40 + 15 * c
        default: v = x * 3 / 4 + 100 * ((y / 56) % 2) + 30 * c
        }
        return UInt8(v % 256)
    }

    private func pixelBuffer(_ k: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 224, 224, kCVPixelFormatType_32BGRA, nil, &buffer)
        let pixels = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        for y in 0..<224 {
            for x in 0..<224 {
                let p = base + y * stride + x * 4
                p[0] = pattern(k, x: x, y: y, c: 2)
                p[1] = pattern(k, x: x, y: y, c: 1)
                p[2] = pattern(k, x: x, y: y, c: 0)
                p[3] = 255
            }
        }
        return pixels
    }

    private func model(units: MLComputeUnits) throws -> MLModel {
        let url = try XCTUnwrap(Bundle.main.url(forResource: DashModelPreference.resource, withExtension: "mlmodelc"))
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        return try MLModel(contentsOf: url, configuration: configuration)
    }

    private func probabilities(_ output: MLFeatureProvider, _ name: String) throws -> [Double] {
        let array = try XCTUnwrap(output.featureValue(for: name)?.multiArrayValue)
        return (0..<array.count).map { array[$0].doubleValue }
    }

    func testTheBundledModelMatchesItsCheckpoint() throws {
        try XCTSkipUnless(DashModelPreference.isBundled(), "no second dash model in this build")
        let net = try model(units: .cpuOnly)
        let want = try XCTUnwrap(Self.expected[DashModelChoice.bundled])
        for k in 0..<3 {
            let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pixelBuffer(k))])
            let output = try net.prediction(from: input)
            for (h, name) in ["material", "friction", "uneven"].enumerated() {
                let got = try probabilities(output, name)
                XCTAssertEqual(got.count, want[k][h].count, "\(name) class count")
                for (a, b) in zip(got, want[k][h]) {
                    XCTAssertEqual(a, b, accuracy: 0.05, "\(name) of test image \(k)")
                }
            }
        }
    }

    func testPredictionLatencyOnThisMachine() throws {
        try XCTSkipUnless(DashModelPreference.isBundled(), "no second dash model in this build")
        for (label, units) in [("cpuOnly", MLComputeUnits.cpuOnly), ("all", MLComputeUnits.all)] {
            let net = try model(units: units)
            let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pixelBuffer(0))])
            _ = try net.prediction(from: input)
            var millis: [Double] = []
            for _ in 0..<30 {
                let start = DispatchTime.now().uptimeNanoseconds
                _ = try net.prediction(from: input)
                millis.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            }
            millis.sort()
            print("RYDAR-PERF DASH_MODEL_LATENCY \(DashModelChoice.bundled.rawValue) units=\(label) median_ms=\(String(format: "%.2f", millis[15])) p90_ms=\(String(format: "%.2f", millis[27]))")
            XCTAssertLessThan(millis[15], 200, "one prediction must fit well inside the 5 frames per second budget")
        }
    }
}
