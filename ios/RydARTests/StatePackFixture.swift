import Foundation

/// A real RYDC v1 pack (tools/compact) of 10 Oklahoma City curves, 605 bytes, built from the OSM
/// records of tools/osm. It stands in for a downloaded state pack. Rebuild with
/// tools/osm/make_test_fixture.py. sha256 658ba80e5307587c33fe975c435effd7df3216c37ae4f1e2a72f61e779c3ffe9.
enum StatePackFixture {
    static let oklahomaBase64 = "UllEQwEOCgjIAAEACgAAAAMAAAAHAAAAaQMAAKUDAAD6AAAAZAAAAAoAAABAAAAAYwAAAO8AAAANAQAAAAAAAAU0MDEwOQhPa2xhaG9tYco0HQLsrR0Cn1sv+ir3L/oKAAAAFlBhdHJpY2UgTGF0dGluZyBDaXJjbGUVTm9ydGh3ZXN0IDIxc3QgU3RyZWV0DkN1bW1pbmdzIERyaXZlEVBhdWwgSGFuc2VuIERyaXZlEk5vcnRoIFBhc2VvIFN0cmVldBVOb3J0aHdlc3QgMTh0aCBTdHJlZXQUTm9ydGggU2hhcnRlbCBBdmVudWUAAADECIFcrKsAAdk0AAQAPZUJgAHiNiYaxMAA0XBNlf64Ww6TUP/hQwtwCiXAJ8MgPBdAoZ0CgS8EQaAsUxB1HwEHWwFmCMAhpeAfIeAfJfAZWfAI2yQAtmJADIcgAJyCMArzUWzyL2yP98aRKC7A30zB58AA7U6+Zgne2WN9BA+KKxI6BFL4COjwDZrwDa2AN5V/Pw9oAFWktPpBCRIAFozEH9MAS4BeNXKQvOi3wpAQqQW/AFGpjls7t5RHGLuQcK4VLgKk6B9boH5CGB2LgG2EIH/tAVE2BTLYFNPgXi2Bpj4HTtA7G7N1T+HYjm4Vjg8wAhQxBDxFBwmwI9dAQgdAQXdAQYdAQXeAasIQHqWwG6iABiV4Bxx4Bxd4BxbAAiCpY1uf/pWrOF2IULKzYEpkACJjoDJLoDJzoDJ5EA306A9O+AyA+AyLvrx3R8AFDgEjixYDSLweQRxr30ObaqYCu6B9hQSwE9tAvgA="

    static var oklahoma: Data { Data(base64Encoded: oklahomaBase64)! }

    /// A pack curve: North Shartel Avenue, 207 ft, Oklahoma County.
    static let curveID = "40109-14-121611"
    static let curveRoad = "North Shartel Avenue"
    static let curveLatitude = 35.496661121903756
    static let curveLongitude = -97.52547342337549

    /// Oklahoma's outline as a box, enough for the coverage tests.
    static let oklahomaOutline: [[Double]] = [[-103.0, 33.6, -94.4, 33.6, -94.4, 37.0, -103.0, 37.0, -103.0, 33.6]]
}
