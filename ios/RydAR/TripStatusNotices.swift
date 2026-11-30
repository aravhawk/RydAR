import SwiftUI

/// What the drive screen says when something other than the road needs the rider's attention:
/// a spoken alert that could not be heard, a paused camera check, a trip left parked.
enum TripStatusText {
    static let parkedTitle = String(localized: "This trip has been parked for 30 minutes. Warnings are still on.")
    static let parkedAction = String(localized: "End trip")
}

struct TripStatusNotices: View {
    @ObservedObject var trip: TripScreenBridge
    var onEndTrip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let banner = trip.alertBanner {
                Label(banner, systemImage: "speaker.slash.fill")
                    .font(.headline)
                    .foregroundStyle(RydarTheme.warningText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(banner))
                    .accessibilityIdentifier("audioBanner")
            }
            if let notice = trip.powerNotice {
                Text(notice)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("powerNotice")
            }
            if trip.askEndTrip {
                Text(TripStatusText.parkedTitle)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Button(TripStatusText.parkedAction, action: onEndTrip)
                    .rydarGlassAction()
                    .accessibilityIdentifier("endParkedTrip")
            }
        }
        .accessibilityElement(children: .contain)
    }
}
