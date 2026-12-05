import Foundation

/// The road data a trip reads when multi-state coverage is on: the bundled Arkansas store first, then
/// every installed state pack. Each pack is a RYDC file read by `CompactCurveStore`; ids carry a county
/// FIPS prefix, so ids from different stores never collide. With the flag off this type is not created
/// and `BundledCurveStore.open()` returns the bundled store itself, as before.
final class MultiStateCurveStore: CurveStore, @unchecked Sendable {
    private let primary: any CurveStore
    private let packs: StatePackStore

    /// Packs installed or removed while the app runs take effect on the next query.
    private var stores: [any CurveStore] { [primary] + packs.openStores() }

    init(primary: any CurveStore, packs: StatePackStore) {
        self.primary = primary
        self.packs = packs
    }

    func curves(nearLatitude latitude: Double, longitude: Double, radiusMeters: Double) -> [Curve] {
        stores.flatMap { $0.curves(nearLatitude: latitude, longitude: longitude, radiusMeters: radiusMeters) }
    }

    func curves(
        minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double,
        limit: Int, includeCoordinates: Bool
    ) -> [Curve] {
        var found: [Curve] = []
        for store in stores where found.count < limit {
            found += store.curves(
                minLatitude: minLatitude, maxLatitude: maxLatitude,
                minLongitude: minLongitude, maxLongitude: maxLongitude,
                limit: limit - found.count, includeCoordinates: includeCoordinates
            )
        }
        return found
    }

    func counties() -> [CurveCounty] {
        stores.flatMap { $0.counties() }
    }

    func searchRoads(_ query: String, limit: Int) -> [Curve] {
        var found: [Curve] = []
        for store in stores where found.count < limit {
            found += store.searchRoads(query, limit: limit - found.count)
        }
        return found
    }

    func curve(id: String) -> Curve? {
        for store in stores {
            if let curve = store.curve(id: id) { return curve }
        }
        return nil
    }

    func warmSearchIndex() {
        stores.forEach { $0.warmSearchIndex() }
    }
}
