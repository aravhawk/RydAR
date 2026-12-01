# iOS system behavior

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
| Hosted [UI run 46587016776](https://github.com/aravhawk/RydAR/actions/runs/46587016776) and [Mac run 46587016813](https://github.com/aravhawk/RydAR/actions/runs/46587016813), revision `888a7d3` | Queued; no pass reported. The complete revised local test selection is also running. |

The focused local run selectors are `RydARUITests/BackgroundDriveUITests/testCorpusAlaskaKeepsReceivingFixesFromTheBackground` and `RydARUITests/DrivePermissionUITests/testLocationDeniedAtFirstHomeLaunchShowsSettingsAction`. Use them with the [simulator command](../maintainers/ios-system-simulator.md#reproduce) after exporting the corpus. To reproduce the focused unit selection, use only the three `RydARTests` selectors in that command.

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
