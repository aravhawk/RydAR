import SwiftUI

/// The one screen that asks about sharing anonymous curve data. A new install sees it right after
/// setup, and an upgraded v1 install sees it once. Nothing is shared until the person taps Share.
/// Share and Not now are both real buttons: no pre-selection, no timer, no hidden exit.
struct HelpMapCurvesScreen: View {
    var onAnswer: (_ share: Bool) -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 48

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "map.fill")
                    .font(.system(size: iconSize))
                    .foregroundStyle(RydarTheme.accent)
                    .accessibilityHidden(true)
                Text("Help map curves")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("helpMapCurvesTitle")
                Text("After an adult trip, RydAR can send a small anonymous note about the curves you drove. It helps map the curves that surprise drivers.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 16) {
                    OnboardingRow(symbol: "paperplane.fill",
                                  title: "What is sent",
                                  detail: "The curve ID, the direction, your speed, the hour of day, and the app version.")
                    OnboardingRow(symbol: "eye.slash.fill",
                                  title: "Never sent",
                                  detail: "Your name, your route, or GPS points. Trips in Teen driver mode are never shared.")
                    OnboardingRow(symbol: "hand.raised.fill",
                                  title: "Your choice",
                                  detail: "Nothing is shared unless you tap Share. You can turn it off anytime in Settings.")
                }
                Link("Privacy policy", destination: RydarLinks.privacyPolicy)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RydarTheme.accentText)
                    .frame(minHeight: 44, alignment: .leading)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(RydarTheme.background.ignoresSafeArea())
        .rydarBottomBar {
            VStack(spacing: 4) {
                Button {
                    onAnswer(true)
                } label: {
                    Text("Share")
                        .frame(maxWidth: .infinity)
                }
                .rydarProminentAction()
                .accessibilityLabel(Text("Share anonymous curve data"))
                .accessibilityHint(Text("Turns sharing on. You can turn it off anytime in Settings."))
                .accessibilityIdentifier("helpMapCurvesShare")

                Button {
                    onAnswer(false)
                } label: {
                    Text("Not now")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Not now, keep sharing off"))
                .accessibilityHint(Text("Leaves sharing off. You can turn it on later in Settings."))
                .accessibilityIdentifier("helpMapCurvesNotNow")
            }
        }
    }
}
