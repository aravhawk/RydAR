# What RydAR does when conditions are not ideal

For drivers, testers and contributors. Each row says what the code does, where, and what evidence exists. "Simulator" and "Linux replay" mean the behavior was exercised without a phone on a road. Nothing on this page was measured on a physical iPhone while driving.

Checked against candidate `1b83d0c` (v3, not released) and `main` `82205d4` (the 2.0.1 engine). The engine and alert path are identical in both ([parity](maintainers/docs-verification-1b83d0c.md)).

RydAR is a driving aid. When it is silent, that is not a sign the road ahead is easy.

## GPS and signal

| Condition | What RydAR does | Code | Evidence |
|---|---|---|---|
| No GPS fix, or fixes too poor | A fix counts as good only when horizontal accuracy is 30 m or better, speed and course are valid, and the fix is at most 3 s old. Without a good fix for **6 s**, RydAR says "GPS signal lost. Curve warnings are paused." It says nothing when the signal returns; the screen shows "GPS restored" after **3 s** of steady good fixes. | `gpsIsGood` in `TripEngine.swift`, `DriveNoticeMachine` in `DriveNotices.swift` | Unit and simulator tests; simulated tunnel loss and recovery passed ([iOS system behavior](results/ios-system-behavior.md)). No real dead zone tested. |
| Stale fix | Older than 3 s is not used for a warning. | `DriveRules.gpsMaxAgeSeconds` | Unit tests |
| Tunnel, rural area, airplane mode | Warnings need no network. The curve file is on the phone. GPS still has to work; a tunnel usually blocks it, so warnings pause as above. | `BundledCurveStore`, `OfflineUSFlag` | Simulator offline test (network still up for the harness); Linux replay. No airplane-mode drive on a phone is recorded. |
| Driver-mode map with no network | The map is Apple MapKit and may show no tiles. Warnings do not depend on it. | `DriveGlanceMap` in `ScreenComponents.swift` | Not tested offline |
| Precise Location off | Home blocks Start trip: "Trips need Precise Location to match the curve you're approaching." | `TripReadiness.swift` | Unit test through the readiness check; simulator cannot switch Precise Location |
| Location denied | Home blocks Start trip and offers Settings. | `TripReadiness.swift` | Simulator UI test passed |
| Location revoked mid-trip | iOS may end the app. After that, Home blocks a new trip. | | Simulator only; not evidence that an in-flight trip survives |

## The phone

| Condition | What RydAR does | Code | Evidence |
|---|---|---|---|
| App in the background, screen locked | Trips keep receiving location and can speak, using the location and audio background modes, with the location indicator showing. | `allowsBackgroundLocationUpdates`, `UIBackgroundModes` in `Info.plist` | Simulator: 13 GPX routes delivered fixes while backgrounded; one teen case was flaky. No locked-phone drive recorded. |
| App force-quit or killed by iOS | The trip ends. RydAR does not relaunch itself or resume the trip. Start a new trip. | No relaunch code in the app | Code reading |
| Low Power Mode or hot phone | The camera check turns off and the screen redraws at most every 2 s. Warnings are not delayed, dropped or softened. | `PowerPolicy.swift` | Unit tests with injected notifications |
| Low battery | No battery-level check exists. | | Code search |
| Low media volume (v3 candidate) | On Home, if the output is the iPhone speaker or wired headphones and media volume is below 0.15, a note says spoken warnings may be hard to hear. Car, Bluetooth and AirPlay routes show nothing because RydAR cannot read their volume. | `ReadyVolume.swift` | Hosted iOS unit tests passed at `1b83d0c`; not listened to in a car |
| Music, calls, Siri, navigation apps | Warnings duck other audio and interrupt spoken audio such as podcasts (`SpeechPrompt.options`). Real interruptions have not been tested on hardware. | `AlertAudio.swift` | Simulator audio tests ([iOS system behavior](results/ios-system-behavior.md)) |
| Older iPhones | Deployment target iOS 17.0. | `IPHONEOS_DEPLOYMENT_TARGET` | iPhone SE (3rd generation) simulator on iOS 17.5 passed a smoke trip; the full SE UI suite did not pass. No older physical iPhone measured. |

## The road and the data

| Condition | What RydAR does | Code | Evidence |
|---|---|---|---|
| Outside coverage | Home blocks Start trip; during a trip RydAR says "Leaving road data coverage. Curve warnings are paused." | `DriveNotices.swift`, `AppCoverage` | Simulator offline test |
| Road with no curve record | Silent. RydAR cannot tell a gentle road from missing data. | | By design |
| Private roads, ramps, closed loops, radius under 50 ft (tight hairpins) | Never warned (`canWarn`). | `TripEngine.swift` | Unit tests |
| Intersections and junctions | When two high-confidence matches on different roads are within 30 m of each other, the engine does not lock onto either and stays silent for that stretch. | `TripMatcher`, `junctionGapMeters` | Linux replay and fault reports ([fault coverage misses](results/fault-coverage-misses.md)) |
| Overlapping or back-to-back curves | Close bends on one road are grouped into one cue ("Curves ahead for the next 550 feet, keep it under 17 mph."). A bend can stay silent if the bend before it already slowed you, or if it is hidden behind the previous bend until too close to warn. | `CurveAlerts.stretch` | [Grouped overlap](results/grouped-advisory-overlap.md), [two quiet bends at 56 mph](results/v3-quiet-bends-56mph.md) |
| Road changed since the data was built | RydAR does not know. Construction, closures, detours and realignments are not in the data. | | [Road data updates](DATA_UPDATES.md) |
| Missing or unreadable `us.rydu` in a build | The app falls back to the Arkansas store and does not open with no data. Outside Arkansas it then has no coverage. | `BundledCurveStore.open` | Code reading ([offline US](OFFLINE_US.md)) |
| Wet, gravel, snow | Unpaved records use lower friction. The optional camera can only lower the surface (paved to unpaved), never raise it. The wet switch can only lower advice. | `Screening.swift`, `SurfaceFusion.swift` | Unit tests, camera model evaluation ([dash model](results/dash-model.md)) |

## Speed and units

| Condition | What RydAR does |
|---|---|
| Speedometer differs from GPS | RydAR uses the phone's GPS speed, minus up to 0.5 m/s of its reported uncertainty, to decide whether to speak. It never reads the car. Your speedometer may show a different number from the GPS speed. The spoken number is a suggested speed from the curve shape, not a limit. |
| Units | Settings, Use metric switches spoken and shown speeds to km/h and distances to meters. Simulator tests cover English mph and Spanish km/h. |
| Spanish | The app is in English and Spanish. The 52 new v3 strings were machine-drafted and then checked against the app's existing Spanish wording. That was not a native-speaker review, and one is still pending ([v3 Spanish review](maintainers/v3-spanish-review.md)). The Spanish accessibility readout has known mixed-language range copy ([iOS system behavior](results/ios-system-behavior.md)). |

## Accessibility

- The drive screen caps Dynamic Type at accessibility size 3 and posts VoiceOver announcements for warnings (`DriveScreen.swift`).
- The low-volume note is one combined VoiceOver element, and its icon is hidden from VoiceOver.
- Teen driver mode needs no screen: warnings are spoken, with two buzzes before each.
- Not tested: a full VoiceOver pass of the v3 screens on a device, Switch Control, or hearing-aid audio routes.

## Route import privacy (v3 candidate)

- An imported GPX file is copied into the app's Application Support folder, excluded from backups, and written with file protection until first unlock (`RouteLibrary.swift`).
- It is never uploaded. The brief and recap are computed on the phone.
- Swipe a saved route to delete it. Settings, Reset all data deletes every saved route.
- A GPX file in iCloud Drive that is not downloaded cannot be imported offline.
