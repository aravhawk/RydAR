# App Store review checklist

## Build 7 submission taps

1. Verify **GO with caveats** and the exact archive SHA on [RydAR#41](https://github.com/aravhawk/RydAR/pull/41), then follow the [release runbook](release-runbook-v2.md#3-sign-and-submit-arav-only) to fetch and verify the offline bundle and archive **2.0.0 / 7**. Do not select build 6. Review the [readiness caveats](release-readiness-v2.md#gono-go-conditions): intermittent SE iOS 17.0 setup, passing Pro Max iOS 17.5 setup, no exact iOS 17.0 oldest-drive pass, simulator-only memory evidence, and source provenance only for the data license.
2. Regenerate [all eight screenshots](app-store-screenshots/README.md) on the nationwide build. Use the hosted screens tour as a starting point and get a native review of the Spanish strings and images.
3. In App Store Connect, select build 7, paste the [listing and review notes](release-copy-v2.md), confirm privacy answers and review contact, and attach the locale screenshots. Do not submit until the release owner has verified the live privacy policy and cleared the open release gates.

Maps each guideline the issue #17 audit found relevant (source: Apple's App Review Guidelines, last updated October 16, 2026, which has no dedicated distracted-driving rule) to the code, test, and copy that satisfy it. "Unverified" marks what only a lawyer, Apple, or a device can confirm.

| Guideline | What it asks | What RydAR does | Code | Test | Copy |
|---|---|---|---|---|---|
| **1.4.5** Physical harm | Do not urge use of the device in a way that risks harm | "Eyes on the road" onboarding, set-up-while-parked copy, Teen mode has no screen to look at. **Study mode, which could mute warnings, is compiled out of every normal build.** | `OnboardingScreen.swift`, `StudyBuild.swift`, `StudyModel.swift` (`isActive` needs `available`), `SettingsScreen.swift` (Research section gated) | `StudyTests.testADefaultBuildHasNoStudyAndNothingCanTurnItOn`, `testAnUnavailableStudyNeverMutesOrLogsATrip`, `web/test/launch-state.test.mjs` (gate cannot be switched on in the project) | docs/STUDY_PROTOCOL.md "Build gate" |
| **1.4.4** Reckless behavior | Never encourage excessive speed | Suggested speeds are labeled "not a posted limit". The review screen shows how far over the suggested speed a pass was; keep it from reading as a target or score. | `Screening.swift`, `DebriefScreen.swift` | existing `ScreeningTests` | docs/app-store-copy.md "A GUIDE, NOT A POSTED LIMIT" |
| **5.1.1(i)** Privacy policy | Link to a policy in the app and in App Store Connect | In-app link in onboarding, Settings, and the Privacy screen | `RydarLinks.privacyPolicy`, `PrivacyScreen.swift` | `PrivacyCopyTests` | web/content/pages.mjs privacy page; `web/test/privacy-copy.test.mjs` |
| **5.1.1(ii)** Consent, withdrawal, purpose strings | Ask permission even for data you consider anonymous; make withdrawing easy; purpose strings describe the real use | Sharing is **opt-in and starts off**: onboarding toggle is unticked, defaults are false, an install from before the rule is turned off and asked once. Withdraw in Settings at any time (this also deletes waiting batches and the key). Location purpose string states what the app does and where it works. | `UploadConsent.swift`, `OnboardingScreen.swift`, `ContentView.swift` (one-time prompt), `Info.plist` | `UploadConsentTests` (migration, defaults), `LaunchStateTests.testLocationPurposeStringMatchesTheLaunchState`, `tools/check-launch-state.mjs` | Info.plist `NSLocationWhenInUseUsageDescription`, `NSMotionUsageDescription`, `NSCameraUsageDescription` |
| **5.1.1(iii)** Data minimization | Collect only what is needed | A pass is a curve id, direction, speed, hour, app version. No route, no coordinates, no times. | `AnonymousPass.swift` | `AnonymousPassTests` | privacy page "What the app sends" |
| **5.1.1(v)** Account deletion | Apps with accounts must offer deletion | RydAR has no accounts. Reset all data deletes everything on the phone; what the server holds cannot be tied to a person and the app says so. | `SettingsScreen.deleteEverything`, `PrivacyScreen.swift` | `PrivacyCopyTests`, `web/test/privacy-copy.test.mjs` | Privacy screen, privacy page "Your choices" |
| **5.1.4** Kids | Collecting or transmitting location from a minor needs a policy and compliance with children's privacy law | **Teen trips never upload**, enforced in three places: the drive gate, the queueing site, and the flush. Minors' data stays on the phone. A parent lock, if used, stores nothing but a passcode hash on the phone. Whether a self-declared "under 18" choice triggers COPPA or GDPR-K duties is **unverified and not legal advice**. | `TripEngine.driveGate`, `UploadConsent.mayUpload`, `LiveTrip.swift`, `TeenLock.swift` | `UploadConsentTests.testGateNeverAllowsTeenUploadForSeededRandomInputs`, `LiveTripTests.testUnder18CompletesAPassAndNeverSharesItEvenWhenSharingIsOn`, `TeenLockTests` | privacy page "Children and teens", docs/PARENT_FEATURES.md |
| **5.1.5** Location services | Use location only when relevant; explain purpose | When In Use only, never Always, with the background-location indicator on during a trip. Purpose strings explain the real behavior (US roads). | `TripEngine.swift`, `Info.plist` | `LaunchStateTests` | Info.plist |
| **2.5.4** Background services | Background modes only for their purpose | `location` and `audio` only. Audio holds the session for spoken warnings. | `Info.plist` `UIBackgroundModes`, `SpeechPrompt.swift` | none (needs a device) | **Review Notes sentence below** |
| **2.3.8** "For Kids" terms | Reserved for the Kids Category | Copy says "teen driver", never "kids" or "children". | docs/app-store-copy.md | none | store copy |
| **2.3.1 / 2.3.7** Accurate metadata | The listing must match the app | The listing says the app warns on covered roads across the United States; the flag, README, purpose string, and site agree and a script fails the build when they do not. | `MultiStateFlag.defaultEnabled`, `StatePackManager.defaultManifestURL` | `LaunchStateTests`, `web/test/launch-state.test.mjs` | docs/app-store-copy.md, web/content/app.mjs |

## Sentences for App Review Notes

- **Background modes:** "RydAR uses the location background mode so curve warnings keep working while the driver has Maps open, with the location indicator showing, and the audio background mode to speak a short warning over music or navigation. Both run only during a trip the driver starts."
- **Teen mode and privacy:** "Teen driver mode never uploads anything. Sharing anonymous curve data is off until the user turns it on and never applies to teen trips. There are no accounts. Reset all data deletes everything on the phone."
- **Research feature:** "No study or research feature is present in this build."
- **Coverage:** "This version bundles road-curve data for all 50 states and DC. Outside covered areas, the Home screen shows 'Outside coverage' and no warnings play."
- **Server data (deletion):** "The server holds anonymous counters and a hash of an App Attest key, deleted after 180 days without use. Neither is tied to a person, so per-person deletion is not possible; the privacy policy says so."

## Not verified

- Anything on a device or TestFlight.
- Legal duties under children's privacy law; ask a lawyer before launch.
- Whether App Review reads "teen driver mode" as targeting minors.
