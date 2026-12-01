# iOS system behavior

## WS23-B2: drive system behavior (simulator)

Reproduce with the [drive system simulator commands](../maintainers/ios-system-simulator.md). Results here cover the iOS simulator or test doubles, not a physical phone or road.

### Limits and closest equivalents

| Requested check | What this build can show |
| --- | --- |
| GPS fixes stop for more than four seconds | There is no four-second notice in this baseline. [The GPS notice machine](../../ios/RydAR/DriveNotices.swift) announces loss after **6 seconds** without a good fix and recovery after **3 seconds** of continuous good fixes. [The separate drive display hold](../../ios/RydAR/LiveTrip.swift) treats no callbacks as missing only after **more than 15 seconds**. The delegate and simulator gap tests exercise the implemented behavior; they do not change it. |
| Reduced accuracy | On the Mac's iOS 27.2 runtime, `xcrun simctl help privacy` lists **no** Precise Location switch. The unit seam passes `.reducedAccuracy` through the actual readiness predicate and asserts the resulting copy and start block. It doesn't claim Settings granted a coarse fix. |
| Mid-trip location revocation | `xcrun simctl help privacy` says some permission changes terminate the running app. The test records whether the simulator terminated it, then checks that the app shows the denied state and won't start another trip. That is not evidence the in-flight trip survived revocation. |
| Camera / notifications | The permission helper has **no** notification service, and `rg -n 'UNUserNotificationCenter|requestAuthorization' ios/RydAR` finds no user-notification request. ActivityKit authorization is separate. Camera denial uses the first-use alert, when present; fallback copy has no stable identifier, so the camera case uses the static text and checks absence of `liveRoadSurface`. |
| Low battery | `rg -in 'batterylevel|batterystate|low battery' ios/RydAR` finds **no** app battery-level observer or low-battery notice. The injected Low Power Mode and thermal notifications check the separate camera/HUD policy and warning parity. |

### Real drive only

- Lock the phone and let it sleep during a trip, then check that fixes and warnings continue and the Live Activity is current on the locked phone. Home/Cover Sheet and simulator ActivityKit state can't prove the iOS lock/suspension policy or real card presentation.
- Play actual music and a podcast, then trigger a call, Siri, and an alarm; listen to ducking, speech interruption, recovery, and the routed warning through the phone and the car. Try a muted phone and low volume. Injected notifications and fake audio-session options do not prove real amplitudes, competing apps, hardware routes, the silent switch, or audible speech.
- Change Precise Location and revoke authorization in Settings during a real trip. The readiness seam cannot prove Core Location's coarse-fix shape or the process lifecycle on physical hardware.
- Exercise Low Power Mode, battery threshold, and thermal load on hardware. The test seam doesn't heat the phone, drain the battery, or exercise hardware camera and motion behavior.
- Drive through a real GPS dead zone and out again. Simulator location clearing and deliberately poor `CLLocation` objects don't establish antenna behavior, multipath, or the real time to reacquire satellites.
