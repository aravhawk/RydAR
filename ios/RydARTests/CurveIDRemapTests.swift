import XCTest
@testable import RydAR

final class CurveIDRemapTests: XCTestCase {
    private func makeLog() throws -> PassLog {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("remap-\(UUID().uuidString).sqlite")
        addTeardownBlock { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
        return try PassLog(databaseURL: url)
    }

    private func pass(_ curveID: String, late: Bool) -> CompletedPass {
        CompletedPass(
            curveID: curveID, direction: "N", effectiveSpeedMPH: 40, vLoMPH: 20, vHiMPH: 25,
            spoke: true, hourBucket: 10, late: late, surfaceUsed: .unpaved, radiusBand: "under-150",
            lookAheadMeters: 150, contextKey: "unpaved|under-150|day", brakingDistanceMeters: 90
        )
    }

    func testPassesAndCurveMemoryFollowTheNewId() throws {
        let log = try makeLog()
        let trip = try log.startTrip(mode: .adult)
        try log.record(pass("007-1-0", late: true), tripID: trip)
        try log.record(pass("007-1-0", late: false), tripID: trip)
        try log.record(pass("007-9-9", late: true), tripID: trip)

        XCTAssertEqual(try log.applyCurveIDRemap(["007-1-0": "AR-15-1-1"], version: "ar-union-1"), 1)

        XCTAssertEqual(try log.curveMemory(for: "AR-15-1-1").latePasses, 1)
        XCTAssertEqual(try log.curveMemory(for: "AR-15-1-1").earlyPasses, 1)
        XCTAssertEqual(try log.curveMemory(for: "007-1-0").latePasses, 0)
        XCTAssertEqual(try log.curveMemory(for: "007-9-9").latePasses, 1)
        XCTAssertEqual(try log.passes(forTrip: trip).filter { $0.pass.curveID == "AR-15-1-1" }.count, 2)
        XCTAssertEqual(try log.passes(forTrip: trip).filter { $0.pass.curveID == "007-1-0" }.count, 0)
        XCTAssertEqual(try log.memory(for: "unpaved|under-150|day").latePasses, 2)
    }

    func testTwoOldCurvesMergingIntoOneAddTheirHistory() throws {
        let log = try makeLog()
        let trip = try log.startTrip(mode: .adult)
        try log.record(pass("a", late: true), tripID: trip)
        try log.record(pass("b", late: true), tripID: trip)
        try log.record(pass("new", late: false), tripID: trip)

        XCTAssertEqual(try log.applyCurveIDRemap(["a": "new", "b": "new"], version: "v"), 2)

        let memory = try log.curveMemory(for: "new")
        XCTAssertEqual(memory.latePasses, 2)
        XCTAssertEqual(memory.earlyPasses, 1)
    }

    func testAVersionAppliesOnceAndChainsAreSkipped() throws {
        let log = try makeLog()
        let trip = try log.startTrip(mode: .adult)
        try log.record(pass("a", late: true), tripID: trip)
        try log.record(pass("b", late: true), tripID: trip)

        XCTAssertEqual(try log.applyCurveIDRemap(["a": "b", "b": "c"], version: "v1"), 1)
        XCTAssertEqual(try log.curveMemory(for: "a").latePasses, 1, "a points at a curve that is itself remapped, so a stays")
        XCTAssertEqual(try log.curveMemory(for: "b").latePasses, 0)
        XCTAssertEqual(try log.curveMemory(for: "c").latePasses, 1)
        XCTAssertEqual(try log.applyCurveIDRemap(["a": "z"], version: "v1"), 0)
        XCTAssertEqual(try log.curveMemory(for: "z").latePasses, 0)
    }

    func testTheShippedFileFormatParses() {
        let map = PassLog.parseCurveIDRemap("old_id\tnew_id\n007-1-0\tAR-15-1-1\n007-1-1\tAR-15-1-2\n\nbroken\n")
        XCTAssertEqual(map, ["007-1-0": "AR-15-1-1", "007-1-1": "AR-15-1-2"])
    }
}
