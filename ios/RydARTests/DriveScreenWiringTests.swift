import SwiftUI
import UIKit
import XCTest
@testable import RydAR

private final class BannerSpy: PromptPlaying {
    var taps = 0
    var spoken: [String] = []
    func speakWarning(_ line: String) throws { spoken.append(line) }
    func playCurveTap() { taps += 1 }
}

@MainActor
final class DriveScreenWiringTests: XCTestCase {
    func testAWarningFromTheStyledPromptReachesTheBridgeForTheBanner() {
        let bridge = TripScreenBridge()
        let spy = BannerSpy()
        let prompt = StyledPrompt(
            inner: spy,
            style: { .visualOnly },
            environment: { WarningEnvironment(screenVisible: true, hapticAvailable: true) }
        )
        prompt.playCurveTap()
        try? prompt.speakWarning("Slow to 25 mph for the curve ahead.")
        XCTAssertEqual(bridge.alert?.line, "Slow to 25 mph for the curve ahead.")
        XCTAssertEqual(bridge.alert?.delivery, WarningDelivery(speech: false, haptic: false, banner: true))
        XCTAssertEqual(spy.taps, 0)
        XCTAssertTrue(spy.spoken.isEmpty)
    }

    func testGPSRecoveryDismissesOnlyTheLostSignalBanner() throws {
        let bridge = TripScreenBridge()
        let prompt = StyledPrompt(
            inner: BannerSpy(), style: { .visualOnly },
            environment: { WarningEnvironment(screenVisible: true, hapticAvailable: true) }
        )
        bridge.drive.warningAvailability = .gpsLost
        try prompt.speakWarning(XCTUnwrap(DriveNotice.gpsLost.spokenLine))
        XCTAssertTrue(bridge.alert?.delivery.banner == true)
        bridge.drive.warningAvailability = .on
        XCTAssertNil(bridge.alert)

        bridge.drive.warningAvailability = .gpsLost
        try prompt.speakWarning("Slow to 25 mph for the curve ahead.")
        bridge.drive.warningAvailability = .on
        XCTAssertEqual(bridge.alert?.line, "Slow to 25 mph for the curve ahead.")
    }

    func testStartingATeenTripMarksThereIsNoScreenForTheBanner() {
        let bridge = TripScreenBridge()
        bridge.start(mode: .under18, uploadOptIn: false)
        XCTAssertTrue(WarningAlertRelay.shared.audioOnlyTrip)
        bridge.start(mode: .adult, uploadOptIn: false)
        XCTAssertFalse(WarningAlertRelay.shared.audioOnlyTrip)
        XCTAssertNil(bridge.alert)
    }

    func testTheDriveScreenLaysOutInPortraitLandscapeAndAtTheLargestTextSize() {
        let bridge = TripScreenBridge()
        bridge.start(mode: .adult, uploadOptIn: false)
        let curve = PreviewCurves.samples[0]
        bridge.drive.nextCurve = curve
        bridge.drive.distanceMeters = 300
        bridge.drive.gpsStatus = "GPS ready"
        bridge.drive.screeningRange = screeningRange(radiusFeet: curve.radiusFeet, surface: curve.surface)
        bridge.drive.advisoryNotice = "Suggested speed: 20 mph"
        bridge.alert = WarningAlert(line: "Slow to 20 mph for the curve ahead.",
                                    delivery: WarningDelivery(speech: true, haptic: true, banner: true))
        let layouts: [(CGSize, Bool)] = [(CGSize(width: 390, height: 844), false), (CGSize(width: 844, height: 390), true)]
        for (size, compact) in layouts {
            for typeSize in [DynamicTypeSize.large, DynamicTypeSize.accessibility3] {
                let root = NavigationStack { DriveScreen(trip: bridge, onFinish: {}) }
                    .environment(\.dynamicTypeSize, typeSize)
                let host = UIHostingController(rootView: root)
                let window = UIWindow(frame: CGRect(origin: .zero, size: size))
                window.rootViewController = host
                window.makeKeyAndVisible()
                host.traitOverrides.verticalSizeClass = compact ? .compact : .regular
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
                XCTAssertEqual(host.view.bounds.size, size)
            }
        }
    }
}
