# WS16: platform, power, audio, passengers (issue #17: E5, E6, F1, F2, C1, C2, G4)

Branch `conrad/ws16-platform-power`, based on `conrad/integration`. Nothing here was run on a device. Everything marked "verified" was run on the Linux replay harness or the macOS CI simulator; see "Not verified".

## Safety rules and how they are held

No setting or power state in this branch can raise a suggested speed, delay a warning or silence one the base engine would give. Concretely:

- `TripMatcher` (the warning decision) is not changed. `PowerPlan`, `IdleTripMonitor`, `HUDThrottle` and the motion rate are never read by it.
- **Replay proof.** `tools/replay` was built from `origin/conrad/integration` and from this branch. `replay gpx` on the fixtures gives byte-identical output, and `replay synth` (300 seeded drives, 4 speeds, GPS jitter 3 m, 61,071 fixes) gives identical output apart from the wall-clock field.
- The only way a warning is withheld is the new passenger choice, which is an explicit per-trip choice (F1 below) and is the one deliberate exception.
- GPS accuracy, `distanceFilter` and `pausesLocationUpdatesAutomatically` are unchanged and still asserted by the existing `testNothingIsPreselectedAndLocationDoesNotPause`.

## E5 Battery and thermal: done (partial where stated)

What changed (`PowerPolicy.swift`, `PowerMonitor.swift`, hooks in `TripEngine.swift`, `LiveTrip.swift`, `TripStatusNotices.swift`):

- **Idle trip.** After 10 minutes with a still, precise fix (and no drift over 40 m) the trip enters a power-saving state: the screen may sleep (the idle-timer lock is released), the motion sensor stops and the camera pauses. Location, matching and speech keep running at full rate, so the first fix after pulling away is handled exactly as before. After 30 minutes the drive screen also asks "This trip has been parked for 30 minutes. Warnings are still on." with an End trip button. The first fix that shows movement puts everything back. Creeping traffic (0.5 m/s or faster) resets the timer.
- **Decision: the trip is never paused or ended automatically.** Pausing stops location, so the first warning after pull-away would be delayed, and a driver who forgot to resume would get no warnings. That would break the safety rule. The trade-off is that GPS keeps draining battery in a forgotten trip; the screen, camera and motion sensor (the larger drains) are off, and the 30 minute prompt asks. A local notification was not added because it needs a new permission.
- **Motion rate 100 Hz to 50 Hz** (`MotionSampling`). The braking window is still 0.1 s (10 samples became 5). Test: a seeded property test that subsamples 2,000 random braking signals gives the same decision as the 100 Hz mean away from the threshold.
- **GPS filter: deliberately unchanged.** A distance filter would make stationary fixes stop arriving and trip the existing 15 s "No GPS signal. Warnings paused." watchdog in `LiveTripSession`, and any lower accuracy delays the first fix after pull-away. No setting was found that saves power without touching warnings, so none was changed.
- **Thermal serious/critical and Low Power Mode.** Camera check stops (the existing thermal guard in `DashCamera` already did this for heat; Low Power Mode is new) and the drive screen says "Camera check paused because the phone is hot / Low Power Mode is on. Curve warnings stay on." With the camera off the engine uses road records, the same state as a trip started with the camera check off. Routine drive-screen and Live Activity redraws are limited to once per 2 s (1 s at thermal "fair"); a warning, a curve change or a status change is never held back (property test, seeded).
- **Low battery warning: not built.** Not asked for in the test plan and it needs a policy decision on thresholds.
- **CPU per fix.** On the Linux harness the whole replay (matching, SQLite and compact stores, both runs) costs about 300 microseconds per fix for both builds (base 322, branch 301; noise). `PlatformPerformanceTests` prints `RYDAR-PERF` lines for the macOS CI (engine CPU per fix, power-policy CPU per fix, plus an `XCTCPUMetric` measure); the workflow prints them in the "Platform CPU lines" step. The macOS numbers are in the CI log, not in this document.

Tests: `PowerPolicyTests` (15, also run on Linux), `PlatformPerformanceTests`.

Limits: battery savings were not measured on a device. The idle saver's screen sleep depends on the user's Auto-Lock setting. Camera restart after a long stop takes a moment, so camera-based surface evidence is missing for the first seconds after pull-away; the engine then uses road records, which is the same as camera-off.

## E6 Audio edge cases: done

`AlertAudio.swift`, `SpeechPrompt.swift`:

- A fake-able `AudioSessionControlling` abstraction (the system implementation just forwards to `AVAudioSession`).
- Observers for `interruptionNotification` and `routeChangeNotification` while a trip holds the session. After an interruption ends, or a route change (headphones unplugged, car or Bluetooth connected or lost), the session is re-activated with the idle options. An alert cut off by an interruption, or a route with no usable output, triggers the fallback.
- Activation retries 3 times (0.4 s, 0.8 s). If it still fails, the spoken alert is no longer dropped silently: a third vibration plays and a banner shows the warning words on the drive screen for 12 s (`rydarAudioUnavailable` notification to `LiveTripSession` to `TripStatusNotices`). On the audio-only teen screen only the vibration applies; there is no screen.
- Volume: at the start of a trip a banner says the volume is low (below 15 percent) when the output is the speaker or headphones, not a car or Bluetooth route.
- Ducking is unchanged. Tests assert the category, mode, `[.duckOthers, .interruptSpokenAudioAndMixWithOthers]` while speaking and `[.mixWithOthers]` between alerts, and `notifyOthersOnDeactivation` on release.

Tests: `AlertAudioTests` (fake session, scripted failures, notification parsing, recovery matrix, SpeechPrompt fallback).

Limits: no phone call, Siri or Bluetooth switch was run on a device. A speech utterance that the system itself resumes after an interruption is not suppressed, so a late alert is possible after a long call. The app cannot raise the phone's volume.

## F1 Passenger choice: done

`PassengerMode.swift`, `DriverMode.passenger`, driver gate, `TripEngine`, `LiveTrip`, `DriveScreen`:

- The gate has a separate "Not driving" section with "I'm a passenger", and a note: "Choose Driver if you are driving. Passenger view never speaks or vibrates." The button reads "Start passenger view" when it is chosen. Nothing is selected when the gate opens, so Start is disabled until the person chooses. The choice is per trip: it is not stored (`DriverGateRules.defaultSelection` is nil, no `AppStorage` key), so the next trip asks again. Driver and Teen driver are unchanged.
- A passenger trip: no speech, no tap or vibration, no audio session, no camera, no upload (`driveGate` all false), no live activity, no pass log rows or timing memory, no tire-mileage counting, no personalization, no study. The drive screen is a quiet "Passenger view" showing the next curve and advisory sentence.
- Old stored `passenger` trips still read as driver trips (`fromStored` unchanged).

Tests: `PassengerTests` (9, also run on Linux): gate for random inputs, driver and teen gates unchanged, the same drive as driver speaks and logs while as passenger it neither speaks nor logs, passenger still shows the same advisory text and distances.

Limits: nothing stops a driver from choosing passenger by mistake; the wording and the explicit choice are the mitigation. There is no automotive-motion check.

## F2 Mounting: done

`MountCheck.swift`: pure assessment of a gravity vector (flat, upright portrait, upside down, landscape either way, rotated, camera too high or low, unknown), a low-pass smoother, a 10 Hz CoreMotion reader that runs only while the guide is open, and a one-screen guide opened from Home ("Check the mount"). It says the camera surface check needs an upright, forward-facing portrait mount and that curve warnings work in any position. Reading motion uses the existing motion permission string (`NSMotionUsageDescription`); that string talks about braking during a trip, and was not changed because the brief limits Info.plist changes.

Tests: `MountCheckTests` with synthetic vectors, including a seeded property test that "ready" always means upright, in range and within 20 degrees of roll.

Limits: no live preview or crop guide (that needs the camera and a design decision). Thresholds (camera within 10 degrees up to 25 degrees down, 20 degrees of roll) are reasoned, not tested on real mounts.

## C1 CarPlay and C2 Android Auto: won't do

Decision from Arav (2026-11-29): RydAR is iOS-only and low-distraction by design, built to work voice-only in the background, so there is no CarPlay or Android Auto work. The scaffold, the CarPlay and Android documents and the CarPlay-specific names were removed. Ordinary iOS audio handling stays: Bluetooth and car-speaker routes through the phone's normal audio, interruptions, route changes and ducking (E6).

## G4 Field validation: done

`SignLog.swift`, Settings > Field validation > "Log a posted advisory sign". Stores latitude, longitude, true heading (or magnetic), the plaque number (5 to 70 mph) and a note in one file in Application Support with file protection. A fix worse than 30 m is refused. "Export CSV" shares `rydar-signs.csv` through the share sheet only; nothing is uploaded, and "Reset all data" deletes the log. `photo_filename` holds `app-log-NNNN` row ids; no photo is taken or needed. `tools/advisory_validation/README.md` explains the workflow.

Tests: `SignLogTests` (format, escaping, validation, storage) and `tools/tests/test_sign_log_csv.py` (the header equals `template.csv`, the golden `example_app_export.csv` equals the literal the Swift test compares to, and it loads in `validate.py` with all rows usable). The Python test runs in the CI Python job.

Limits: a volunteer must stand at the sign; the heading is the phone's compass, which can be off by 10 to 20 degrees near metal. No photo evidence means no later re-reading of a sign.

## Merge notes (WS13, WS14 and the H and G2 work are in the base)

- **Localization.** Every new sentence is built with `String(localized:)` or a SwiftUI literal and has a Spanish entry in `Localizable.xcstrings` (60 new entries; `tools/i18n/check_catalog.py` reports 0 problems). The Spanish was written by an AI and needs a native reader, like the rest of the catalog.
- **WS14 warning styles.** `StyledPrompt` wraps `SpeechPrompt`, so the audio fallback in `SpeechPrompt` (extra vibration plus a banner with the words) applies when voice is among the channels; a "Screen only" or "Vibration only" style never activates the audio path for the alert. The audio banner (`TripStatusNotices`) is a separate, smaller banner from WS14's full-width alert banner and does not use its code.
- **WS14 DriveScreen rewrite.** My hooks were re-applied on the new layout: `TripStatusNotices` above the readout in portrait and landscape, passenger view reuses the same readout and drops the camera card.
- **Teen lock (H1).** Passenger view is offered only when the lock lets Driver be chosen (`choices.contains(.adult)`). Otherwise a locked teen phone could silence warnings by choosing passenger. If the lock is on and not unlocked for the trip, the gate offers Teen driver only, as before.
- **Teen uploads (H2).** `UploadConsent.mayUpload` is used for every trip; passenger additionally never uploads (`driveGate` all false).
- **tools/replay on the base branch did not build** after WS13 and WS14 merged (missing source links for `StudyBuild`, `TeenLock`, `UploadConsent`, `SpokenCopy`, `UnitDefaults`, `WarningStyle`, no `SHA256.hash`, `String(localized:)` or `UIDevice` on Linux). This branch adds those links and shims so `swift test --filter PlatformTests` runs on Linux again. If another branch fixes the same thing, keep either side.

- **WS15 notices.** WS15 added `DriveNotice` (GPS lost, leaving coverage). The platform-power-audio banner view is named `TripStatusNotices` to avoid the clash. WS15's notices already skip sound when `allowsInDriveSound` is false, so a passenger trip gets no spoken or haptic notice from them either.

## Not covered by UI tests

There is no XCUITest target in the project and adding one means editing the Xcode project and its signing-related build settings, which was out of bounds. Accessibility identifiers are present on the new controls (`checkMount`, `mountHeadline`, `signLog`, `logSign`, `exportSigns`, `audioBanner`, `powerNotice`, `endParkedTrip`, `passengerWarning`, `driver-passenger`) so a UI test can be added later. The view models and copy are unit-tested instead; the SwiftUI layout of the new screens was not looked at on a simulator.

## Changed existing test

`TripEngineTests.testNothingIsPreselectedAndLocationDoesNotPause` asserted a 0.01 s motion interval. It now asserts `MotionSampling.intervalSeconds` (0.02 s), which is the E5 change itself. Its GPS assertions are untouched.
