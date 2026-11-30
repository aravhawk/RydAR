import XCTest
import CoreML
import CoreVideo
import UIKit
@testable import RydAR

/// WS18. Runs the fixed images in ml/parity/images through the model the app bundles (the compiled RoadSurface.mlmodelc,
/// loaded the way DashCamera loads it) and writes the output probabilities to build/ws18/coreml/sim-<units>.json.
/// ml/parity/compare.py then checks them against coremltools on the Mac (python.json). The test reads whatever model
/// the branch bundles, so it works unchanged on a branch with a different model.
final class CoreMLParityTests: XCTestCase {
    private func pixelBuffer(_ image: CGImage) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 224, 224, kCVPixelFormatType_32BGRA, attributes, &buffer), kCVReturnSuccess)
        let pixels = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let context = try XCTUnwrap(CGContext(
            data: CVPixelBufferGetBaseAddress(pixels), width: 224, height: 224, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 224, height: 224))
        return pixels
    }

    private func run(units: MLComputeUnits, name: String) throws {
        let imagesDirectory = StudyEndToEndTests.repoURL("ml/parity/images")
        let files = ((try? FileManager.default.contentsOfDirectory(at: imagesDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        try XCTSkipIf(files.isEmpty, "ml/parity/images is outside the test sandbox")
        let models = Bundle.main.urls(forResourcesWithExtension: "mlmodelc", subdirectory: nil) ?? []
        XCTAssertEqual(models.count, 1, "Expected exactly one bundled Core ML model")
        let url = try XCTUnwrap(models.first)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        let model = try MLModel(contentsOf: url, configuration: configuration)
        let inputName = try XCTUnwrap(model.modelDescription.inputDescriptionsByName.keys.first)
        let outputNames = model.modelDescription.outputDescriptionsByName.keys.sorted()
        var images: [String: [String: [Double]]] = [:]
        for file in files {
            let image = try XCTUnwrap(UIImage(contentsOfFile: file.path)?.cgImage)
            let input = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(pixelBuffer: try pixelBuffer(image))])
            let output = try model.prediction(from: input)
            var heads: [String: [Double]] = [:]
            for head in outputNames {
                let array = try XCTUnwrap(output.featureValue(for: head)?.multiArrayValue)
                heads[head] = (0..<array.count).map { array[$0].doubleValue }
            }
            images[file.deletingPathExtension().lastPathComponent] = heads
        }
        let record: [String: Any] = ["compute": name, "inputs": [inputName], "outputs": outputNames, "images": images,
                                     "runtime": UIDevice.current.systemVersion]
        let directory = StudyEndToEndTests.repoURL("build/ws18/coreml")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
            .write(to: directory.appendingPathComponent("sim-\(name).json"))
        XCTAssertEqual(Set(outputNames), ["material", "friction", "uneven"])
        for (image, heads) in images {
            for (head, values) in heads {
                XCTAssertEqual(values.reduce(0, +), 1, accuracy: 0.01, "\(image)/\(head) is not a probability vector: \(values)")
            }
        }
    }

    func testCpuOnlyOutputsOnTheSimulator() throws { try run(units: .cpuOnly, name: "cpuOnly") }
    func testAllComputeUnitsOutputsOnTheSimulator() throws { try run(units: .all, name: "all") }
}
