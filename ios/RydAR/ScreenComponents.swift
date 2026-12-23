import AVFoundation
import SwiftUI
import MapKit
import UIKit

enum RydarTheme {
    static let accent = Color.teal
    /// Unpaved roads on the map and in its filter. Paved uses the accent.
    static let unpaved = Color(red: 0.77, green: 0.48, blue: 0.17)
    /// Text on a light background. System teal and orange are under 3:1 there.
    static let accentText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? .systemTeal
            : UIColor(red: 0.0, green: 0.40, blue: 0.48, alpha: 1)
    })
    static let warningText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? .systemOrange
            : UIColor(red: 0.72, green: 0.28, blue: 0.0, alpha: 1)
    })
    static let background = Color(uiColor: .systemGroupedBackground)
}

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system = "System"
    case dark = "Dark"
    case light = "Light"
    var id: String { rawValue }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

/// Shared glass radii. A nested thumbnail uses the plate radius minus the inset,
/// so its corners sit on the same center as the plate instead of looking square inside it.
enum RydarShape {
    static let glassRadius: CGFloat = 34
    static let glassInset: CGFloat = 12
    static var nestedRadius: CGFloat { glassRadius - glassInset }
}

struct RydarCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(RydarShape.glassInset)
            .containerShape(RoundedRectangle(cornerRadius: RydarShape.glassRadius, style: .continuous))
            .rydarGlassPlate()
    }
}

/// Sentence-case status label. Replaces the tracked all-caps eyebrow.
struct RydarEyebrow: View {
    var text: String
    var body: some View {
        Text(localizedText(text))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
    }
}

struct ScreeningRangeLabel: View {
    var range: ScreeningRange
    @AppStorage(UnitSystem.key) private var units = UnitSystem.imperial.rawValue
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "\(displaySpeed(mph: range.low, down: true))–\(displaySpeed(mph: range.high, down: true)) \(UnitSystem.current.speedUnit)")
                .font(.title2.bold().monospacedDigit())
            Text("Suggested speed")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Presentation only: the engine remains the authority on how camera evidence and records combine.
struct DriveSurfacePresentation {
    var label: String
    var source: String?

    static func make(fileSurface: RoadSurface?, camera: CameraEvidence?, threshold: Double,
                     cameraLive: Bool) -> Self? {
        guard let fileSurface else {
            return cameraLive ? Self(label: liveRoadLabel(camera: camera), source: nil) : nil
        }
        let (surface, status) = fuseSurface(fileLabel: fileSurface,
                                            camera: cameraLive ? camera : nil, threshold: threshold)
        let source: String
        switch status {
        case .unconfirmed: source = "From road records"
        case .cameraLowered: source = "Camera sees gravel"
        case .conflictKeptUnpaved: source = "Records say gravel; kept cautious"
        case .confirmed: source = "Records and camera agree"
        }
        return Self(label: surface == .paved ? "Paved" : "Unpaved", source: source)
    }
}

private struct DriveSurfaceLines: View {
    var surface: DriveSurfacePresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(localizedText(surface.label), systemImage: "road.lanes")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let source = surface.source {
                Text(localizedText(source))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("liveRoadSurface")
    }
}

struct SurfaceBadge: View {
    var surface: DriveSurfacePresentation

    var body: some View {
        DriveSurfaceLines(surface: surface)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .rydarGlassChip()
    }
}

extension DriverMode {
    var screenTitle: String {
        switch self {
        case .adult: return String(localized: "Driver")
        case .under18: return String(localized: "Teen driver")
        case .passenger: return PassengerCopy.title
        }
    }
    var screenDetail: String {
        switch self {
        case .adult: return String(localized: "Drive screen, camera, and spoken warnings.")
        case .under18: return String(localized: "Spoken warnings only. No screen or camera.")
        case .passenger: return PassengerCopy.detail
        }
    }
}

extension View {
    /// Primary call to action. Capsule glass on iOS 26, bordered capsule before that.
    @ViewBuilder
    func rydarProminentAction() -> some View {
        if #available(iOS 26, *) {
            self.buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
        } else {
            self.buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
        }
    }

    /// Secondary control. Regular glass on iOS 26, bordered capsule before that.
    @ViewBuilder
    func rydarGlassAction() -> some View {
        if #available(iOS 26, *) {
            self.buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        } else {
            self.buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
    }

    @ViewBuilder
    func rydarGlassChip() -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
    }

    /// Liquid Glass plate. An explicit continuous radius, because a concentric
    /// rectangle with no shaped ancestor collapses to a square.
    @ViewBuilder
    func rydarGlassPlate() -> some View {
        let shape = RoundedRectangle(cornerRadius: RydarShape.glassRadius, style: .continuous)
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .clipShape(shape)
        }
    }

    /// Pins a primary action to the bottom edge. On iOS 26 the bar gets the soft scroll-edge
    /// treatment, so content fades out under the glass button instead of running behind it.
    @ViewBuilder
    func rydarBottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        let padded = bar()
            .padding(.horizontal, 20)
            .padding(.bottom, 4)
        if #available(iOS 26, *) {
            self.safeAreaBar(edge: .bottom, spacing: 12) { padded }
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 12) { padded }
        }
    }

    /// A partial-height sheet keeps the system glass on iOS 26. Earlier systems get the grouped
    /// background, since a plain sheet there is a flat white or black slab.
    @ViewBuilder
    func rydarSheetSurface() -> some View {
        if #available(iOS 26, *) {
            self
        } else {
            self.background(RydarTheme.background.ignoresSafeArea())
                .presentationBackground(RydarTheme.background)
        }
    }

    /// Rows that sit inside a sheet. Quiet fill over glass, grouped fill over the old slab.
    @ViewBuilder
    func rydarSheetRows(radius: CGFloat = 26) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(iOS 26, *) {
            self.background(.quaternary, in: shape)
        } else {
            self.background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
        }
    }
}

/// Blends nearby glass controls. One control is unchanged.
struct RydarGlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// What the live road label says. It follows the camera whether or not a curve is near.
func liveRoadLabel(camera: CameraEvidence?) -> String {
    switch camera?.label {
    case .paved: return "Paved"
    case .unpaved: return "Unpaved"
    case .cantTell, nil: return "Reading road…"
    }
}

/// Live view of the dash camera. The preview layer is the view's own layer, so the
/// rounded corner has to be set on that layer or the video stays square. Nothing is saved.
struct CameraPreviewView: UIViewRepresentable {
    var session: AVCaptureSession
    var cornerRadius: CGFloat

    func makeUIView(context: Context) -> PreviewHost {
        let host = PreviewHost()
        host.backgroundColor = .clear
        host.isOpaque = false
        host.previewLayer.videoGravity = .resizeAspectFill
        host.previewLayer.session = session
        host.cornerRadius = cornerRadius
        return host
    }

    func updateUIView(_ host: PreviewHost, context: Context) {
        if host.previewLayer.session !== session {
            host.previewLayer.session = session
        }
        host.cornerRadius = cornerRadius
    }

    final class PreviewHost: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var cornerRadius: CGFloat = 0 {
            didSet { applyShape() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            applyShape()
        }

        private func applyShape() {
            clipsToBounds = true
            previewLayer.masksToBounds = true
            previewLayer.cornerRadius = cornerRadius
            previewLayer.cornerCurve = .continuous
        }
    }
}

/// Camera status and a single road-surface assessment. Keep the preview decorative.
struct DashCameraCard: View {
    var status: String
    var session: AVCaptureSession?
    var surface: DriveSurfacePresentation?
    var live: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if live, !typeSize.isAccessibilitySize, let session {
                CameraPreviewView(session: session, cornerRadius: RydarShape.nestedRadius)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: RydarShape.nestedRadius, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Label(localizedText(status), systemImage: "camera")
                    .font(.subheadline.weight(.semibold))
                    .symbolRenderingMode(.monochrome)
                    .fixedSize(horizontal: false, vertical: true)
                if let surface {
                    DriveSurfaceLines(surface: surface)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A small map of where the rider is. It does not pan, zoom, or take taps.
/// MapKit keeps vector tiles and polygon groups for as long as a map view lives, so a two hour drive keeps growing.
/// The drive screen therefore rebuilds the glance map on a timer and after a memory warning. A rebuild waits while a
/// warning banner is on screen, so a blank map never shows during a warning.
enum GlanceMapRefresh {
    static let interval: TimeInterval = 600
    static let retryWhileWarning: TimeInterval = 5

    static func shouldRebuild(secondsSinceBuild: TimeInterval, warningVisible: Bool, memoryWarning: Bool) -> Bool {
        if warningVisible { return false }
        return memoryWarning || secondsSinceBuild >= interval
    }
}

struct DriveGlanceMap: View {
    var latitude: Double
    var longitude: Double
    var warningVisible = false
    @State private var position: MapCameraPosition
    @State private var generation = 0
    @State private var builtAt = Date()
    @State private var memoryWarning = false

    init(latitude: Double, longitude: Double, warningVisible: Bool = false) {
        self.latitude = latitude
        self.longitude = longitude
        self.warningVisible = warningVisible
        _position = State(initialValue: Self.camera(latitude: latitude, longitude: longitude))
    }

    var body: some View {
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        Map(position: $position, interactionModes: []) {
            Annotation("You", coordinate: coordinate, anchor: .center) {
                Circle()
                    .fill(RydarTheme.accent)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false))
        .mapControls({})
        .allowsHitTesting(false)
        .frame(maxWidth: .infinity)
        .frame(height: 148)
        .clipShape(RoundedRectangle(cornerRadius: RydarShape.glassRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your location")
        .accessibilityIdentifier("driveMap")
        .id(generation)
        .onChange(of: latitude) { _, _ in position = Self.camera(latitude: latitude, longitude: longitude) }
        .onChange(of: longitude) { _, _ in position = Self.camera(latitude: latitude, longitude: longitude) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            memoryWarning = true
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(GlanceMapRefresh.retryWhileWarning * 1_000_000_000))
                if GlanceMapRefresh.shouldRebuild(
                    secondsSinceBuild: Date().timeIntervalSince(builtAt),
                    warningVisible: warningVisible,
                    memoryWarning: memoryWarning
                ) {
                    position = Self.camera(latitude: latitude, longitude: longitude)
                    generation += 1
                    builtAt = Date()
                    memoryWarning = false
                }
            }
        }
    }

    private static func camera(latitude: Double, longitude: Double) -> MapCameraPosition {
        .camera(MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            distance: 520
        ))
    }
}
