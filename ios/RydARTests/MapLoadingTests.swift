import MapKit
import XCTest
@testable import RydAR

final class MapLoadingTests: XCTestCase {
    private func region(span: Double = 0.1, latitude: Double = 36.27) -> MKCoordinateRegion {
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: latitude, longitude: -94.12),
                           span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
    }

    func testTurningOffBothSurfacesDiscardsPendingCurves() throws {
        var load = MapCurveLoad()
        let pending = try XCTUnwrap(load.begin(region(), showPaved: false, showUnpaved: true, force: false))
        XCTAssertNil(load.begin(region(), showPaved: false, showUnpaved: false, force: true))
        load.finish(pending, curves: PreviewCurves.samples)
        XCTAssertTrue(load.curves.isEmpty)
    }

    func testZoomingOutKeepsWideStatusWhenRoadQueryFinishes() throws {
        var load = MapCurveLoad()
        let pending = try XCTUnwrap(load.begin(region(), showPaved: true, showUnpaved: true, force: false))
        XCTAssertNil(load.begin(MapFraming.unitedStates, showPaved: true, showUnpaved: true, force: false))
        load.finish(pending, curves: PreviewCurves.samples)
        XCTAssertTrue(load.wide)
        XCTAssertTrue(load.curves.isEmpty)
    }

    func testReturningToCachedRegionRejectsLatePanResultWithoutReloading() throws {
        var load = MapCurveLoad()
        let first = try XCTUnwrap(load.begin(region(), showPaved: true, showUnpaved: true, force: false))
        load.finish(first, curves: PreviewCurves.samples)
        let away = try XCTUnwrap(load.begin(region(latitude: 35), showPaved: true, showUnpaved: true, force: false))
        XCTAssertNil(load.begin(region(), showPaved: true, showUnpaved: true, force: false))
        load.finish(away, curves: [])
        XCTAssertEqual(load.curves.count, PreviewCurves.samples.count)
    }

    func testPanDuringFilterChangeCannotReuseOldSurfaces() throws {
        var load = MapCurveLoad()
        let first = try XCTUnwrap(load.begin(region(), showPaved: true, showUnpaved: true, force: false))
        load.finish(first, curves: [PreviewCurves.samples[0]])
        let filtered = try XCTUnwrap(load.begin(region(), showPaved: true, showUnpaved: false, force: true))
        let away = try XCTUnwrap(load.begin(region(latitude: 35), showPaved: true, showUnpaved: false, force: false))
        let back = try XCTUnwrap(load.begin(region(), showPaved: true, showUnpaved: false, force: false))
        load.finish(back, curves: [])
        load.finish(filtered, curves: [])
        load.finish(away, curves: PreviewCurves.samples)
        XCTAssertTrue(load.curves.isEmpty)
    }

    func testSmallZoomAcrossDetailBoundaryRequestsRoadGeometry() throws {
        var load = MapCurveLoad()
        let markers = try XCTUnwrap(load.begin(region(span: 0.13), showPaved: true, showUnpaved: true, force: false))
        XCTAssertFalse(markers.detailed)
        load.finish(markers, curves: [])
        let lines = try XCTUnwrap(load.begin(region(span: 0.12), showPaved: true, showUnpaved: true, force: false))
        XCTAssertTrue(lines.detailed)
        load.finish(lines, curves: PreviewCurves.samples)
        XCTAssertNil(load.begin(region(span: 0.11), showPaved: true, showUnpaved: true, force: false))
        XCTAssertEqual(load.begin(region(span: 0.13), showPaved: true, showUnpaved: true, force: false)?.detailed, false)
    }
}
