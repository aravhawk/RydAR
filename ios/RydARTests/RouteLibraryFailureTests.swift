import Foundation
import XCTest
@testable import RydAR

/// Inject only the saved-route directory's failure paths. All files are fresh temporary fixtures.
final class RouteLibraryFailureTests: XCTestCase {
    private final class Faults {
        var failIndexWrite = false
        var failGPXDelete = false
        var failDirectoryDelete = false
        var failPrepare = false
        let denied = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
    }

    private struct Harness {
        var library: RouteLibrary
        var directory: URL
        var input: URL
        var root: URL
        var faults: Faults
    }

    @MainActor
    private func harness(corruptIndex: Bool = false) throws -> Harness {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let directory = root.appendingPathComponent("Routes", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let input = root.appendingPathComponent("source.gpx")
        try Data("""
        <gpx><trk><trkseg><trkpt lat="36" lon="-94"/><trkpt lat="36.002" lon="-94"/></trkseg></trk></gpx>
        """.utf8).write(to: input)
        if corruptIndex { try Data("not JSON".utf8).write(to: directory.appendingPathComponent("routes.json")) }
        let faults = Faults()
        let storage = RouteLibrary.Storage(
            prepare: { url in
                if faults.failPrepare { throw faults.denied }
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            },
            read: { try Data(contentsOf: $0) },
            write: { data, url in
                if faults.failIndexWrite && url.lastPathComponent == "routes.json" { throw faults.denied }
                try data.write(to: url, options: .atomic)
            },
            remove: { url in
                if faults.failGPXDelete && url.pathExtension == "gpx" { throw faults.denied }
                if faults.failDirectoryDelete && url == directory { throw faults.denied }
                try FileManager.default.removeItem(at: url)
            }
        )
        return Harness(library: RouteLibrary(directory: directory, storage: storage),
                       directory: directory, input: input, root: root, faults: faults)
    }

    func testFailedIndexSaveRollsBackImportedGPX() async throws {
        try await MainActor.run {
            let h = try harness()
            defer { try? FileManager.default.removeItem(at: h.root) }
            h.faults.failIndexWrite = true
            XCTAssertThrowsError(try h.library.importFile(at: h.input)) {
                XCTAssertEqual($0 as? RouteLibraryError, .saveFailed)
            }
            XCTAssertTrue(h.library.entries.isEmpty)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: h.directory.path), [])
        }
    }

    func testFailedImportCleanupIsExplicitEvenIfCopyRemains() async throws {
        try await MainActor.run {
            let h = try harness()
            defer { try? FileManager.default.removeItem(at: h.root) }
            h.faults.failIndexWrite = true
            h.faults.failGPXDelete = true
            XCTAssertThrowsError(try h.library.importFile(at: h.input)) {
                XCTAssertEqual($0 as? RouteLibraryError, .importCleanupFailed)
            }
            XCTAssertTrue(h.library.entries.isEmpty)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: h.directory.path).filter { $0.hasSuffix(".gpx") }.count, 1)
            h.faults.failGPXDelete = false
            try h.library.deleteAll()
            XCTAssertFalse(FileManager.default.fileExists(atPath: h.directory.path))
        }
    }

    func testFailedDeletionPreservesFileAndVisibleIndex() async throws {
        try await MainActor.run {
            let h = try harness()
            defer { try? FileManager.default.removeItem(at: h.root) }
            let entry = try h.library.importFile(at: h.input).0
            let file = h.directory.appendingPathComponent("\(entry.id).gpx")
            h.faults.failGPXDelete = true
            XCTAssertThrowsError(try h.library.delete(entry)) {
                XCTAssertEqual($0 as? RouteLibraryError, .deleteFailed)
            }
            XCTAssertEqual(h.library.entries, [entry])
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
            XCTAssertNotNil(h.library.route(entry))
        }
    }

    func testIndexFailureAfterDeletionReportsPartialAndCanBeRetried() async throws {
        try await MainActor.run {
            let h = try harness()
            defer { try? FileManager.default.removeItem(at: h.root) }
            let entry = try h.library.importFile(at: h.input).0
            let file = h.directory.appendingPathComponent("\(entry.id).gpx")
            h.faults.failIndexWrite = true
            XCTAssertThrowsError(try h.library.delete(entry)) {
                XCTAssertEqual($0 as? RouteLibraryError, .indexAfterDelete)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
            XCTAssertEqual(h.library.entries, [entry], "Keep the retryable old atomic index visible.")
            h.faults.failIndexWrite = false
            try h.library.delete(entry) // missing GPX is not a failure; remove its stale metadata.
            XCTAssertTrue(h.library.entries.isEmpty)
            XCTAssertEqual(try String(contentsOf: h.directory.appendingPathComponent("routes.json"), encoding: .utf8), "[]")
        }
    }

    func testFailedResetPreservesVisibleListAndCanBeRetried() async throws {
        try await MainActor.run {
            let h = try harness()
            defer { try? FileManager.default.removeItem(at: h.root) }
            let entry = try h.library.importFile(at: h.input).0
            h.faults.failDirectoryDelete = true
            XCTAssertThrowsError(try h.library.deleteAll()) {
                XCTAssertEqual($0 as? RouteLibraryError, .resetFailed)
            }
            XCTAssertEqual(h.library.entries, [entry])
            XCTAssertNotNil(h.library.route(entry))
            h.faults.failDirectoryDelete = false
            try h.library.deleteAll()
            XCTAssertTrue(h.library.entries.isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: h.directory.path))
        }
    }

    func testUnreadableIndexIsNotOverwritten() async throws {
        try await MainActor.run {
            let h = try harness(corruptIndex: true)
            defer { try? FileManager.default.removeItem(at: h.root) }
            XCTAssertThrowsError(try h.library.importFile(at: h.input)) {
                XCTAssertEqual($0 as? RouteLibraryError, .storageUnavailable)
            }
            XCTAssertEqual(try String(contentsOf: h.directory.appendingPathComponent("routes.json"), encoding: .utf8), "not JSON")
        }
    }

    func testDirectoryPreparationFailureDoesNotWriteRoute() async throws {
        try await MainActor.run {
            let h = try harness()
            defer { try? FileManager.default.removeItem(at: h.root) }
            h.faults.failPrepare = true
            XCTAssertThrowsError(try h.library.importFile(at: h.input)) {
                XCTAssertEqual($0 as? RouteLibraryError, .saveFailed)
            }
            XCTAssertTrue(h.library.entries.isEmpty)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: h.directory.path), [])
        }
    }
}
