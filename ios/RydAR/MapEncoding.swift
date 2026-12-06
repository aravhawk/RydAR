import SwiftUI

/// How a road surface is drawn on the map. Color alone is not enough for color-blind riders,
/// so paved is a solid line with round markers and unpaved is a dashed, heavier line with diamond markers.
struct SurfaceLineStyle: Equatable {
    var width: CGFloat
    var dash: [CGFloat]
    var diamondMarker: Bool
}

enum MapEncoding {
    static func style(for surface: RoadSurface, selected: Bool) -> SurfaceLineStyle {
        switch surface {
        case .paved:
            return SurfaceLineStyle(width: selected ? 8 : 5, dash: [], diamondMarker: false)
        case .unpaved:
            return SurfaceLineStyle(width: selected ? 9 : 6, dash: [7, 5], diamondMarker: true)
        }
    }

    static func stroke(for surface: RoadSurface, selected: Bool) -> StrokeStyle {
        let line = style(for: surface, selected: selected)
        return StrokeStyle(
            lineWidth: line.width,
            lineCap: line.dash.isEmpty ? .round : .butt,
            lineJoin: .round,
            dash: line.dash
        )
    }

    /// Spoken or written description of how a surface is drawn, for the legend and VoiceOver hints.
    static func legendText(for surface: RoadSurface) -> String {
        switch surface {
        case .paved: return String(localized: "Shown as a solid line with round markers.")
        case .unpaved: return String(localized: "Shown as a dashed line with diamond markers.")
        }
    }

    static func color(for surface: RoadSurface) -> Color {
        surface == .paved ? RydarTheme.accent : RydarTheme.unpaved
    }
}

struct SurfaceMarkerShape: Shape {
    var diamond: Bool

    func path(in rect: CGRect) -> Path {
        guard diamond else { return Circle().path(in: rect) }
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

/// A short sample of a surface's map line, for the filter chips and legend.
struct SurfaceLegendSwatch: View {
    var surface: RoadSurface

    var body: some View {
        let line = MapEncoding.style(for: surface, selected: false)
        Path { path in
            path.move(to: CGPoint(x: 0, y: 5))
            path.addLine(to: CGPoint(x: 34, y: 5))
        }
        .stroke(MapEncoding.color(for: surface), style: MapEncoding.stroke(for: surface, selected: false))
        .frame(width: 34, height: 10)
        .overlay {
            SurfaceMarkerShape(diamond: line.diamondMarker)
                .fill(MapEncoding.color(for: surface))
                .frame(width: 10, height: 10)
                .overlay(SurfaceMarkerShape(diamond: line.diamondMarker).stroke(Color.white, lineWidth: 1))
        }
        .accessibilityHidden(true)
    }
}
