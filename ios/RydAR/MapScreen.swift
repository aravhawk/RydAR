import SwiftUI
import MapKit
import CoreLocation

/// One precise fix so the parked map can open on the rider. The trip engine owns location once a drive starts.
final class NearbyLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status: CLAuthorizationStatus
    @Published private(set) var fix: CLLocation?
    private let manager = CLLocationManager()

    override init() {
        status = CLLocationManager().authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 25
        status = manager.authorizationStatus
    }

    func allow() {
        status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedAlways || status == .authorizedWhenInUse {
            manager.startUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        status = manager.authorizationStatus
        if status == .authorizedAlways || status == .authorizedWhenInUse {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
        if fix == nil || location.horizontalAccuracy < (fix?.horizontalAccuracy ?? .greatestFiniteMagnitude) {
            fix = location
        }
        if location.horizontalAccuracy <= 50 {
            manager.stopUpdatingLocation()
        }
    }
}

/// Keeps a search or county frame at road or country scale. A span wider than the United States becomes the country cap.
enum MapFraming {
    static let minimumDistance: CLLocationDistance = 300
    /// Wide enough for the whole United States on a narrow phone screen, short of a world camera.
    static let maximumDistance: CLLocationDistance = 32_000_000
    /// Where the map opens without a location fix, and where "All coverage" returns: the whole United States.
    static let unitedStates = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.0, longitude: -96.0),
        span: MKCoordinateSpan(latitudeDelta: 36, longitudeDelta: 72))
    /// Spans above this are ignored as camera noise. The United States frame sits inside it.
    static let widestSpan: Double = 90
    /// Top-down distance for the web map's ±0.01° frame, about two kilometers of road.
    static let roadCameraDistance: CLLocationDistance = 4_200

    struct Box: Equatable {
        var minLatitude: Double
        var maxLatitude: Double
        var minLongitude: Double
        var maxLongitude: Double
    }

    /// A coordinate inside the United States and its territories: the 50 states, Washington DC, Puerto Rico and the Virgin Islands.
    static func usable(latitude: Double, longitude: Double) -> Bool {
        guard latitude.isFinite, longitude.isFinite, latitude >= 17, latitude <= 72 else { return false }
        return (longitude >= -180 && longitude <= -64) || longitude >= 172
    }

    /// A frame around a state's counties, from the boxes the store already reports. Counties west of the antimeridian
    /// (the far Aleutians) are left out so one state's box never wraps the globe. Nil when there is nothing usable.
    static func stateFrame(_ counties: [CurveCounty]) -> MKCoordinateRegion? {
        let usableCounties = counties.filter { $0.maxLongitude < 0 && $0.minLongitude.isFinite && $0.minLatitude.isFinite }
        guard let minLat = usableCounties.map(\.minLatitude).min(), let maxLat = usableCounties.map(\.maxLatitude).max(),
              let minLon = usableCounties.map(\.minLongitude).min(), let maxLon = usableCounties.map(\.maxLongitude).max(),
              maxLat > minLat, maxLon > minLon else { return nil }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let latDelta = max(0.5, (maxLat - minLat) * 1.2)
        let lonDelta = max(0.5, (maxLon - minLon) * 1.2)
        guard CLLocationCoordinate2DIsValid(center), latDelta < widestSpan, lonDelta < widestSpan else { return nil }
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta))
    }

    static func focusCoordinate(_ curve: Curve) -> CLLocationCoordinate2D? {
        if usable(latitude: curve.latitude, longitude: curve.longitude) {
            return CLLocationCoordinate2D(latitude: curve.latitude, longitude: curve.longitude)
        }
        let latitude = (curve.minLatitude + curve.maxLatitude) / 2
        let longitude = (curve.minLongitude + curve.maxLongitude) / 2
        let latSpan = curve.maxLatitude - curve.minLatitude
        let lonSpan = curve.maxLongitude - curve.minLongitude
        guard usable(latitude: latitude, longitude: longitude),
              latSpan > 0, lonSpan > 0, latSpan < 0.2, lonSpan < 0.2 else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func cameraDistance(
        latitudeDelta: Double,
        longitudeDelta: Double,
        latitude: Double,
        clamp: ClosedRange<CLLocationDistance>
    ) -> CLLocationDistance {
        let clampedLatitude = min(max(latitude, -60), 60)
        let latMeters = max(latitudeDelta, 0.002) * 111_320
        let lonMeters = max(longitudeDelta, 0.002) * 111_320 * max(0.25, cos(clampedLatitude * .pi / 180))
        let ground = max(latMeters, lonMeters)
        let raw = ground / (2 * tan(15 * .pi / 180))
        guard raw.isFinite else { return clamp.lowerBound }
        return min(max(raw, clamp.lowerBound), clamp.upperBound)
    }

    static func box(_ region: MKCoordinateRegion) -> Box {
        Box(
            minLatitude: region.center.latitude - region.span.latitudeDelta / 2,
            maxLatitude: region.center.latitude + region.span.latitudeDelta / 2,
            minLongitude: region.center.longitude - region.span.longitudeDelta / 2,
            maxLongitude: region.center.longitude + region.span.longitudeDelta / 2)
    }

    static func similar(_ previous: MKCoordinateRegion, _ next: MKCoordinateRegion) -> Bool {
        let span = max(next.span.latitudeDelta, 0.000_01)
        let latShift = abs(previous.center.latitude - next.center.latitude) / span
        let lonShift = abs(previous.center.longitude - next.center.longitude) / max(next.span.longitudeDelta, 0.000_01)
        let zoom = abs(previous.span.latitudeDelta - next.span.latitudeDelta) / span
        return latShift < 0.34 && lonShift < 0.34 && zoom < 0.25
    }

    static func coordinates(_ points: [MapPoint]) -> [CLLocationCoordinate2D] {
        points.compactMap { point in
            guard usable(latitude: point.latitude, longitude: point.longitude) else { return nil }
            return CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        }
    }
}

struct MapCurveLoad {
    struct Request {
        let token: Int
        let region: MKCoordinateRegion
        var detailed: Bool { region.span.latitudeDelta <= 0.12 }
    }

    var curves: [Curve] = []
    private(set) var wide = true
    private var loadToken = 0
    private var lastLoaded: Request?

    mutating func invalidate() {
        loadToken &+= 1
    }

    mutating func begin(_ region: MKCoordinateRegion, showPaved: Bool, showUnpaved: Bool, force: Bool) -> Request? {
        let span = region.span.latitudeDelta
        guard span.isFinite, span > 0,
              region.center.latitude.isFinite,
              region.center.longitude.isFinite else { return nil }
        // Clearing or reusing the map also supersedes any query still in flight.
        invalidate()
        let enabled = showPaved || showUnpaved
        wide = enabled && span > 0.9
        guard enabled, !wide else {
            curves = []
            lastLoaded = nil
            return nil
        }
        // A filter change invalidates the old rows even if the replacement query is interrupted.
        if force { lastLoaded = nil }
        let request = Request(token: loadToken, region: region)
        if let lastLoaded, lastLoaded.detailed == request.detailed,
           MapFraming.similar(lastLoaded.region, region) {
            return nil
        }
        return request
    }

    mutating func finish(_ request: Request, curves: [Curve]) {
        guard request.token == loadToken else { return }
        self.curves = curves
        lastLoaded = request
    }
}

struct MapScreen: View {
    let store: any CurveStore
    @StateObject private var locator = NearbyLocator()
    @State private var load = MapCurveLoad()
    @State private var counties: [CurveCounty] = []
    @State private var selected: Curve?
    @State private var countyName = CoverageCopy.allRegions()
    @State private var stateName: String?
    @State private var showPaved = true
    @State private var showUnpaved = true
    @State private var framed = false
    @State private var region = MapFraming.unitedStates
    @State private var position: MapCameraPosition = .region(MapFraming.unitedStates)
    @State private var searchGeneration = 0
    @State private var cameraToken = 0
    @State private var roadCamera: MapCamera?
    @State private var roadHoldUntil: Date?
    @State private var roadFixes = 0
    @AppStorage(TreadStore.choiceKey) private var treadRaw = ""

    private var tread: TreadChoice { TreadChoice(rawValue: treadRaw) ?? .unsure }

    var body: some View {
        // No selection binding. MapKit frames a missing selection as the default
        // North America camera and writes that camera back over later pinches.
        Map(
            position: $position,
            bounds: MapCameraBounds(
                minimumDistance: MapFraming.minimumDistance,
                maximumDistance: MapFraming.maximumDistance)
        ) {
            UserAnnotation()
            ForEach(load.curves) { curve in
                curveLayers(curve)
            }
            if let selected, !load.curves.contains(where: { $0.id == selected.id }) {
                curveLayers(selected)
            }
        }
        .mapStyle(.standard(elevation: .automatic))
        .mapControls {
            if #available(iOS 26, *) {
                MapScaleView(alignment: .leading)
            } else {
                MapScaleView(anchorEdge: .leading)
            }
            MapCompass()
            MapPitchToggle()
            MapUserLocationButton()
        }
        .navigationTitle("Map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: showAll) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .accessibilityLabel("Reset the map")
            }
        }
        .safeAreaInset(edge: .top, spacing: 8) {
            MapSearchControls(
                store: store,
                counties: counties,
                countyName: $countyName,
                stateName: stateName,
                showPaved: $showPaved,
                showUnpaved: $showUnpaved,
                searchGeneration: searchGeneration,
                statusLine: statusLine,
                locatorStatus: locator.status,
                onPick: pick,
                onCounty: show,
                onState: showState,
                onShowAll: showAll,
                onAllowLocation: locator.allow)
        }
        .sheet(item: $selected) { curve in
            NavigationStack {
                CurveDetailSheet(curve: curve, tread: tread)
            }
            .presentationDetents([.height(300), .medium])
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .onAppear { locator.allow() }
        .task { await loadCatalog() }
        .onMapCameraChange(frequency: .onEnd) { context in
            adopt(context.region)
        }
        .onChange(of: locator.fix) { _, location in
            guard let location, location.horizontalAccuracy <= 100, !framed else { return }
            let coordinate = location.coordinate
            guard CLLocationCoordinate2DIsValid(coordinate),
                  coordinate.latitude.isFinite,
                  abs(coordinate.latitude) > 0.01 || abs(coordinate.longitude) > 0.01 else { return }
            framed = true
            stateName = nil
            countyName = CoverageCopy.allRegions()
            move(to: .region(MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: 3200,
                longitudinalMeters: 3200)))
        }
        .onChange(of: showPaved) { _, _ in
            scheduleLoad(region, force: true)
        }
        .onChange(of: showUnpaved) { _, _ in
            scheduleLoad(region, force: true)
        }
    }

    private var statusLine: String {
        if !showPaved && !showUnpaved { return String(localized: "Turn on paved or unpaved.") }
        if load.wide { return String(localized: "Zoom in, or search.") }
        if load.curves.isEmpty { return String(localized: "No curves here.") }
        return String(localized: "\(load.curves.count) curves")
    }

    @MapContentBuilder
    private func curveLayers(_ curve: Curve) -> some MapContent {
        let line = MapFraming.coordinates(curve.coordinates)
        if line.count >= 2 {
            MapPolyline(coordinates: line)
                .stroke(lineColor(curve), style: MapEncoding.stroke(for: curve.surface, selected: curve.id == selected?.id))
        }
        if let center = MapFraming.focusCoordinate(curve) {
            Annotation("", coordinate: center, anchor: .center) {
                curveDot(curve)
            }
            .annotationTitles(.hidden)
        }
    }

    private func curveDot(_ curve: Curve) -> some View {
        let chosen = curve.id == selected?.id
        return Button {
            pick(curve)
        } label: {
            SurfaceMarkerShape(diamond: MapEncoding.style(for: curve.surface, selected: chosen).diamondMarker)
                .fill(lineColor(curve))
                .frame(width: chosen ? 14 : 10, height: chosen ? 14 : 10)
                .overlay {
                    SurfaceMarkerShape(diamond: MapEncoding.style(for: curve.surface, selected: chosen).diamondMarker)
                        .stroke(Color.white, lineWidth: chosen ? 2.5 : 1.5)
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Curve on \(curve.roadName)")
        .accessibilityValue(Text(curveSpokenDetail(curve)))
    }

    /// Surface, radius, and suggested speed, so a VoiceOver user gets what a sighted user reads from the sheet.
    private func curveSpokenDetail(_ curve: Curve) -> String {
        let range = screeningRange(radiusFeet: curve.radiusFeet, surface: curve.surface, tread: TreadStore.choice ?? .unsure)
        let surface = localizedText(curve.surface == .paved ? "Paved road" : "Unpaved road")
        let speeds = suggestedSpeedRangeText(low: range.low, high: range.high)
        return String(localized: "\(surface), radius \(radiusText(feet: curve.radiusFeet)), suggested speed \(speeds)")
    }

    private func lineColor(_ curve: Curve) -> Color {
        curve.surface == .paved ? RydarTheme.accent : RydarTheme.unpaved
    }

    private func loadCatalog() async {
        let store = store
        let loaded = await Task.detached(priority: .userInitiated) {
            store.counties()
        }.value
        guard !Task.isCancelled else { return }
        counties = loaded
        await Task.detached(priority: .utility) {
            store.warmSearchIndex()
        }.value
    }

    private func adopt(_ next: MKCoordinateRegion) {
        cameraToken &+= 1
        let token = cameraToken
        let span = next.span.latitudeDelta
        guard span.isFinite, span > 0, span < MapFraming.widestSpan,
              next.center.latitude.isFinite, next.center.longitude.isFinite else { return }
        if let until = roadHoldUntil, Date() >= until {
            roadCamera = nil
            roadHoldUntil = nil
        }
        if let camera = roadCamera, span > 1.2, roadFixes < 2 {
            roadFixes += 1
            Task { @MainActor in
                guard token == cameraToken else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    position = .camera(camera)
                }
            }
            return
        }
        Task { @MainActor in
            guard token == cameraToken else { return }
            region = next
            scheduleLoad(next, force: false)
        }
    }

    private func scheduleLoad(_ region: MKCoordinateRegion, force: Bool) {
        let paved = showPaved
        let unpaved = showUnpaved
        guard let request = load.begin(region, showPaved: paved, showUnpaved: unpaved, force: force) else { return }
        let detailed = request.detailed
        let box = MapFraming.box(region)
        let store = store
        let limit = detailed ? 400 : 800
        Task.detached(priority: .userInitiated) {
            let found = store.curves(
                minLatitude: box.minLatitude,
                maxLatitude: box.maxLatitude,
                minLongitude: box.minLongitude,
                maxLongitude: box.maxLongitude,
                limit: limit,
                includeCoordinates: detailed
            ).filter { curve in
                guard canWarn(on: curve) else { return false }
                return curve.surface == .paved ? paved : unpaved
            }
            await MainActor.run {
                load.finish(request, curves: found)
            }
        }
    }

    private func showAll() {
        searchGeneration += 1
        stateName = nil
        countyName = CoverageCopy.allRegions()
        selected = nil
        move(to: .region(MapFraming.unitedStates))
    }

    private func showState(_ group: CountyPicker.StateGroup) {
        searchGeneration += 1
        framed = true
        stateName = group.state
        countyName = group.state
        selected = nil
        guard let frame = MapFraming.stateFrame(group.counties) else {
            move(to: .region(MapFraming.unitedStates))
            return
        }
        move(to: .region(frame))
    }

    private func show(_ county: CurveCounty) {
        searchGeneration += 1
        framed = true
        stateName = county.state
        countyName = county.label
        let center = CLLocationCoordinate2D(
            latitude: (county.minLatitude + county.maxLatitude) / 2,
            longitude: (county.minLongitude + county.maxLongitude) / 2)
        let latDelta = (county.maxLatitude - county.minLatitude) * 1.25
        let lonDelta = (county.maxLongitude - county.minLongitude) * 1.25
        guard latDelta.isFinite, lonDelta.isFinite, latDelta > 0, lonDelta > 0,
              latDelta < 8, lonDelta < 8, CLLocationCoordinate2DIsValid(center) else {
            showAll()
            return
        }
        let countyRegion = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: max(0.02, latDelta),
                longitudeDelta: max(0.02, lonDelta)))
        move(to: .region(countyRegion))
    }

    private func pick(_ curve: Curve) {
        let full = store.curve(id: curve.id) ?? curve
        guard let center = MapFraming.focusCoordinate(full) else { return }
        framed = true
        countyName = full.county
        if let index = load.curves.firstIndex(where: { $0.id == full.id }) {
            if full.coordinates.count >= 2 { load.curves[index] = full }
        } else {
            load.curves.insert(full, at: 0)
        }
        selected = full
        let camera = MapCamera(
            centerCoordinate: center,
            distance: MapFraming.roadCameraDistance,
            heading: 0,
            pitch: 0)
        move(to: .camera(camera), holding: camera)
    }

    private func move(to next: MapCameraPosition, holding camera: MapCamera? = nil) {
        load.invalidate()
        if let camera {
            roadCamera = camera
            roadFixes = 0
            roadHoldUntil = Date().addingTimeInterval(0.7)
        } else {
            roadCamera = nil
            roadHoldUntil = nil
        }
        withAnimation(.smooth(duration: 0.45)) {
            position = next
        }
    }
}

private struct MapSearchControls: View {
    let store: any CurveStore
    let counties: [CurveCounty]
    @Binding var countyName: String
    var stateName: String?
    @Binding var showPaved: Bool
    @Binding var showUnpaved: Bool
    var searchGeneration: Int
    var statusLine: String
    var locatorStatus: CLAuthorizationStatus
    var onPick: (Curve) -> Void
    var onCounty: (CurveCounty) -> Void
    var onState: (CountyPicker.StateGroup) -> Void
    var onShowAll: () -> Void
    var onAllowLocation: () -> Void

    @State private var query = ""
    @State private var results: [Curve] = []
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool
    @Namespace private var mapGlass

    var body: some View {
        liquidGlassGroup {
            VStack(alignment: .leading, spacing: 14) {
                searchCard
                if query.count >= 2 && !results.isEmpty {
                    searchResults
                        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                }
                countyMenu
                HStack(spacing: 8) {
                    surfaceButton("Paved", surface: .paved, on: showPaved, color: RydarTheme.accent) {
                        showPaved.toggle()
                    }
                    surfaceButton("Unpaved", surface: .unpaved, on: showUnpaved, color: RydarTheme.unpaved) {
                        showUnpaved.toggle()
                    }
                }
                if locatorStatus == .notDetermined {
                    Button(action: onAllowLocation) {
                        Text(PermissionStepCopy.continueKey)
                    }
                    .liquidGlassButton(prominent: true)
                    .mapGlassID("location", in: mapGlass)
                    .accessibilityHint(Text(PermissionStepCopy.locationHintKey))
                    .accessibilityIdentifier("nearbyContinue")
                }
            }
            .animation(.smooth(duration: 0.32), value: results.count)
            .animation(.smooth(duration: 0.32), value: locatorStatus.rawValue)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .onChange(of: query) { _, _ in scheduleSearch() }
        .onChange(of: showPaved) { _, _ in scheduleSearch() }
        .onChange(of: showUnpaved) { _, _ in scheduleSearch() }
        .onChange(of: searchGeneration) { _, _ in clearSearch() }
    }

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Road name", text: $query)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .onSubmit {
                        if let first = results.first { choose(first) }
                    }
                    .accessibilityIdentifier("mapSearch")
                if !query.isEmpty {
                    Button {
                        clearSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear road search")
                }
            }
            Text(statusLine)
                .font(.caption)
                .foregroundStyle(.secondary)
            if PermissionStepCopy.showsDeniedNote(locatorStatus) {
                Text("Location is off. Search or pick a county.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button { PermissionStepCopy.openSettings() } label: {
                    Text(PermissionStepCopy.openSettingsKey)
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("mapOpenSettings")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous), interactive: true)
        .mapGlassID("search", in: mapGlass)
    }

    private var searchResults: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(results) { curve in
                    Button { choose(curve) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(curve.roadName.isEmpty ? String(localized: "Unnamed road") : curve.roadName)
                                .font(.subheadline.weight(.semibold))
                            Text("\(curve.county) County")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if curve.id != results.last?.id {
                        Divider().padding(.leading, 14)
                    }
                }
            }
        }
        .frame(maxHeight: 240)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .mapGlassID("results", in: mapGlass)
    }

    private var layout: CountyPicker.Layout { CountyPicker.layout(counties) }

    /// The place menu: every state in alphabetical order, none first. Picking a state frames it and adds a menu of its counties.
    private var countyMenu: some View {
        HStack(spacing: 8) {
            Menu {
                Button(CoverageCopy.allRegions(), systemImage: "map", action: onShowAll)
                ForEach(layout.ungrouped) { county in
                    Button(county.name, systemImage: "mappin.and.ellipse") { onCounty(county) }
                }
                ForEach(layout.states) { group in
                    Button(group.state, systemImage: "mappin.and.ellipse") { onState(group) }
                }
            } label: {
                Label(countyName, systemImage: "map")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .liquidGlassButton()
            .mapGlassID("county", in: mapGlass)
            .accessibilityIdentifier("mapCounty")
            if let group = layout.states.first(where: { $0.state == stateName }) {
                Menu {
                    ForEach(group.counties) { county in
                        Button(county.name, systemImage: "mappin.and.ellipse") { onCounty(county) }
                    }
                } label: {
                    Label("Counties", systemImage: "list.bullet")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                .liquidGlassButton()
                .mapGlassID("counties", in: mapGlass)
                .accessibilityIdentifier("mapStateCounties")
            }
        }
    }

    private func surfaceButton(_ title: String, surface: RoadSurface, on: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Label(LocalizedStringKey(title), systemImage: on ? "checkmark.circle.fill" : "circle")
                SurfaceLegendSwatch(surface: surface)
            }
            .font(.subheadline.weight(.semibold))
        }
        .liquidGlassButton(tint: on ? color : nil)
        .mapGlassID("surface-\(title)", in: mapGlass)
        .accessibilityIdentifier("surface-\(title)")
        .accessibilityHint(Text(MapEncoding.legendText(for: surface)))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func liquidGlassGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 10, content: content)
        } else {
            content()
        }
    }

    private func choose(_ curve: Curve) {
        clearSearch()
        onPick(curve)
    }

    private func clearSearch() {
        searchTask?.cancel()
        query = ""
        results = []
        searchFocused = false
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            return
        }
        let paved = showPaved
        let unpaved = showUnpaved
        let store = store
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) {
                store.searchRoads(trimmed, limit: 8, includePaved: paved, includeUnpaved: unpaved)
            }.value
            guard !Task.isCancelled else { return }
            results = found
        }
    }
}

private struct CurveDetailSheet: View {
    var curve: Curve
    var tread: TreadChoice
    @AppStorage(UnitSystem.key) private var units = UnitSystem.imperial.rawValue
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(curve.county) County")
                    .font(.title3.weight(.semibold))
                Label(LocalizedStringKey(curve.surface == .paved ? "Paved road" : "Unpaved road"), systemImage: "road.lanes")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(MapEncoding.legendText(for: curve.surface))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(radiusText(feet: curve.radiusFeet)) radius · \(curve.deflectionDegrees, specifier: "%.0f")° turn")
                    .font(.subheadline)
                ScreeningRangeLabel(range: screeningRange(
                    radiusFeet: curve.radiusFeet,
                    surface: curve.surface,
                    tread: tread))
                WhyThisSpeedButton(explanation: SpeedExplanation.make(
                    radiusFeet: curve.radiusFeet,
                    surface: curve.surface,
                    tread: tread,
                    range: screeningRange(radiusFeet: curve.radiusFeet, surface: curve.surface, tread: tread)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .navigationTitle(curve.roadName.isEmpty ? String(localized: "Unnamed road") : curve.roadName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                MapCloseButton(action: dismiss.callAsFunction)
            }
        }
        .accessibilityIdentifier("curveDetail")
    }
}

private struct MapCloseButton: View {
    var action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            Button(role: .close, action: action) {
                Image(systemName: "xmark")
            }
            .accessibilityLabel("Close curve details")
        } else {
            Button(action: action) {
                Image(systemName: "xmark")
            }
            .accessibilityLabel("Close curve details")
        }
    }
}

private extension View {
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func liquidGlassButton(tint: Color? = nil, prominent: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else if let tint {
                self.buttonStyle(.glass(.regular.tint(tint)))
            } else {
                self.buttonStyle(.glass)
            }
        } else if prominent {
            self.buttonStyle(.borderedProminent)
        } else {
            self.buttonStyle(.bordered)
                .tint(tint)
        }
    }

    @ViewBuilder
    func mapGlassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
    }
}
