import XCTest
@testable import RydAR

final class DriveSurfacePresentationTests: XCTestCase {
    private func camera(_ label: CameraLabel, age: TimeInterval = 0) -> CameraEvidence {
        CameraEvidence(label: label, confidence: 1, age: age, onMatchedRoadROI: true, persistent: true)
    }

    private func assertSurface(_ record: RoadSurface?, _ evidence: CameraEvidence?, live: Bool,
                               label: String?, source: String?, file: StaticString = #filePath, line: UInt = #line) {
        let result = DriveSurfacePresentation.make(fileSurface: record, camera: evidence, threshold: 0.8, cameraLive: live)
        XCTAssertEqual(result?.label, label, file: file, line: line)
        XCTAssertEqual(result?.source, source, file: file, line: line)
    }

    func testLiveRecordsAndCameraStillExposeAllSafetyStates() {
        assertSurface(.paved, camera(.paved), live: true, label: "Paved", source: "Records and camera agree")
        assertSurface(.unpaved, camera(.unpaved), live: true, label: "Unpaved", source: "Records and camera agree")
        assertSurface(.paved, camera(.unpaved), live: true, label: "Unpaved", source: "Camera sees gravel")
        assertSurface(.unpaved, camera(.paved), live: true, label: "Unpaved", source: "Records say gravel; kept cautious")
        assertSurface(.paved, camera(.cantTell), live: true, label: "Paved", source: "From road records")
        assertSurface(.paved, camera(.unpaved, age: 2), live: true, label: "Paved", source: "From road records")
    }

    func testInactiveCameraIgnoresEvidenceAndBareCameraKeepsUnknownState() {
        assertSurface(.paved, camera(.unpaved), live: false, label: "Paved", source: "From road records")
        assertSurface(nil, camera(.paved), live: false, label: nil, source: nil)
        assertSurface(nil, camera(.paved), live: true, label: "Paved", source: nil)
        assertSurface(nil, camera(.cantTell), live: true, label: "Reading road…", source: nil)
        assertSurface(nil, nil, live: true, label: "Reading road…", source: nil)
    }
}
