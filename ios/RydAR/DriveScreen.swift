import SwiftUI
import UIKit

struct DriveScreen: View {
    @ObservedObject var trip: TripScreenBridge
    var onFinish: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var distanceSize: CGFloat = 64
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 52
    @AppStorage(DriveContrast.key) private var userHighContrast = DriveContrast.defaultEnabled
    @Environment(\.colorSchemeContrast) private var colorContrast
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var shownAlert: WarningAlert?

    private var soundAllowed: Bool { trip.driverMode.map(allowsInDriveSound) ?? false }
    private var audioOnly: Bool { trip.driverMode == .under18 }
    private var passenger: Bool { trip.driverMode == .passenger }
    private var showsCamera: Bool { !audioOnly && !passenger }
    private var mergesSurfaceWithCamera: Bool {
        showsCamera && soundAllowed && !trip.drive.isPaused && trip.drive.cameraRunning && trip.drive.nextCurve != nil
    }
    private var driveSurface: DriveSurfacePresentation? {
        DriveSurfacePresentation.make(fileSurface: trip.drive.nextCurve?.surface,
                                      camera: trip.drive.cameraEvidence, threshold: trip.drive.cameraThreshold,
                                      cameraLive: showsCamera && soundAllowed && trip.drive.cameraRunning && !trip.drive.isPaused)
    }
    private var showsMap: Bool { (soundAllowed || passenger) && !audioOnly && !trip.drive.isPaused }
    private var landscape: Bool { verticalSizeClass == .compact }
    /// At the largest text sizes the camera card moves into the scrolling readout so Pause keeps its room.
    private var largeType: Bool { typeSize >= .accessibility2 }
    private var contrast: DriveContrast {
        DriveContrast(
            userHighContrast: userHighContrast,
            systemIncreasedContrast: colorContrast == .increased,
            boldText: legibilityWeight == .bold
        )
    }
    private var secondary: AnyShapeStyle {
        contrast.secondaryUsesPrimary ? AnyShapeStyle(Color.primary) : AnyShapeStyle(HierarchicalShapeStyle.secondary)
    }
    private var warningColor: Color {
        DrivePalette.warning(dark: colorScheme == .dark, highContrast: contrast.highContrast)
    }
    /// False once GPS is announced lost or never arrived: the last curve and speed are not shown as current.
    private var fixIsCurrent: Bool {
        driveFixIsCurrent(paused: trip.drive.isPaused, availability: trip.drive.warningAvailability)
    }
    /// Curve name, or the rider's place while stopped. A stop does not repeat "Standing still".
    private var readout: DriveReadout {
        driveReadout(
            hasCurve: trip.drive.nextCurve != nil,
            roadName: trip.drive.nextCurve?.roadName,
            gpsStatus: trip.drive.gpsStatus,
            measuredSpeedMPH: trip.drive.measuredSpeedMPH,
            placeTitle: trip.drive.placeTitle,
            placeDetail: trip.drive.placeDetail,
            outsideArkansas: trip.drive.outsideArkansas
        )
    }

    var body: some View {
        Group {
            if landscape {
                landscapeLayout
            } else {
                portraitLayout
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .overlay(alignment: .top) {
            if let shownAlert {
                WarningBanner(alert: shownAlert, reduceMotion: reduceMotion)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .default, value: shownAlert?.id)
        .onChange(of: trip.alert?.id) { _, _ in
            guard let alert = trip.alert, alert.delivery.banner else {
                shownAlert = nil
                return
            }
            shownAlert = alert
            if let text = voiceOverAnnouncement(for: alert, voiceOverRunning: UIAccessibility.isVoiceOverRunning) {
                AccessibilityNotification.Announcement(text).post()
            }
        }
        .task(id: shownAlert?.id) {
            guard shownAlert != nil else { return }
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled { shownAlert = nil }
        }
        // Content scrolls and Pause stays pinned, so the cap can sit higher than it did when this screen was fixed.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .navigationBar)
    }

    private var portraitLayout: some View {
        VStack(alignment: .leading, spacing: 24) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    TripStatusNotices(trip: trip, onEndTrip: onFinish)
                    glanceMap
                    mainBlock
                    if showsCamera && (largeType || mergesSurfaceWithCamera) { cameraCard }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            if showsCamera && !largeType && !mergesSurfaceWithCamera { cameraCard }
            controls
        }
    }

    /// Landscape: the readout on the left, the camera and Pause on the right.
    private var landscapeLayout: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        TripStatusNotices(trip: trip, onEndTrip: onFinish)
                        mainBlock
                        if mergesSurfaceWithCamera { cameraCard }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                if showsCamera && !mergesSurfaceWithCamera { cameraCard }
                controls
            }
            .frame(maxWidth: 320)
        }
    }

    private var header: some View {
        HStack {
            RydarEyebrow(text: trip.drive.isPaused ? "Trip paused" : (passenger ? PassengerCopy.eyebrow : trip.drive.tripTitle))
            Spacer()
            Image(systemName: soundAllowed ? "speaker.wave.2" : "speaker.slash")
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(secondary)
                .accessibilityLabel(soundAllowed ? Text("Sound on") : Text("Sound off"))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("driveHeader")
    }

    @ViewBuilder
    private var glanceMap: some View {
        if showsMap, fixIsCurrent, !landscape, let latitude = trip.drive.latitude, let longitude = trip.drive.longitude {
            DriveGlanceMap(latitude: latitude, longitude: longitude, warningVisible: shownAlert != nil)
        }
    }

    @ViewBuilder
    private var mainBlock: some View {
        if audioOnly || (!soundAllowed && !passenger) {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: iconSize))
                    .foregroundStyle(RydarTheme.accent)
                    .accessibilityHidden(true)
                Text("Put the phone away.")
                    .font(.largeTitle.bold())
                Text(localizedText(warningStatusLine(paused: trip.drive.isPaused, availability: trip.drive.warningAvailability)))
                    .font(.title2.weight(.semibold))
                    .accessibilityIdentifier("warningStatus")
                if !trip.drive.isPaused, trip.drive.warningAvailability == .waitingForLocation {
                    Text(localizedText(trip.drive.gpsStatus))
                        .font(.title3)
                        .accessibilityIdentifier("driveLocationStatus")
                } else if let line = trip.drive.noticeLine,
                          line != warningStatusLine(paused: trip.drive.isPaused, availability: trip.drive.warningAvailability) {
                    Text(localizedText(line))
                        .font(.title3)
                        .accessibilityIdentifier("driveNotice")
                }
            }
            .accessibilityElement(children: .combine)
        } else if trip.drive.isPaused {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Paused")
                        .font(.system(.largeTitle, design: .rounded).bold())
                    Text("Warnings paused.")
                        .foregroundStyle(secondary)
                }
                .accessibilityElement(children: .combine)
                if let explanation = pausedExplanation {
                    WhyThisSpeedButton(explanation: explanation)
                }
            }
        } else {
            liveReadout
        }
    }

    /// While parked, the paused screen can explain the last suggested speed.
    private var pausedExplanation: SpeedExplanation? {
        guard let curve = trip.drive.nextCurve, let range = trip.drive.screeningRange else { return nil }
        return SpeedExplanation.make(
            radiusFeet: curve.radiusFeet,
            surface: curve.surface,
            tread: TreadStore.choice ?? .unsure,
            range: range
        )
    }

    private var liveReadout: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let line = trip.drive.noticeLine {
                Text(localizedText(line))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(warningColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("driveNotice")
            }
            if fixIsCurrent {
                curveReadout
            } else {
                unavailableCurveReadout
            }
            HStack(alignment: .firstTextBaseline) {
                if fixIsCurrent, let mph = readout.speedMPH {
                    Text(speedText(mph: mph))
                        .font(.title3.monospacedDigit().bold())
                        .accessibilityIdentifier("measuredSpeed")
                    Text("now")
                        .font(.caption)
                        .foregroundStyle(secondary)
                } else {
                    Text("Speed unknown")
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                }
                Spacer()
                if fixIsCurrent, let pin = readout.locationPin, pin != trip.drive.gpsStatus {
                    Label(localizedText(pin), systemImage: "location")
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                        .symbolRenderingMode(.monochrome)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                        .accessibilityIdentifier("riderLocation")
                }
            }
            WetRoadToggle()
            if fixIsCurrent, let measured = trip.drive.measuredSpeedMPH,
               let prompt = trip.drive.promptSpeedMPH,
               measured - prompt > 3 {
                Text("GPS speed is shaky. Using \(speedText(mph: prompt)).")
                    .font(.caption)
                    .foregroundStyle(secondary)
            }
        }
    }

    /// No current fix: the notice above says why; no old distance, curve or advice is shown.
    private var unavailableCurveReadout: some View {
        VStack(alignment: .leading, spacing: 24) {
            RydarEyebrow(text: "Next curve")
            Text("—")
                .font(.system(size: distanceSize, weight: .bold, design: .rounded))
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("driveReadoutUnavailable")
    }

    /// The curve, its distance, and its advice as one VoiceOver element, so a swipe reads it in order.
    private var curveReadout: some View {
        let shown: String? = {
            guard let distance = trip.drive.distanceMeters, distance.isFinite, distance >= 0 else { return nil }
            return distanceText(meters: distance)
        }()
        return VStack(alignment: .leading, spacing: 24) {
            RydarEyebrow(text: "Next curve")
            if let shown {
                Text(shown)
                    .font(.system(size: distanceSize, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .accessibilityIdentifier("nextCurveDistance")
            } else {
                Text("—")
                    .font(.system(size: distanceSize, weight: .bold, design: .rounded))
            }
            Text(localizedText(readout.headline))
                .font(.title2.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("driveHeadline")
            if let notice = trip.drive.advisoryNotice {
                let warning = trip.drive.advisoryWarning ?? false
                Text(localizedText(notice))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(warning ? warningColor : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("advisorySpeed")
            }
            if trip.drive.nextCurve != nil {
                if !mergesSurfaceWithCamera, let surface = driveSurface {
                    SurfaceBadge(surface: surface)
                }
                if let range = trip.drive.screeningRange {
                    ScreeningRangeLabel(range: range)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(curveSummary(distance: shown)))
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("driveReadout")
    }

    private func curveSummary(distance: String?) -> String {
        var surface: String?
        var range: String?
        if trip.drive.nextCurve != nil {
            if !mergesSurfaceWithCamera, let presentation = driveSurface {
                surface = ([presentation.label] + (presentation.source.map { [$0] } ?? []))
                    .map(localizedText).joined(separator: ". ")
            }
            if let screening = trip.drive.screeningRange {
                let text = suggestedSpeedRangeText(low: screening.low, high: screening.high)
                range = String(localized: "Suggested range \(text)")
            }
        }
        return driveAccessibilitySummary(
            distance: distance,
            headline: localizedText(readout.headline),
            notice: trip.drive.advisoryNotice.map(localizedText),
            surface: surface,
            range: range
        )
    }

    private var cameraCard: some View {
        RydarCard {
            DashCameraCard(
                status: soundAllowed && !trip.drive.isPaused ? trip.drive.cameraStatus : "Camera off",
                session: trip.cameraPreview,
                surface: (mergesSurfaceWithCamera || (trip.drive.nextCurve == nil && trip.drive.cameraRunning))
                    && !trip.drive.isPaused ? driveSurface : nil,
                live: trip.drive.cameraRunning
            )
        }
    }

    private var controls: some View {
        RydarGlassGroup(spacing: 12) {
            VStack(spacing: 12) {
                Button {
                    trip.setPaused(!trip.drive.isPaused)
                } label: {
                    Label(LocalizedStringKey(trip.drive.isPaused ? "Resume" : "Pause"),
                          systemImage: trip.drive.isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .rydarProminentAction()
                .accessibilityHint(LocalizedStringKey(
                    trip.drive.isPaused ? "Warnings start again." : "Stops warnings until you resume."))
                .accessibilityIdentifier("pauseTrip")
                if trip.drive.isPaused {
                    Button(action: onFinish) {
                        Text("I'm parked · end trip")
                            .frame(maxWidth: .infinity)
                    }
                    .rydarGlassAction()
                    .accessibilityIdentifier("endTrip")
                }
            }
        }
    }
}
