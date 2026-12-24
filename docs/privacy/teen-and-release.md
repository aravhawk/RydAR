# WS13: privacy, teen, release consistency

Gaps from issue #17: H2, E4, H3 (the three essentials, one commit each), then H1, H4, G2. Branch `conrad/ws13-privacy-release`. G4 belongs to another stream and is not touched.

Verification: the only Swift compile and test run is the temporary macOS CI (`.github/workflows/conrad-temp-macos.yml`). This machine is Linux with no Swift toolchain. Web and script tests were run locally and in CI. Nothing here was run on a physical iPhone.

## H2: teen trips never upload; sharing opt-in and unticked

**What changed**
- `ios/RydAR/UploadConsent.swift` (new): one rule, `mayUpload(mode:optIn:)`, true only for a non-teen trip with sharing on.
- `driveGate` returns `allowsUpload: false` for `.under18`. `LiveTrip` re-checks the rule at three more points: when the trip starts, where passes are queued, and where the batch is flushed. Mid-trip toggles go through the same rule.
- Defaults flipped to `false` in onboarding (`shareCurves`), `ContentView`, `SettingsScreen`, and `DebriefScreen`. The onboarding toggle starts unticked and its text says so.
- **Migration decision:** installs from before this change had sharing on, often without a clear choice. On first launch of the new build `UploadConsent.migrate` sets sharing to off (before any trip or retry can run, so waiting batches are discarded by the existing "sharing is off" path) and raises a one-time alert, "Sharing is your choice", with "Keep sharing off" and "Turn sharing on". Either answer ends the prompt. An old install that already had sharing off is not asked. A new install is not asked. The prompt does not return after an answer.
- The debrief says "Teen trips are never shared." for a teen trip.
- Copy: README, SECURITY.md, docs/app-store-copy.md (generated), `web/content/pages.ts`, `web/content/app-store.ts`, built pages regenerated, `PrivacyInfo.xcprivacy` comment (declarations unchanged: still precise location, device ID, other usage data, none linked, none tracking).

**Tests**: `UploadConsentTests` (teen never uploads; 2,000 seeded random gate inputs; migration for old-on, old-off, new install, declined, and re-run), `LiveTripTests.testUnder18CompletesAPassAndNeverSharesItEvenWhenSharingIsOn`, `TripEngineTests.testTeenSpeaksAndTapsWithoutACamera`. Two older tests asserted that teen trips uploaded; they now assert the opposite.

**Limits**: the one-time alert is not covered by a UI test (see below). A parent cannot read from the app whether sharing is on for their teen; that is by design.

## H2 update (2.0.1): the Help map curves step

The onboarding toggle is replaced by one dedicated screen, **Help map curves**, shown once after setup. It says what is sent (curve ID, direction, speed, hour of day, app version), what never is (name, route, GPS points; teen trips are never shared), and has two buttons of equal standing: **Share** (primary) and **Not now** (a labelled, 44 pt, full-contrast button). Nothing is pre-selected, there is no timer, and nothing is shared until the person taps Share. Either tap ends the step; the answer is not asked again. The one-time v1 re-consent prompt now uses the same screen and copy instead of an alert. The step is never shown while the teen lock is on, `UploadConsent.mayUpload` still gates every upload and still returns false for teen trips whatever the answer, and the Settings toggle still withdraws consent at any time. Existing 2.0.0 installs are not asked again.

**Historical v2 privacy label**: unchanged at that time. Sharing already existed. The data types (Precise Location, Device ID, Other Usage Data), their purposes, "not linked" and "no tracking" are the same, and `PrivacyInfo.xcprivacy` declarations are untouched (only a comment changed).

**Tests**: `UploadConsentTests` (Share records consent, Not now leaves it off, either answer ends the step, same step for the upgrade prompt, teen lock never asks), `HelpMapCurvesUITests`.

**V3 candidate privacy label update**: optional support email may contain a mapped curve ID with the identifiable sender address. Disclose Precise Location as linked to the user (app functionality and analytics), Email Address and Customer Support as linked (app functionality), and Device ID and Other Usage Data as unlinked with existing purposes. All remain non-tracking. Optional pass counters remain separate from identifying support correspondence. Confirm the live App Store privacy answers before submission.

## E4: one launch state (Arkansas only)

**Decision**: the launch is **Arkansas only**. No state-pack host exists, so nationwide would show a download button that cannot work. `MultiStateFlag.defaultEnabled` is `false` (it was `true`, against the README).

**What changed**
- Flag default off; `CoverageCopy` outside text is "Outside Arkansas" and the Home line now says "RydAR only has curve data for Arkansas right now. No warnings will play here." (the old line promised "coming soon"). The flag-on text also says no warnings will play.
- `Info.plist` `NSLocationWhenInUseUsageDescription` now says it checks you are "on roads it has curve data for (Arkansas today)".
- Settings hides the Road data download section unless the flag is on and either a manifest URL is configured or a pack is installed (`RoadDataVisibility`).
- `web/content/app.ts` `appCoverage.nationwide` stays `false` and now agrees with the build; the iPhone app page intro no longer says "growing to every state".
- README says "Launch coverage: Arkansas only."; docs/NATIONWIDE.md and docs/CONRAD_RESULTS.md corrected.
- **Consistency check**: `node tools/check-launch-state.ts` reads the Swift flag, the pack host constant, the README line, the Info.plist purpose string, `app.ts`, the built iPhone app page, and the App Store copy, and fails on any disagreement. `web/test/launch-state.test.ts` runs it and proves it fails when each source is changed. It runs in CI inside `pnpm test` (the Web job). `LaunchStateTests` pins the same facts on the Swift side.

**Limits**: flipping to nationwide is a five-place change (docs/NATIONWIDE.md lists it); the check fails until all agree. A real pack download was never tested.

## H3: Study mode hidden in every normal build

**What changed**
- `StudyBuild.isAvailable` is true only under the Swift flag `STUDY_ENABLED`. `StudySettings.isActive` requires it. Settings shows the Research section only when it is true. `TripEngine.bundled()` does not open the study store without it. No project setting, scheme, or signing setting changed: a study build passes `OTHER_SWIFT_FLAGS='-DSTUDY_ENABLED'` on the command line (docs/STUDY_PROTOCOL.md).
- `tools/check-launch-state.ts` also fails if `STUDY_ENABLED` appears in the project file, the scheme, or Info.plist, or if the Settings gate or the `isActive` requirement is removed.

**Tests**: `StudyTests.testADefaultBuildHasNoStudyAndNothingCanTurnItOn`; `testAnUnavailableStudyNeverMutesOrLogsATrip` runs every assignment mode for adult and teen trips with consent stored and shows warnings play unchanged and nothing is logged, then shows the same trip does mute in a study build. Existing study tests construct `StudySettings(..., available: true)` explicitly so they still exercise the study code.

**Limits**: the study types still compile into every build (only the entry points are gated), so the binary contains the code but nothing can reach it.

## H1: parent features for Teen mode

See docs/PARENT_FEATURES.md. Parent passcode lock (local, optional), a teen-shared weekly summary of counts, and teen trips never upload. No location history, no live tracking, no remote visibility, no account. Code: `TeenLock.swift`, `TeenModeScreen.swift`, `PassLog.teenWeek`. Tests: `TeenLockTests` (seeded property test that Teen mode is always offered; lockout; hash not stored in clear; weekly counts exclude adult and old trips and contain no curve ids), `PrivacyCopyTests`.

**Limits**: speed bump only (deleting the app removes it); not UI-tested; Screen Time deletion restriction not verified on a device.

## H4: deletion clarity

In-app **Privacy and your data** screen (offline), a longer "Reset all data" confirmation, and the web privacy page's "Your choices" now say what Reset all data removes, that already-shared passes are anonymous counters that cannot be deleted per person, and that signing-key records on the server are deleted after 180 days without use. Pinned by `PrivacyCopyTests` and `web/test/privacy-copy.test.ts`. Review Notes sentences are in docs/app-store-copy.md.

## G2: data freshness and reports

See docs/DATA_UPDATES.md. Settings, About shows the Arkansas data date ("built into RydAR on Nov 28, 2026. The source's own date was not recorded." because the build never recorded an extract date) and each installed pack's `sourceExtractDate`. A footer and site copy say roads are a snapshot with no construction or closure data. "Road reports" saves a wrong or missing curve report on the phone (curve id optional, kind, note up to 280 characters, the day) and offers an email to `CurveReportMail.recipient` and the share sheet; nothing is uploaded by the app. Reset all data deletes the reports. Tests: `RoadReportTests`.

**Historical v2 note:** The original `CurveReportMail.recipient` was `road-reports@rydar.org`, an unprovisioned placeholder. The v3 candidate uses the unified `support@rydar.org` address; verify delivery and reply before release. The Share button works without a fixed inbox.

## App Store compliance

docs/maintainers/app-store-checklist.md maps each guideline from the issue (1.4.5, 1.4.4, 5.1.1, 5.1.4, 5.1.5, 2.5.4, 2.3.8) to code, test, and copy, and holds draft Review Notes sentences.

## Accessibility and UI tests

There is no UI test target in the project, and adding one means project and scheme changes plus CI work that I did not do. New screens carry accessibility identifiers and combine rows for VoiceOver (`RoadReportsScreen`), but nothing here was run with VoiceOver or XCUITest. What is covered: logic and copy in unit tests. What is not: sheet layout, keyboard behavior, VoiceOver order, the one-time re-consent alert, and the passcode sheets.

## Privacy review

Nothing new is uploaded. New on-device data: the sharing consent version and pending flag, the parent-lock hash and counters (UserDefaults), and road reports (a JSON file in Application Support, excluded from backup, protected until first unlock). No new permissions or Info.plist usage strings besides the reworded location string.
