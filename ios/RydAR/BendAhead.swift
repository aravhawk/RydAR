import Foundation

/// BendAhead: the one model behind the Curve Brief and the Trip Recap.
///
/// This is the shipping form of BendAhead: a fixed rule over the geometry sequence, with no trained weights.
/// The learned BendNet in ml/bendahead (PR #80) is research-only until its sealed evaluation runs and its
/// Argoverse 2 license is cleared. If it wins, its score can replace the ordering in pass 3 below. The
/// forecast and the recap do not change.
///
/// It reads the bends on a planned route from the curve data already on the phone, in route order, and
/// forecasts for each one how fast a driver could be arriving, how much the pace has to change, and whether
/// the v2 warning engine is likely to speak. The forecast comes only from the road's geometry sequence: each
/// bend's radius and surface, and how much road lies between it and the bend before it. Nothing is learned
/// from the driver, and nothing here is read by `TripMatcher` or `TripEngine`. It calls the engine's pure
/// functions (`screeningRange`, `applyEngineContext`, `advisorySpeedMPH`, `CurveAlerts.stretch`, `canWarn`)
/// so the brief says the same number the drive will speak, but it never changes them.
///
/// Planning assumptions, stated in the brief:
/// - The driver cruises at `cruiseMPH` on open road. It is a setting, not a measured or learned speed.
/// - Leaving a bend, the driver is at that bend's spoken advice (or slower, if they arrived slower) and
///   gathers speed at `accelerationMps2` until the next bend or the cruise speed.
enum BendAhead {
    /// Route samples for the curve lookup. A bend within `onRouteMeters` of the route is always within
    /// the lookup radius of a sample: sqrt(60^2 + 25^2) < 90.
    static let sampleStepMeters = 120.0
    static let sampleRadiusMeters = 90.0
    /// A bend is on the route when this share of its points lie within this distance of the route line.
    static let onRouteMeters = 25.0
    static let onRouteShare = 0.8
    /// A gap this long since the last bend, or one long enough to get back to cruise speed, counts as open
    /// road in the explanation.
    static let openRoadMeters = 400.0
    /// The engine only scores bends inside its search radius, so a group never reaches further ahead.
    static let searchRadiusMeters = DriveRules.searchRadiusMeters
    /// Up to this many bends are marked "review first".
    static let priorityCount = 3
    /// A bend needs at least this pace change to be a priority: 3 m/s, the slowdown that defines a positive
    /// label in the research BendAhead model (ml/bendahead, PR #80), so the two rank the same kind of event.
    static let priorityPaceChangeMPH = 3.0 * 2.23694
    static let paceChangeListMPH = 10.0

    struct Settings: Equatable {
        static let cruiseRange: ClosedRange<Double> = 25...75
        static let defaultCruiseMPH = 55.0
        static let defaultAccelerationMps2 = 1.0

        var cruiseMPH = Settings.defaultCruiseMPH
        var accelerationMps2 = Settings.defaultAccelerationMps2
        /// The same inputs the drive reads at trip start, so the advice matches.
        var tread: TreadChoice = .unsure
        var context: EngineContext = .standard
    }

    // MARK: Finding bends on a route

    /// Every warnable bend the route drives through, in route order. Uses the same store the drive uses.
    static func bends(on route: RouteTrack, store: any CurveStore) -> [RouteBend] {
        guard route.points.count >= 2 else { return [] }
        let index = RouteIndex(route: route)
        guard index.isUsable else { return [] }
        var seen = Set<String>()
        var found: [RouteBend] = []
        var along = 0.0
        while true {
            if Task.isCancelled { return [] }
            let point = route.point(atMeters: along)
            for curve in store.curves(nearLatitude: point.latitude, longitude: point.longitude, radiusMeters: sampleRadiusMeters)
            where seen.insert(curve.id).inserted {
                if let bend = match(curve, on: index) { found.append(bend) }
            }
            if along >= route.lengthMeters { break }
            along = min(route.lengthMeters, along + sampleStepMeters)
        }
        return found.sorted {
            if $0.entryMeters != $1.entryMeters { return $0.entryMeters < $1.entryMeters }
            return $0.curve.id < $1.curve.id
        }
    }

    static func match(_ curve: Curve, on index: RouteIndex) -> RouteBend? {
        guard canWarn(on: curve) else { return nil }
        let vertices = curve.coordinates.isEmpty
            ? [MapPoint(longitude: curve.longitude, latitude: curve.latitude)]
            : curve.coordinates
        var positions: [Double] = []
        positions.reserveCapacity(vertices.count)
        for vertex in vertices {
            if let projection = index.project(latitude: vertex.latitude, longitude: vertex.longitude),
               projection.offsetMeters <= onRouteMeters {
                positions.append(projection.alongMeters)
            }
        }
        guard !positions.isEmpty, Double(positions.count) >= onRouteShare * Double(vertices.count) else { return nil }
        let entry = positions.min() ?? 0
        let exit = positions.max() ?? 0
        // A bend on a crossing road can have most of a short polyline near the route; one the route
        // really drives through spans most of its own length along it.
        let length = polylineMeters(vertices)
        if length > 40, exit - entry < 0.5 * length { return nil }
        return RouteBend(curve: curve, entryMeters: entry, exitMeters: exit,
                         forward: (positions.last ?? 0) >= (positions.first ?? 0))
    }

    private static func polylineMeters(_ points: [MapPoint]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += Geo.distanceMeters(fromLat: points[index - 1].latitude, fromLon: points[index - 1].longitude,
                                        toLat: points[index].latitude, toLon: points[index].longitude)
        }
        return total
    }

    // MARK: Forecast and ranking

    static func brief(route: RouteTrack, store: any CurveStore, settings: Settings) -> CurveBrief {
        forecast(bends(on: route, store: store), routeName: route.name, routeMeters: route.lengthMeters,
                 settings: settings, route: route)
    }

    /// Where on the route the engine would first see this bend inside its look-ahead, measured the way
    /// the engine measures it: straight-line distance from the car to the bend's nearest point.
    static func warnPosition(for bend: RouteBend, lookAheadMeters: Double, route: RouteTrack) -> (along: Double, course: Double) {
        var along = bend.entryMeters
        let floor = max(0, bend.entryMeters - 2 * lookAheadMeters)
        while along > floor {
            let next = max(floor, along - 5)
            let point = route.point(atMeters: next)
            if Geo.distanceToCurve(latitude: point.latitude, longitude: point.longitude, curve: bend.curve) > lookAheadMeters { break }
            along = next
        }
        return (along, courseDegrees(on: route, atMeters: along))
    }

    static func courseDegrees(on route: RouteTrack, atMeters meters: Double) -> Double {
        let a = route.point(atMeters: min(meters, max(0, route.lengthMeters - 5)))
        let b = route.point(atMeters: min(route.lengthMeters, max(meters, 0) + 5))
        let east = (b.longitude - a.longitude) * Geo.metersPerDegreeLongitude(a.latitude)
        let north = (b.latitude - a.latitude) * Geo.metersPerDegreeLatitude
        var degrees = atan2(east, north) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return degrees
    }

    /// The engine's test for a bend joining a stretch (`TripMatcher.score` and `stretch`): ahead of the car,
    /// on this road by its lateral rule, and a match confidence of at least 0.9. The crossing guard ships off.
    static func engineSeesAhead(_ curve: Curve, fromLatitude latitude: Double, longitude: Double, course: Double) -> (seen: Bool, distance: Double, reach: Double) {
        let sight = Geo.sight(latitude: latitude, longitude: longitude, courseDegrees: course, curve: curve)
        let ahead = sight.headingError <= 90
        let sideways = sight.distanceMeters * sin(sight.headingError * .pi / 180)
        let onThisRoad = sight.distanceMeters < DriveRules.onCurveMeters
            || sideways <= max(DriveRules.lateralFloorMeters, sight.distanceMeters * DriveRules.lateralFraction)
        let confidence = ahead && onThisRoad ? max(0, cos(sight.headingError * .pi / 180)) : 0
        let reach = Geo.farthestMeters(latitude: latitude, longitude: longitude, curve: curve)
        return (ahead && confidence >= DriveRules.matchConfidenceMinimum && sight.distanceMeters <= searchRadiusMeters,
                sight.distanceMeters, reach)
    }

    /// Bends arrive in entry order from bends(on:store:), so each search ends at its first out-of-range bend.
    static func forecast(_ bends: [RouteBend], routeName: String, routeMeters: Double, settings: Settings,
                         route: RouteTrack? = nil) -> CurveBrief {
        let cruise = min(Settings.cruiseRange.upperBound, max(Settings.cruiseRange.lowerBound, settings.cruiseMPH))
        let cruiseMps = cruise / 2.23694
        let acceleration = settings.accelerationMps2.isFinite && settings.accelerationMps2 > 0
            ? settings.accelerationMps2 : Settings.defaultAccelerationMps2

        // Pass 1: the advice each bend will be spoken with, and the speed a driver could carry into it.
        var rows: [BendForecast] = []
        rows.reserveCapacity(bends.count)
        var previousExitMeters = 0.0
        var previousExitMps = cruiseMps
        var previous: BendForecast?
        for bend in bends {
            let gap = max(0, bend.entryMeters - previousExitMeters)
            let arrivalMps = min(cruiseMps, (previousExitMps * previousExitMps + 2 * acceleration * gap).squareRoot())
            let arrivalMPH = arrivalMps * 2.23694
            // The engine never speaks inside its minimum warning distance, so what decides a cue is the
            // speed at that distance before the bend, not at the bend.
            let minimumWarning = max(DriveRules.minimumWarningMeters, arrivalMps * DriveRules.minimumWarningSeconds)
            let checkMps = min(cruiseMps, (previousExitMps * previousExitMps + 2 * acceleration * max(0, gap - minimumWarning)).squareRoot())
            let decision = applyEngineContext(
                to: WarningDecision.base(
                    lookAheadMeters: baseLookAheadMeters(speedMps: arrivalMps),
                    range: screeningRange(radiusFeet: bend.curve.radiusFeet, surface: bend.curve.surface, tread: settings.tread),
                    effectiveSpeedMPH: arrivalMPH
                ),
                context: settings.context,
                speedMps: arrivalMps,
                effectiveSpeedMPH: arrivalMPH
            )
            let range = ScreeningRange(low: decision.suggestedLowMPH, high: decision.suggestedHighMPH)
            let advice = advisorySpeedMPH(range)
            let leadIn: LeadIn
            if let previous {
                // Back at cruise speed means the bend before no longer matters, however close it was.
                leadIn = gap >= openRoadMeters || arrivalMps >= cruiseMps - 0.5
                    ? .openRoad(meters: gap)
                    : .afterBend(meters: gap, previousID: previous.id, previousAdviceMPH: previous.adviceMPH)
            } else {
                leadIn = .routeStart(meters: gap)
            }
            let row = BendForecast(
                bend: bend,
                adviceMPH: advice,
                warnAboveMPH: decision.warnAboveMPH,
                lookAheadMeters: decision.lookAheadMeters,
                arrivalMPH: arrivalMPH,
                cueCheckMPH: checkMps * 2.23694,
                paceChangeMPH: max(0, arrivalMPH - Double(advice)),
                leadIn: leadIn,
                cue: .quiet,
                cueAdviceMPH: nil,
                rank: 0,
                priority: false
            )
            rows.append(row)
            previous = row
            previousExitMeters = max(previousExitMeters, bend.exitMeters)
            previousExitMps = min(arrivalMps, Double(advice) / 2.23694)
        }

        // Pass 2: which bends the engine is likely to speak for, with its own grouping rule.
        var covered: [String: String] = [:]
        for index in rows.indices {
            let row = rows[index]
            if let lead = covered[row.id] {
                rows[index].cue = .coveredBy(id: lead)
                continue
            }
            let ahead: [CurveApproach]
            let focus: CurveApproach
            if let route {
                // Measured from where the cue would fire, as the engine measures it.
                // The engine needs `requiredFixes` matched fixes in a row, so it speaks a few seconds after
                // the bend comes inside its look-ahead, and never inside the minimum warning distance. Its
                // stretch depends on the heading at that fix, so a bend joins the forecast group if the
                // engine would see it from any fix in that window.
                let inRange = warnPosition(for: row.bend, lookAheadMeters: row.lookAheadMeters, route: route)
                let latest = max(inRange.along, row.bend.entryMeters - DriveRules.minimumWarningMeters)
                let step = max(1, row.cueCheckMPH / 2.23694)
                let window = (0...DriveRules.requiredFixes).map { min(latest, inRange.along + Double($0) * step) }
                var members: [String: CurveApproach] = [:]
                var focusSight: CurveApproach?
                for along in window {
                    let course = courseDegrees(on: route, atMeters: along)
                    let here = route.point(atMeters: along)
                    let own = engineSeesAhead(row.curve, fromLatitude: here.latitude, longitude: here.longitude, course: course)
                    let shift = along - inRange.along
                    if focusSight == nil {
                        focusSight = CurveApproach(id: row.id, distanceMeters: own.distance, advisoryMPH: row.adviceMPH, reachMeters: own.reach)
                    }
                    for other in rows[(index + 1)...] {
                        if other.bend.entryMeters - along > 2 * searchRadiusMeters { break }
                        guard members[other.id] == nil, sameRoad(other.curve, row.curve) else { continue }
                        let sight = engineSeesAhead(other.curve, fromLatitude: here.latitude, longitude: here.longitude, course: course)
                        guard sight.seen else { continue }
                        // Distances stay measured from the first fix of the window, so gaps compare like the engine's.
                        members[other.id] = CurveApproach(id: other.id, distanceMeters: sight.distance + shift,
                                                          advisoryMPH: other.adviceMPH, reachMeters: sight.reach + shift)
                    }
                }
                focus = focusSight ?? CurveApproach(id: row.id, distanceMeters: 0, advisoryMPH: row.adviceMPH)
                ahead = [focus] + members.values.sorted { $0.distanceMeters < $1.distanceMeters }
            } else {
                // No route line (unit tests): along-route distances, every bend on the road in view.
                let warnPoint = row.bend.entryMeters - row.lookAheadMeters
                let nearby = rows[index...].prefix { $0.bend.entryMeters - warnPoint <= searchRadiusMeters }
                ahead = nearby.filter { sameRoad($0.curve, row.curve) }.map {
                    CurveApproach(id: $0.id, distanceMeters: $0.bend.entryMeters - warnPoint,
                                  advisoryMPH: $0.adviceMPH, reachMeters: $0.bend.exitMeters - warnPoint)
                }
                focus = CurveApproach(id: row.id, distanceMeters: row.bend.entryMeters - warnPoint,
                                      advisoryMPH: row.adviceMPH, reachMeters: row.bend.exitMeters - warnPoint)
            }
            let stretch = CurveAlerts.stretch(focus: focus, ahead: ahead, grouping: settings.context.alertLevel.grouping)
            let tightestID = stretch.min { $0.advisoryMPH < $1.advisoryMPH }?.id ?? row.id
            let tightest = rows[index...].first { $0.id == tightestID } ?? row
            guard row.cueCheckMPH > tightest.warnAboveMPH else { continue }
            if stretch.count >= 2 {
                rows[index].cue = .leadsGroup(count: stretch.count)
                rows[index].cueAdviceMPH = stretch.map(\.advisoryMPH).min()
                for member in stretch where member.id != row.id { covered[member.id] = row.id }
            } else {
                rows[index].cue = .own
                rows[index].cueAdviceMPH = row.adviceMPH
            }
        }

        // Pass 3: rank. The biggest pace change first, then the lower advice, then the earlier bend.
        let order = rows.indices.sorted { a, b in
            let x = rows[a], y = rows[b]
            if x.paceChangeMPH != y.paceChangeMPH { return x.paceChangeMPH > y.paceChangeMPH }
            if x.adviceMPH != y.adviceMPH { return x.adviceMPH < y.adviceMPH }
            return x.bend.entryMeters < y.bend.entryMeters
        }
        var priorities = 0
        for (position, index) in order.enumerated() {
            rows[index].rank = position + 1
            if priorities < priorityCount, rows[index].paceChangeMPH >= priorityPaceChangeMPH {
                rows[index].priority = true
                priorities += 1
            }
        }

        return CurveBrief(routeName: routeName, routeMeters: routeMeters, settings: settings, bends: rows)
    }

    /// The engine's same-road test (`TripMatcher.sameRoad`): a known road name in the same county.
    static func sameRoad(_ a: Curve, _ b: Curve) -> Bool {
        if a.id == b.id { return true }
        let road = a.roadName.trimmingCharacters(in: .whitespacesAndNewlines)
        return !road.isEmpty && a.county == b.county && a.roadName == b.roadName
    }
}

/// A bend the route drives through.
struct RouteBend: Equatable, Identifiable {
    var curve: Curve
    /// Meters from the route start to where the route meets the bend, and to where it leaves it.
    var entryMeters: Double
    var exitMeters: Double
    /// True when the route drives the bend in the order its points are stored.
    var forward: Bool
    var id: String { curve.id }
}

/// What comes before a bend, which is most of why two equally sharp bends are forecast differently.
enum LeadIn: Equatable {
    /// The first bend on the route, this far from the start.
    case routeStart(meters: Double)
    /// At least `BendAhead.openRoadMeters` of road since the last bend.
    case openRoad(meters: Double)
    /// Close behind another bend, which has already slowed the driver.
    case afterBend(meters: Double, previousID: String, previousAdviceMPH: Int)
}

/// Whether the v2 engine is expected to speak, under the brief's planning assumptions.
enum CueForecast: Equatable {
    /// A cue for this bend on its own.
    case own
    /// One grouped cue that covers this bend and the next `count - 1` on the same road.
    case leadsGroup(count: Int)
    /// Inside the grouped cue spoken for an earlier bend.
    case coveredBy(id: String)
    /// Likely no cue: the driver should already be under the speed that triggers one.
    case quiet

    var expectsSpeech: Bool {
        switch self {
        case .own, .leadsGroup: return true
        case .coveredBy, .quiet: return false
        }
    }

    var covered: Bool {
        switch self {
        case .quiet: return false
        default: return true
        }
    }
}

struct BendForecast: Equatable, Identifiable {
    var bend: RouteBend
    /// The number the drive will speak for this bend alone, after the driver's vehicle, alert level and wet switch.
    var adviceMPH: Int
    /// The engine speaks when the driver is above this.
    var warnAboveMPH: Double
    var lookAheadMeters: Double
    /// The speed a driver could be carrying into the bend, from the geometry before it.
    var arrivalMPH: Double
    /// The speed at the engine's minimum warning distance before the bend, the last place a cue can start.
    var cueCheckMPH: Double
    var paceChangeMPH: Double
    var leadIn: LeadIn
    var cue: CueForecast
    /// The number the expected cue will say. For a grouped cue, the group's lowest advice.
    var cueAdviceMPH: Int?
    /// 1 is reviewed first.
    var rank: Int
    var priority: Bool

    var id: String { bend.id }
    var curve: Curve { bend.curve }
}

struct CurveBrief: Equatable {
    var routeName: String
    var routeMeters: Double
    var settings: BendAhead.Settings
    /// In route order.
    var bends: [BendForecast]

    var ranked: [BendForecast] { bends.sorted { $0.rank < $1.rank } }
    var priority: [BendForecast] { ranked.filter(\.priority) }
    /// Where the pace may change: in route order, bends with at least `paceChangeListMPH` to shed.
    var paceChanges: [BendForecast] { bends.filter { $0.paceChangeMPH >= BendAhead.paceChangeListMPH } }
    var expectedCues: Int { bends.filter(\.cue.expectsSpeech).count }

    func forecast(id: String) -> BendForecast? { bends.first { $0.id == id } }
}
