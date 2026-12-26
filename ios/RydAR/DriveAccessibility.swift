import SwiftUI
import UIKit

/// Looks up a runtime string in the String Catalog. Used for English sentences that models build
/// (a GPS status, a road surface) so the view can show them in the device's language.
func localizedText(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Contrast, in WCAG terms, between two sRGB colors.
struct RGB: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func contrast(with other: RGB) -> Double {
        let high = max(luminance, other.luminance)
        let low = min(luminance, other.luminance)
        return (high + 0.05) / (low + 0.05)
    }

    var color: Color { Color(red: red, green: green, blue: blue) }
}

/// What the drive screen does for low vision. Increase Contrast and Bold Text from the system
/// both count, and so does the drive screen's own switch in Settings.
struct DriveContrast: Equatable {
    static let key = "rydar.driveHighContrast"
    static let defaultEnabled = true

    var userHighContrast: Bool
    var systemIncreasedContrast: Bool
    var boldText: Bool

    var highContrast: Bool { userHighContrast || systemIncreasedContrast }
    /// Secondary text turns primary, so small gray labels stay readable in sun and with low vision.
    var secondaryUsesPrimary: Bool { highContrast || boldText }
    var showsGlass: Bool { !highContrast }
}

enum DrivePalette {
    static let lightBackground = RGB(red: 1, green: 1, blue: 1)
    static let darkBackground = RGB(red: 0, green: 0, blue: 0)
    /// Warning text, high-contrast mode.
    static let lightWarning = RGB(red: 0.55, green: 0.10, blue: 0.0)
    static let darkWarning = RGB(red: 1.0, green: 0.80, blue: 0.35)
    /// The banner is white text on this red in both appearances.
    static let bannerBackground = RGB(red: 0.62, green: 0.08, blue: 0.04)
    static let bannerPulseOpacity = 0.94
    static let bannerText = RGB(red: 1, green: 1, blue: 1)
    /// Standard warning text, as RydarTheme draws it on the light background.
    static let standardLightWarning = RGB(red: 0.72, green: 0.28, blue: 0.0)

    static func warning(dark: Bool, highContrast: Bool) -> Color {
        if highContrast { return (dark ? darkWarning : lightWarning).color }
        return RydarTheme.warningText
    }
}

/// One sentence for VoiceOver that covers the whole curve readout, in reading order.
func driveAccessibilitySummary(
    distance: String?,
    headline: String,
    notice: String?,
    surface: String?,
    range: String?
) -> String {
    let leading = distance.map { String(localized: "Next curve in \($0)") }
    let parts = [leading, headline, notice, surface, range]
        .compactMap { $0 }
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .map { part in
            var trimmed = part
            while let last = trimmed.last, ".!?".contains(last) { trimmed.removeLast() }
            return trimmed
        }
    return parts.joined(separator: ". ")
}

/// "22 to 25 mph" in English and "22 a 25 mph" in Spanish; the unit follows the rider's setting.
/// Display only. Spoken warnings are built in SpokenCopy.
func suggestedSpeedRangeText(low: Double, high: Double, bundle: Bundle = .main) -> String {
    let lowText = displaySpeed(mph: low, down: true)
    let highText = displaySpeed(mph: high, down: true)
    let unit = UnitSystem.current.speedUnit
    return String(localized: "\(lowText) to \(highText) \(unit)", bundle: bundle)
}

/// A full-width alert for the adult drive screen. It is the visual channel for deaf and
/// hard-of-hearing drivers, loud cabins, and helmets. It pairs a symbol and words with the color.
struct WarningBanner: View {
    var alert: WarningAlert
    var reduceMotion: Bool
    @State private var pulse = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .accessibilityHidden(true)
            Text(alert.line)
                .font(.title3.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(DrivePalette.bannerText.color)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Color(.systemBackground)
                DrivePalette.bannerBackground.color.opacity(pulse ? DrivePalette.bannerPulseOpacity : 1)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.25).repeatCount(5, autoreverses: true)) {
                pulse = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(alert.line))
        .accessibilityAddTraits(.isStaticText)
        .accessibilitySortPriority(100)
        .accessibilityIdentifier("warningBanner")
    }
}
