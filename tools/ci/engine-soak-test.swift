import CoreLocation
import Darwin
import Foundation
import XCTest
@testable import RydAR

final class WS23CEngineSoakTests: XCTestCase {
    func testEightSimulatedHoursWithoutMap() throws {
        let out = StudyEndToEndTests.repoURL("build/ws23c-engine")
        let source = out.appendingPathComponent("fixes.tsv")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: source.path), "Generate the WS23-C corpus first")
        let raw = try String(contentsOf: source, encoding: .utf8)
        let fixes = raw.split(separator: "\n").map { $0.split(separator: "\t").compactMap { Double($0) } }
        XCTAssertFalse(fixes.contains { $0.count != 4 })
        XCTAssertFalse(fixes.isEmpty)
        guard !fixes.isEmpty, fixes.allSatisfy({ $0.count == 4 }) else { return }
        let passFile = FileManager.default.temporaryDirectory.appendingPathComponent("ws23c-\(UUID()).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: passFile.path + suffix)
            }
        }
        let store = try SQLiteCurveStore(databaseURL: StudyEndToEndTests.curvesURL())
        let log = try PassLog(databaseURL: passFile)
        let prompt = RequestCounter()
        let engine = TripEngine(store: store, passLog: log, speech: prompt)
        engine.personalizationOverride = false
        let origin = Date(timeIntervalSince1970: 1_792_000_000)
        try engine.beginTrip(driverMode: .adult, at: origin, startSensors: false)
        defer { engine.endTrip() }
        let trip = try XCTUnwrap(engine.snapshot.tripID)
        let start = ProcessInfo.processInfo.systemUptime
        var gpsGood = 0
        var rows = ["simulated_seconds,physical_footprint_bytes,wall_seconds"]
        for offset in stride(from: 0, through: 28_800, by: 600) {
            rows.append("\(offset),\(try footprint()),\(ProcessInfo.processInfo.systemUptime - start)")
            let marker = offset == 0 ? "before" : offset == 28_800 ? "after" : nil
            if let marker {
                try String(getpid()).write(to: out.appendingPathComponent("pid-\(marker)"), atomically: true, encoding: .utf8)
                let ack = out.appendingPathComponent("observed-\(marker)").path
                let deadline = Date().addingTimeInterval(30)
                while !FileManager.default.fileExists(atPath: ack), Date() < deadline {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                }
            }
            for i in offset..<min(offset + 600, 28_800) {
                autoreleasepool {
                    let a = fixes[i % fixes.count]
                    let time = origin.addingTimeInterval(Double(i))
                    let coordinate = CLLocationCoordinate2D(latitude: a[0], longitude: a[1])
                    let location = CLLocation(coordinate: coordinate, altitude: 0, horizontalAccuracy: 5,
                                              verticalAccuracy: 5, course: a[3], courseAccuracy: 3,
                                              speed: a[2], speedAccuracy: 0.5, timestamp: time)
                    if engine.handle(fix: LocationFix(location), now: time).gpsGood { gpsGood += 1 }
                }
            }
        }
        let passes = try log.passes(forTrip: trip)
        XCTAssertGreaterThan(prompt.count, 0)
        XCTAssertGreaterThan(passes.count, 0)
        XCTAssertGreaterThan(gpsGood, 20_000)
        try (rows.joined(separator: "\n") + "\n").write(to: out.appendingPathComponent("samples.csv"), atomically: true, encoding: .utf8)
        print("WS23C-ENGINE fixes=28800 gpsGood=\(gpsGood) speechRequests=\(prompt.count) passes=\(passes.count) wall=\(ProcessInfo.processInfo.systemUptime - start)")
    }

    private func footprint() throws -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { throw NSError(domain: "task_info", code: Int(status)) }
        return info.phys_footprint
    }
}

private final class RequestCounter: PromptPlaying {
    private(set) var count = 0
    func speakWarning(_ line: String) throws { count += 1 }
}
