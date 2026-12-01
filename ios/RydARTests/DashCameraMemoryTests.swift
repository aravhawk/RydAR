import CoreVideo
import Darwin
import XCTest
@testable import RydAR

final class DashCameraMemoryTests: XCTestCase {
    func testRoadSurfaceV2MemoryAtFiveHz() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RYDAR_DASH_MEMORY_SOAK"] == "1",
            "Opt in with the DashCameraMemory scheme"
        )
        #if DEBUG
        XCTFail("Run the camera memory soak in Release")
        #else
        guard DashModelPreference.isBundled() else {
            XCTFail("RoadSurfaceV2 must be bundled; don't measure fallback")
            return
        }

        let baseline = try footprint()
        let camera = DashCamera()
        let request = try DashCamera.makeRequest(for: DashCamera.loadBundled(useV2: true))
        let frame = try makeFrame()
        defer {
            withExtendedLifetime((camera, request, frame)) {}
        }
        let clock = ContinuousClock()
        let start = clock.now
        var nextFrame = start
        var sampledPeak = baseline.current
        for count in 1...5000 {
            try await clock.sleep(until: nextFrame, tolerance: .milliseconds(1))
            nextFrame = clock.now.advanced(by: .milliseconds(200))
            let succeeded = autoreleasepool { camera.predict(frame, request: request) != nil }
            guard succeeded else {
                XCTFail("Production prediction failed at frame \(count)")
                return
            }
            let sample = try footprint()
            sampledPeak = max(sampledPeak, sample.current)
            if count == 500 || count == 5000 {
                print("RYDAR-PERF DASH_CAMERA_MEMORY model=RoadSurfaceV2 frames=\(count) input=1280x720 target_hz=5 elapsed=\(start.duration(to: clock.now)) baseline_bytes=\(baseline.current) current_bytes=\(sample.current) sampled_peak_bytes=\(sampledPeak) baseline_process_peak_bytes=\(baseline.peak) process_peak_bytes=\(sample.peak)")
            }
        }
        #endif
    }

    private func makeFrame() throws -> CVPixelBuffer {
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]] as CFDictionary
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, 1280, 720, kCVPixelFormatType_32BGRA, attributes, &buffer)
        guard status == kCVReturnSuccess else { throw NSError(domain: "CVPixelBufferCreate", code: Int(status)) }
        let frame = try XCTUnwrap(buffer)
        let locked = CVPixelBufferLockBaseAddress(frame, [])
        guard locked == kCVReturnSuccess else { throw NSError(domain: "CVPixelBufferLockBaseAddress", code: Int(locked)) }
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame))
        let stride = CVPixelBufferGetBytesPerRow(frame)
        for y in 0..<720 {
            let row = (base + y * stride).assumingMemoryBound(to: UInt32.self)
            for x in 0..<1280 {
                row[x] = 0xff00_0000 | UInt32((x / 8 + y / 4) % 256) * 0x01_01_01
            }
        }
        return frame
    }

    private func footprint() throws -> (current: UInt64, peak: Int64) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { throw NSError(domain: "task_info", code: Int(status)) }
        return (info.phys_footprint, info.ledger_phys_footprint_peak)
    }
}
