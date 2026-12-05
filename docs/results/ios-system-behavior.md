# iOS system behavior

## WS23-B1: installed upgrade, setup, units and offline coverage

These are simulator tests, not signed iPhone installs or road tests. The commands are in the [Mac and iPhone checklist](../maintainers/mac-checklist.md#ws23-b1-installed-upgrade-and-setup).

| Item / test ID | Evidence |
| --- | --- |
| 8 — `V1SandboxSeedTests` → `InstalledUpgradeUITests` | Local iPhone 17 Pro/iOS 27.2: **1/1 v1 test and 1/1 v2 XCUITest passed**, installing v2 over v1 on the same simulator. The metric warning was “Slow to 17 km/h for the curve ahead.” The original one trip, one warned pass, and both timing-memory rows survived with identical values, as did the four checked preferences. V2 added one trip. CoreSimulator replaced the data directory UUID while preserving its contents; an initial snapshot assertion on the directory UUID was invalid. |
| 6 — `DriveUnitsUITests`, `LocalizationTests`, `UnitDefaultsTests`, Spanish Settings smoke | Local combined evidence: **22/22** (19 unit cases and Spanish Settings on the first run; both drive cases passed on `b1-rerun` at `6695408`). After relaunch, English requested 11 mph with feet/miles, and Spanish requested 17 kilómetros por hora with metric distance. The readouts included the corresponding speed range units. This does not measure synthesized audio. |
| 7 — `FirstLaunchUITests` and `SettingsResetAndTeenLockUITests` | Local **4/4** across `b1-first-launch` (3 first-launch cases) and `b1-rerun` (reset/teen lock). Settings reset preserved trips; the teen lock allowed a single Driver trip; a wrong passcode failed without deleting trips; the correct passcode deleted all trips. A cold launch without reset/seed arguments showed onboarding, required a new tire answer, and kept sharing off. The immediate action left Settings on screen in the first attempt. |
| 9 — `OfflineCoverageUITests` | Local `b1-rerun` **passed 1/1**: a real pack fetch failure left uncovered Oklahoma blocked, and a cold launch in bundled Arkansas requested the exact Old Wire warning while the pack URL remained unreachable. A cold launch gives Home a fresh parked fix. Simulator networking stays up for the test harness; this is not an Airplane Mode test. |
| 11 — `setup-smoke-*` (onboarding plus Spanish) | Local **2/2 on iPhone SE (3rd generation)** (`b1-matrix-se3`) and **2/2 on iPhone 18 Pro Max** (`b1-matrix-max`), both iOS 27.2. The hosted matrix runs an SE and a Pro Max on iOS 17, 18 and 26. It attempts 17.0 first and records any fallback to 17.5. The [earlier WS18 unit run](hosted-macos.md) measured all six sizes/OS combinations with iOS 17.5 as the oldest, not 17.0. |

The upgrade starts with an unsigned build of `241319b1bd458b48d069cef4b1838b73f6ea6f5f`: its iOS tree matches the Arkansas-only `origin/main` tree and declares version 1.0.0 build 5. There is no tag or signed archive proving the exact App Store binary. The test plays validated Old Wire fixes into the actual v1 engine, which writes trip, pass and timing-memory rows in v1's app container. The runner verifies the same simulator, the two installed bundle versions, preserved preferences and existing database rows with their original IDs, and a new v2 trip. The v2 version/build overrides (2.0.0/6) only apply to the test build. The live verification replays through simulator Core Location and observes the app's speech request; it does not check the delivered audio. Both stores use schema version 1, so preservation is the gate, not proof of a schema-version migration or rekeying all historical curve IDs.

The Spanish accessibility readout also exposed mixed-language range copy (“Rango sugerido 18 to 23 km/h”) and a doubled period after the advisory sentence. These are existing presentation defects, not changes to the warning numbers or speech request; no app source was changed by this suite.

Hosted upgrade [46595019974](https://github.com/aravhawk/RydAR/actions/runs/46595019974) **passed 1/1 v1 and 1/1 v2** on iPhone 17 Pro/iOS 26.5. The downloaded snapshots independently confirm preserved preferences and rows, and the new v2 trip on the same simulator. The earlier attempt [46591194126](https://github.com/aravhawk/RydAR/actions/runs/46591194126) stopped before installing v1: Xcode 26.6 required an explicit `CoreLocation` import, which the runner now adds only to the disposable v1 test file. The pinned v1 app code is unchanged.

The [first hosted readiness attempt](https://github.com/aravhawk/RydAR/actions/runs/46593906347/attempts/1) passed **22/22 units/Spanish** and **4/4 first-launch/reset/teen-lock** on iOS 26.5. Both sizes passed **2/2 per job** on each of iOS 18.6 and 26.5. The SE booted iOS 17.0, but the XCTest runner was killed before connecting. The large iPhone could not use 17.0 and fell back to 17.5; both accessibility queries timed out. The offline job did not reach the test because Xcode lost the simulator destination. Those three jobs were retried once; they did not provide a pass on the first attempt.

The offline retry reached the app but found the fresh Home screen still waiting for location permission; the pre-launch simulated grant was not in effect. The test now answers the permission prompt if Home asks, then checks the same offline behavior. See [clean-host rerun 46618075984](https://github.com/aravhawk/RydAR/actions/runs/46618075984). The [oldest-iOS smoke 46618076049](https://github.com/aravhawk/RydAR/actions/runs/46618076049) uses a fresh macOS 15 / Xcode 26.3 host and tests only launch, onboarding, Start Trip, and one Arkansas warning on 17.0 and 17.5. GitHub [retired its macOS 14 image](https://github.blog/changelog/2026-10-01-github-actions-macos-14-runner-image-retirement/) on November 2, 2026.

The [second readiness attempt](https://github.com/aravhawk/RydAR/actions/runs/46593906347/attempts/2) booted exact iOS 17.0 on both devices: the SE ran XCTest but failed to detect the location grant on onboarding and to verify the Spanish Settings title. The Pro Max runner exited with `Test crashed with signal kill before establishing connection`. Exact iOS 17.0 can run XCTest on the hosted SE; the onboarding/drive flow is not yet verified there.

The [clean hosted offline rerun](https://github.com/aravhawk/RydAR/actions/runs/46618075984) **passed 1/1** on iOS 26.5. The [oldest-iOS smoke](https://github.com/aravhawk/RydAR/actions/runs/46618076049/job/142540296962) **passed 1/1 on an iPhone SE (3rd generation) with iOS 17.5**, from first launch through a trip and the exact Old Wire warning. The [alternate exact-17.0 job](https://github.com/aravhawk/RydAR/actions/runs/46618076049/job/142540296431) failed before UI testing: Xcode 26.3 reported `Unable to connect to simulator` during runtime installation, exit 70. The three configurations above did not establish a passing iOS 17.0 flow. iOS 17.5 is the closest verified runtime.

The [full SE suite](https://github.com/aravhawk/RydAR/actions/runs/46658568045/attempts/1) at `0664715` ran **20 passed, 18 failed, 1 skipped** on iOS 17.5, excluding two jobs that failed to install the runtime (exit 70). Drives were **11/1/0**: the Haden trace stopped 19.44 m short after 215 fixes, outside the 15 m endpoint gate, and did not contain the 12 mph request. This does not confirm whether complete playback would request it. Flows were **9/7/1**, Study **0/2/0** and Screens-small **0/8/0**; those failures were XCTest accessibility snapshot timeouts. The [Screens-large retry](https://github.com/aravhawk/RydAR/actions/runs/46658568045/job/142752814494) installed the runtime but all eight tours timed out at the same map back-button query as Screens-small. The standard [iOS 26.5 Flows job](https://github.com/aravhawk/RydAR/actions/runs/46658416273) on the same revision passed **16/0/1**.

The [SE System retry](https://github.com/aravhawk/RydAR/actions/runs/46658568045/job/142816225618) passed **60/0/0** on iOS 17.5. Summing the latest result for each SE job gives **80 passed, 26 failed, 1 skipped**; the full suite did not pass.

**Teen lock path audit.** A locked iPhone cannot start a Driver trip through any current app entry point without the parent passcode. [Home](../../ios/RydAR/ContentView.swift) opens the mode picker, the only caller of `trip.start`. The [picker](../../ios/RydAR/OnboardingScreen.swift) starts with no selection and [the lock](../../ios/RydAR/TeenLock.swift) restricts it to Teen until the [passcode sheet](../../ios/RydAR/TeenModeScreen.swift) verifies the code for that picker. The [Live Activity](../../ios/RydARLiveActivity/RydARLiveActivity.swift) only renders; no app URL handler, Siri/App Intent, or shortcut dispatches a trip. The [XCUITest](../../ios/RydARUITests/SettingsResetAndTeenLockUITests.swift) verifies Driver and Passenger are absent after a locked relaunch, correct passcode unlocks Driver once, and the next trip is Teen-only again. Its wrong-passcode assertion is for data reset; password rejection and lockout are separately covered by [TeenLockTests](../../ios/RydARTests/TeenLockTests.swift). The lock is local to the install and app deletion can clear it.

On a physical phone, separately upgrade a real Arkansas-only v1 install to a signed candidate without deleting the app. Check the persisted settings and trip history, then verify spoken warnings and local data with Airplane Mode enabled. A simulator model can catch layout and OS regressions but cannot certify older-device performance, physical controls, GPS reception, or sound output.

## WS23-B2: drive system behavior (simulator)

Reproduce with the [drive system simulator commands](../maintainers/ios-system-simulator.md). Results here cover the iOS simulator or test doubles, not a physical phone or road.

### Warning replay gate (Linux, not simulator)

Baseline `e53002a` and test revision `6278a79` produced **55 byte-identical trace JSON files**, totaling **30,252 fixes and 21 warnings**, at 12 m/s and 10 m spacing with the bundled Arkansas SQLite store. That includes **13 repository and tunnel-segment inputs / 801 fixes / 4 warnings**, and **42 WS23-A inputs / 29,451 fixes / 17 warnings**. The corpus count does not imply road-data coverage outside Arkansas in this replay. The test changes touched **0** app sources, project files, shared sources, widget sources, or replay sources.

Reproduce with [the Linux parity command](../maintainers/ios-system-simulator.md#replay-gate-linux).

### Simulator evidence

| Run | Evidence |
| --- | --- |
| Arav's Mac, Xcode 27.2 / iPhone 17 Pro / iOS 27.2, `system-smoke.xcresult` at `9daec4c` | **2/2 passed**. The Alaska corpus route delivered **9 moving fixes in 10.0 seconds** before app activation, then returned to the same drive screen. The first Home launch with location denied showed the Settings action and blocked start. |
| Same simulator, initial `ui-system` at `6278a79` | **1 UI case passed**: the injected audio fallback banner displayed the warning words. The broad attempt was stopped after the first case took **308 seconds** during startup contention. |
| Same simulator, `system-unit-focused.xcresult` at `9daec4c` | **38/39 cases passed**: 19 audio, 15 power, and 4 other system tests including the actual simulator ActivityKit create/update/end case. The GPS recovery test's nominal 3.3-second wall-clock sequence took **5.867 seconds** and did not count as steady recovery. Revision `888a7d3` uses the engine's injected clock for the recovery assertion; it leaves the delegate ingestion checks and app code unchanged. |
| Same simulator, `system-local.xcresult` at `888a7d3` | **57/60 passed**: **39/39 unit**, **18/21 UI**. Both audio UI cases, all three permission cases, and simulated tunnel loss/recovery passed. The tunnel's entry fix counter was **2** and recovered counter **8**. Location revocation left the process running on this simulator; after ending the trip, Home blocked start and showed the Settings action. D.C. Morrow had **1** moving fix in **10 seconds** (minimum **3**). Old Wire adult and teen each produced **54** moving fixes in **55 seconds** and both baseline warning lines; those cases failed the original one-line test expectation. Passenger produced **54** fixes and **0** warning requests in **55 seconds**. |
| Same simulator, `system-rerun.xcresult` at `32f71b9` | **2/3 passed**. D.C. Morrow delivered **9** moving fixes in **10 seconds**, and Old Wire adult delivered **51** in **55 seconds** with the exact two baseline lines. Old Wire teen timed out after **10 seconds** waiting for XCUITest to report a background state after Home, before the Cover Sheet swipe or playback. Stopped after two attempts. |
| Hosted [UI 46587016776](https://github.com/aravhawk/RydAR/actions/runs/46587016776) / [Mac 46587016813](https://github.com/aravhawk/RydAR/actions/runs/46587016813) and [UI 46589188852](https://github.com/aravhawk/RydAR/actions/runs/46589188852) / [Mac 46589188851](https://github.com/aravhawk/RydAR/actions/runs/46589188851) | Cancelled before providing system evidence. The superseding integration [UI 46589967638](https://github.com/aravhawk/RydAR/actions/runs/46589967638) and [Mac 46589967680](https://github.com/aravhawk/RydAR/actions/runs/46589967680) had no result at publication. |

The focused local run selectors are `RydARUITests/BackgroundDriveUITests/testCorpusAlaskaKeepsReceivingFixesFromTheBackground` and `RydARUITests/DrivePermissionUITests/testLocationDeniedAtFirstHomeLaunchShowsSettingsAction`. Use them with the [simulator command](../maintainers/ios-system-simulator.md#reproduce) after exporting the corpus. To reproduce the focused unit selection, use only the three `RydARTests` selectors in that command.

Across the complete Mac run and one targeted rerun, **59/60 unique cases passed at least once**, and **13 distinct GPX routes** across Arkansas, Rhode Island, Alaska, Hawaii, Oklahoma, and D.C. delivered at least **3** moving fixes while the app was backgrounded. This was not a clean full-suite run. The teen case's first capture included the Cover Sheet and the two expected warning requests, but the second attempt did not complete the background transition check. The D.C. Morrow result is intermittent (**1** then **9** fixes). Reproduce the targeted rerun with the three [BackgroundDriveUITests](../../ios/RydARUITests/BackgroundDriveUITests.swift) selectors:

```sh
bash tools/ci/run_ui_tests.sh "$UDID" system-rerun -parallel-testing-enabled NO -jobs 2 \
  -only-testing:RydARUITests/BackgroundDriveUITests/testDCMorrowKeepsReceivingFixesFromTheBackground \
  -only-testing:RydARUITests/BackgroundDriveUITests/testOldWireAdultRequestsTheGoldenWarningFromTheBackground \
  -only-testing:RydARUITests/BackgroundDriveUITests/testOldWireTeenRequestsTheGoldenWarningFromTheBackground
```

The corrected [Old Wire transcript fixture](../../fixtures/system/old-wire-background.expect.json) matches the unmodified baseline and candidate: both issue **two** warning lines. Run the same Linux builds with `trace --old ios/RydAR/curves.sqlite --spacing 10 --speed 10 fixtures/old-wire-approach.gpx` and diff stdout. The second advisory is for neighboring curve `007-2-4`; the UI probe reports the matched curve, `007-2-3`, for both requests.

### Limits and closest equivalents

| Requested check | What this build can show |
| --- | --- |
| GPS fixes stop for more than four seconds | There is no four-second notice in this baseline. [The GPS notice machine](../../ios/RydAR/DriveNotices.swift) announces loss after **6 seconds** without a good fix and recovery after **3 seconds** of continuous good fixes. [The separate drive display hold](../../ios/RydAR/LiveTrip.swift) treats no callbacks as missing only after **more than 15 seconds**. The delegate and simulator gap tests exercise the implemented behavior; they do not change it. |
| Location denied at first launch / reduced accuracy | The denied onboarding button has **no** stable identifier ([OnboardingScreen](../../ios/RydAR/OnboardingScreen.swift)), so the UI case checks the first Home launch with onboarding preseeded and denial already in place. On the Mac's iOS 27.2 runtime, `xcrun simctl help privacy` lists **no** Precise Location switch. The unit seam passes `.reducedAccuracy` through the actual readiness predicate and asserts the resulting copy and start block. It doesn't claim Settings granted a coarse fix. |
| Mid-trip location revocation | `xcrun simctl help privacy` says some permission changes terminate the running app. The test records whether the simulator terminated it, then checks that the app shows the denied state and won't start another trip. That is not evidence the in-flight trip survived revocation. |
| Camera / notifications | The permission helper has **no** notification service, and `rg -n 'UNUserNotificationCenter|requestAuthorization' ios/RydAR` finds no user-notification request. ActivityKit authorization is separate. Camera denial uses the first-use alert, when present; fallback copy has no stable identifier, so the camera case uses the static text and checks absence of `liveRoadSurface`. |
| Low battery | `rg -in 'batterylevel|batterystate|low battery' ios/RydAR` finds **no** app battery-level observer or low-battery notice. The injected Low Power Mode and thermal notifications check the separate camera/HUD policy and warning parity. |

### Real drive only

- Lock the phone and let it sleep during a trip, then check that fixes and warnings continue and the Live Activity is current on the locked phone. Home/Cover Sheet and simulator ActivityKit state can't prove the iOS lock/suspension policy or real card presentation.
- Play actual music and a podcast, then trigger a call, Siri, and an alarm; listen to ducking, speech interruption, recovery, and the routed warning through the phone and the car. Try a muted phone and low volume. Injected notifications and fake audio-session options do not prove real amplitudes, competing apps, hardware routes, the silent switch, or audible speech.
- Change Precise Location and revoke authorization in Settings during a real trip. The readiness seam cannot prove Core Location's coarse-fix shape or the process lifecycle on physical hardware.
- Exercise Low Power Mode, battery threshold, and thermal load on hardware. The test seam doesn't heat the phone, drain the battery, or exercise hardware camera and motion behavior.
- Drive through a real GPS dead zone and out again. Simulator location clearing and deliberately poor `CLLocation` objects don't establish antenna behavior, multipath, or the real time to reacquire satellites.

## WS23-C: Release soak and matrix

### Mac simulator: unsigned two-hour Release

Local ID `soak-0112d44`: Xcode 27.2 (27B52), simulator iPhone 18 Pro Max on iOS 27.2, MacBook Pro M1 Pro. The app binary was built at `0112d44` with signing disabled; the repository still reports 1.0.0 build 5. App, shared, widget and project sources were unchanged through `b6ad311` (`git diff --exit-code 0112d44 b6ad311 -- ios/RydAR ios/Shared ios/RydARLiveActivity ios/RydAR.xcodeproj/project.pbxproj`).

| Check | Observed |
| --- | --- |
| Trip lifetime | `WS23CReleaseSoakTests/testReleaseDriveSoak` passed 1/1 in 7,229.326 s, including UI setup. The foreground trip still had an enabled **Pause** control after playback. No process loss during the 241 samples on the same PID over 7,200.009 s; XCTest tore the process down after the assertion. |
| Playback | 2,086 waypoints at 19.107690 m/s; Old Wire repeats with synthetic border connectors. The Release build does not expose the location/warning test probe, so exact fix delivery and warning counts are unmeasured. No inference from default Arkansas coverage outside the state. |
| Physical footprint | Peak **149.71 MiB**. After the first 5 min, **+39.53 MiB/h** (approximate within-run 95% block interval **33.78–45.14**); maximum gain over the 5-min point **57.44 MiB**. Failed our preselected **20 MiB/h** slope budget; stayed under the **64 MiB** growth budget. These budgets are our test rules, not iOS limits. |
| Late behavior | Last 30 min **+5.53 MiB/h** (block interval **0.18–11.06**), +2.56 MiB endpoint-to-endpoint. Minutes 5–30 were nearly flat at **+0.05 MiB/h**. Growth slowed but a plateau was not demonstrated. No same-process 20-minute extension: the PID was gone after XCTest teardown. |
| Other process counters | Median **0.073%**, peak **0.197%** of one Mac core per sample interval; max **28** threads and **26** FDs. Instruments was not started: 1-min host load was **644.09** at launch. |

**MapKit/VectorKit is the strongest lead, not a complete attribution.** Live `vmmap -summary`, `footprint -p`, and `heap -s` at minutes 85 and 115 showed 144.9→148.8 MiB (vmmap); dirty Malloc Small 89→90 MB and untagged 29→32 MB (rounded footprint output); 206→293 VectorKit polygon groups (+311,808 bytes) and 229→275 GeoServices vector tiles (+188,416 bytes). Named Espresso/Core ML and Core Audio/AudioToolbox heap totals did not change; SQLite page-cache dirty bytes stayed 0, with 112→64 KB reclaimable. The two `leaks -quiet` scans each reported 58 allocations and 1,856 bytes. The unsigned process restricted what the scanners could inspect, and we did not have a startup category capture. These snapshots do not assign the whole rise to MapKit or rule out other ownership.

**Interpretation:** Likely acceptable for an eight-hour drive at the observed absolute size and slowing growth rate, but not proven. Simulator maps, pressure and process accounting differ from an iPhone. Confirm with a two-hour physical-device Instruments Allocations run. The slope flag is not a standalone go/no-go verdict.

Reproduce the commands and statistics using the [Release simulator soak guide](../maintainers/release-soak-v2.md) and [241-row process CSV](ws23-c-soak/process.csv). The XCTest output reports 1 passed; the sampler exits 1 for the slope threshold. The hosted [soak 46585155546](https://github.com/aravhawk/rydar/actions/runs/46585155546) used an Old Wire-only loop. Its [227 observed samples](ws23-c-soak/hosted-loop-process.csv) had a **110.50 MiB** peak and **−0.065 MiB/h** slope. The app-side observation ran **7,211.50 s**, but the job failed because 14 of 241 footprint reads timed out. The flat observed data are useful as a comparison, not a clean hosted pass. The [summary](ws23-c-soak/hosted-loop-summary.json) identifies each missing timestamp.

### Dedicated hosted multi-state Release soak

[Run 46617487367](https://github.com/aravhawk/RydAR/actions/runs/46617487367) at `617d7cf` runs an unsigned Release build with the visible drive map on a dedicated hosted macOS runner. The itinerary uses the pinned Arkansas, Florida, North Carolina, New York, Montana, Nevada, Oregon, Alaska, and Hawaii centerlines, nine 800-second legs at 18 m/s. Shorter centerlines reverse at their ends; simulator-only position jumps between legs keep the app in one active trip without simulating a fictitious high-speed connecting road.

The sampler reads physical footprint and RSS from Darwin process accounting every 30 seconds, independent of the host-memory queries. It requires 241/241 samples and one PID, records the five-minute-warm-up slope with a Newey–West 95% interval, and captures `vm_stat`, swap and memory pressure at job start and at the start, midpoint and end of playback. XCTest takes a screenshot with the map visible in each leg and counts sampled banner appearances. The Release app has no accepted-fix or spoken-warning counter. Reproduce with `gh workflow run conrad-temp-macos-ui.yml --ref conrad/integration -f suite=soak-corpus-2h`; the `soak-corpus-2h` artifact is the evidence bundle.

The first dedicated run stopped at the segment 2 handoff: the test treated any completed `simctl location start` command as a failure. The corrected [final-engine run 46658569182](https://github.com/aravhawk/RydAR/actions/runs/46658569182) on `0664715` completed **7,205.8 s**, stayed active and unpaused, kept the map visible in all nine legs, and recorded **241/241 samples from one PID** with no sampler errors. It failed the memory slope gate:

| Metric | Measured |
| --- | --- |
| Physical footprint, start → end (peak) | 88.54 → 326.82 MiB (333.76 MiB) |
| Maximum RSS | 366.67 MiB |
| Slope after 5 min | **+91.16 MiB/h** (95% CI **55.02–127.30**); test budget +32 MiB/h |
| Host memory | 7 GiB. Free memory was 31% at playback start, 37% at midpoint and 44% at end. Pressure levels were 2/2/1 at those points; swap used 0/270.44/262.44 MiB. This dedicated host still showed some pressure. |
| Warning/fix counts | Zero sampled banners; no accepted-fix or speech counter in Release. The Arkansas-only store does not provide national warning coverage for this map workload. |

This is the uncapped build, before PR #43, so its memory curve does not measure the bounded-map behavior that PR introduced.

### Mac simulator: accelerated engine without the drive map

At `22029ea`, `WS23CEngineSoakTests/testEightSimulatedHoursWithoutMap` passed 1/1. It fed 28,800 seconds of timestamps through the production `LocationFix(CLLocation)`, `TripEngine.handle`, SQLite `PassLog` and a counting `PromptPlaying` implementation. Resampled inputs were the 42 pinned corpus GPXs plus Old Wire and Haden, 24,738 fix rows looped inside one trip. The test counted **28,800 GPS-good fixes, 50 speech requests and 50 persisted passes** in **17.99 s** wall time, including both leak checkpoints. It used Arkansas SQLite and did not play speech, open the drive map, run the real sensor delegate, or load camera frames.

The 49 samples, every 10 simulated minutes, went from **29.81 MiB to 33.22 MiB** (peak), **+0.054 MiB/simulated-hour** across the run and **+0.0045 MiB/simulated-hour** after the first 30 simulated minutes. Both restricted `leaks -quiet` snapshots reported **9 blocks / 288 bytes**, with no measured increase. The [engine CSV](ws23-c-soak/engine.csv) and [exact test commands](../maintainers/release-soak-v2.md#accelerated-engine-only-diagnostic) reproduce the diagnostic.

This is consistent with the drive-screen map lead; it does not establish ownership of untagged VM, simulate a real eight-hour drive, or exclude issues in audio synthesis, delegate/camera work, or national-store workloads. Separately, [Linux national replay](drive-corpus.md#seeded-national-stress) reached 60,856 KiB peak RSS across the 2,016-drive stress set; the smaller injected matrix reached 66,744 KiB. Linux RSS is corroboration, not a simulator physical-footprint comparison.

### Mac simulator: full unit and UI matrix

Local matrix at `22029ea`, Xcode 27.2 / iOS 27.2. iOS 27.2 was the only installed iOS version, so the Mac could not cover the deployment minimum (iOS 17.0). The Release soak above predates the Spanish accessibility-copy merge. Neither the matrix nor its local test selector patch modified any app code.

| Local result | Simulator | Passed | Failed | Skipped |
| --- | --- | ---: | ---: | ---: |
| `se3-unit` | iPhone SE (3rd generation) | 449 | 0 | 0 |
| `se3-ui` | iPhone SE (3rd generation) | 18 | 43 | 3 |
| `promax-unit` | iPhone 18 Pro Max | 449 | 0 | 0 |
| `promax-ui` | iPhone 18 Pro Max | 60 | 0 | 4 |

SE UI: one XCUI accessibility startup failure, then 42 errors resolving duplicate nested SpringBoard `kTCCServiceCamera-allow-button` nodes at `ios/RydARUITests/Support.swift:79`. The Pro Max used a local test-only `.firstMatch` change on the existing Allow selector and logged zero duplicate-element failures. It was not rerun on the SE, so the matrix is not a green pass. The four Pro Max skips were installed upgrade, the manual Release soak, study consent on the normal build, and camera denial after a prior camera permission decision; separate focused runs cover those scenarios where cited.

Reproduce the matrix at `22029ea`: generate corpus GPXs into `build/ws18`, prepare each dedicated simulator with `bash tools/ci/prepare_sim_assets.sh "$UDID"`, then run:

```sh
xcodebuild test -project ios/RydAR.xcodeproj -scheme RydARUITests \
  -destination "id=$UDID" -parallel-testing-enabled NO -jobs 2 \
  -only-testing:RydARTests -resultBundlePath build/units.xcresult \
  ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
bash tools/ci/run_ui_tests.sh "$UDID" matrix-ui -parallel-testing-enabled NO -jobs 2 \
  -only-testing:RydARUITests ONLY_ACTIVE_ARCH=YES
xcrun xcresulttool get test-results summary --path build/matrix-ui.xcresult --compact
```

For the Pro Max reproduction only, change the setup interruption monitor to use `alert.buttons[label].firstMatch` for its existence check and tap. Do not pregrant camera access for the separate first-use camera-denial test.

## Known pitfall: `@Environment(\.openURL)` on iOS 17

Do not read `@Environment(\.openURL)` in screens that push destinations on iOS 17. On the hosted iPhone SE (3rd generation), iOS 17.5, every Settings and Map push stalled for about 60 s while the app's main thread ran at 100% CPU. Apple's own Settings on the same runner opened General in 0.6 to 4 s, so it was the app, not the runner. After the fix the same taps took 0.4 to 0.8 s (Settings) and 1.2 to 4.4 s (Map) in every UI job. iOS 26 never showed it.

Cause: `HomeScreen` read `@Environment(\.openURL)` (used only by the "Turn on location in Settings" button). On iOS 17.5 that value changed on every update pass, so Home's body re-ran, rebuilt the pushed `NavigationLink` destination, and triggered the next pass: about 50 body evaluations a second, in step, with nothing else changing. Home, Onboarding and the road report screen now call `UIApplication.shared.open` at the use site.

How it was found, for the next stall:

1. Sample the app's host pid while the tap hangs. Simulator apps are macOS processes, so `sudo -n /usr/bin/sample <pid> 3` works on a hosted runner. Match the pid with `pgrep -f 'RydAR\.app/RydAR( |$)'` (the command line carries launch arguments after the path) and prefer it over long-lived system apps. The sample showed one long CoreAnimation layout pass inside SwiftUI and AttributeGraph, re-running screen bodies.
2. Control: drive a stock app (`XCUIApplication(bundleIdentifier: "com.apple.Preferences")`, tap General) on the same runner. Fast means the app is at fault.
3. Count body evaluations and print their causes: put `let _ = Self._printChanges()` at the top of each suspect `body`, and redirect the app's stdout and stderr to a host file with `freopen("/tmp/rydar-out.txt", "a", stdout)` (the simulator app shares the host file system), then read it from the probe artifact. The output named the changing property: `HomeScreen: _openURL changed.` repeated, followed by `MapScreen: @self changed.`.
4. Bisect with launch-argument toggles for the root modifiers (tint, color scheme, alert, sheet, test overlay), UserDefaults change counts, and the location monitor's evaluation count. All were ruled out before the environment value.

Fixes: repo#59 (Home) and the follow-up for Onboarding and the road report screen.
