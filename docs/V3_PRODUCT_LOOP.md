# RydAR v3 product loop: Curve Brief, Offline Drive, Trip Recap

> See the tight bends before you leave. Hear them coming even when you lose signal.

v3 adds one model, BendAhead, and three screens around the v2 drive. Every v2 voice alert is unchanged, byte for byte. There is no turn-by-turn navigation, no learned speed, and nothing in v3 can delay, change or silence a live alert.

| Screen | What it does | Code |
|---|---|---|
| 1. Curve Brief | Pick a saved route, import a GPX file, or open the demo route. Shows the bends ranked by BendAhead, where the pace may change, and which bends to review first. **Use this brief for the next trip** hands it to the next trip. | `CurveBriefScreen.swift`, `BriefCopy.swift`, `RouteLibrary.swift` |
| 2. Offline Drive | Home shows the **Brief ready** card with the priority bends before **Start trip**, and the brief can be read aloud while parked. The trip is the unchanged v2 trip. | `HomeScreen.swift` (card and entry point), v2 `DriveScreen.swift` untouched |
| 3. Trip Recap | After a briefed trip, before the v2 Review: priority bends reached and cued, forecast cues against actual cues, and every difference, misses first. | `TripRecap.swift`, `TripRecapScreen.swift` |

The model and the GPX reader are pure Swift with no UI (`BendAhead.swift`, `RouteTrack.swift`, `TripRecap.swift`). The Linux replay compiles them next to the real engine, so every number in this document can be reproduced without a Mac.

## BendAhead

For a route polyline, BendAhead:

1. **Finds the bends** the route drives through. It queries the same on-device store the drive uses (`BundledCurveStore`: Arkansas SQLite inside the Arkansas outline, `us.rydu` elsewhere) every 120 m with a 90 m radius. A bend counts when 80% of its points are within 25 m of the route and the route covers at least half its length. Bends that fail the engine's `canWarn` are skipped.
2. **Uses the engine's own advice.** The advice is `advisorySpeedMPH` of `screeningRange` after `applyEngineContext`, with the same tread, vehicle, alert level and wet switch the trip will read. That is the number the drive will speak.
3. **Forecasts arrival speed from the geometry sequence.** The driver cruises at the Cruise speed setting (default 55 mph, 25 to 75) on open road. Leaving a bend, they are at that bend's advice, or slower if they arrived slower, and speed up at 1 m/s² until the next bend. This is a stated planning assumption, not a measured or learned speed.
4. **Forecasts the cue** with the engine's rules. A cue is expected when the speed at the engine's minimum warning distance is above the trigger speed (`warnAboveMPH`) of the tightest bend in its stretch. The stretch uses `CurveAlerts.stretch` with the engine's same-road, heading, lateral and 0.9 confidence tests. Each bend is forecast as one of: its own cue, leads a grouped cue, covered by an earlier grouped cue, or likely quiet.
5. **Ranks.** The biggest pace change (arrival minus advice) comes first, then the lower advice, then the earlier bend. Up to three bends with a pace change of at least 3 m/s (6.7 mph) are marked **review first**. **Where pace may change** lists the bends with at least 10 mph to shed.

### Relation to the research BendAhead (PR #80)

[PR #80](https://github.com/aravhawk/RydAR/pull/80) adds `ml/bendahead`, a learned ranker (BendNet). It predicts whether drivers slow by at least 3 m/s before a bend, from the travel-order curvature profile. It cannot ship by Dec 21: it has no held-out Argoverse 2 result yet, its weights are research-only (CC BY-NC-SA 4.0, not cleared for the app), and its export refuses `ios/`. Its fixed-rule fallback (`FALLBACK_SPEC.md`) scores single-curve summaries such as minimum radius or turn angle. Two bends with the same radius and turn get the same score from it, so it cannot produce the two-bend case.

The shipping BendAhead here is a fixed rule over the geometry sequence, with no weights and no dataset terms. It uses the same slowdown threshold as #80's label (3 m/s) for "review first". It also closes the integration gap #80's README names: the imported GPX route is the travel-order polyline, and BendAhead matches the phone's curves onto it. If BendNet later wins its sealed evaluation and is cleared for release, its score can replace the ordering step. The forecast, the recap and the alerts stay as they are.

### The two-bend case

Two bends on Shaffer Rd, Benton County, with the same radius and the same 20 mph advice, are forecast differently because of what comes before them:

| | Bend A `007-6676-7198` | Bend B `007-6676-7200` |
|---|---|---|
| Radius, advice | 222 ft, 20 mph | 221 ft, 20 mph |
| Before it | 0.8 mi of open road | a 13 mph hairpin, 70 ft earlier |
| Forecast | arrive near 55 mph, **expect a cue: slow to 20 mph**, rank #2, review first | arrive near 19 mph, **likely quiet: you should already be under 20 mph**, rank #5 |

`BendAheadTests.testDemoRouteShowsTwoEquallySharpBendsWithDifferentForecasts` pins this case against the bundled data. The route, the drive and the expected cues are in [fixtures/brief-demo](../fixtures/brief-demo/README.md), and the recording script is in [v3-demo-recording.md](maintainers/v3-demo-recording.md).

## Verified v2.0.1 behavior (build 9, `a9086bf`)

I read this from the source at the 2.0.1 build 9 commit. No device was available in this session. `main` differs from build 9 under `ios/` only by a comment in `MultiStateCoverage.swift` and two test files.

- **Advisory speed.** V = √(15·R·(e + f)) with e = ±0.02. f is 0.15 paved and 0.10 unpaved, and lower for low tread (`Screening.swift`). The spoken number is the low end, rounded down (`advisorySpeedMPH`). The engine speaks when the effective speed (reported speed minus at most 0.5 m/s of its accuracy) is above `warnAboveMPH`. Vehicle, the Extra alert level and the wet switch can only lower the advice and the trigger, or lengthen the lead (`applyEngineContext`).
- **OnsetNet is not a road-surface model.** It is a 4-unit tanh network that predicts the braking-onset distance from speed/30, radius/600, a paved flag and a night flag (`OnsetNet.swift`). Its output weights start at zero. It only places a warning after 8 learned samples, and it can only lengthen the look-ahead: `lookAheadMeters` returns `min(450, max(base, placed, fromCamera))`. It ships on, as part of "timing memory". It changes when a cue fires for a driver who has history. It never changes the advice number or whether a cue fires. BendAhead does not read it.
- **Road surface** comes from the curve file's label. The camera check (`RoadSurfaceV2` Core ML model through `fuseSurface`, confidence of at least 0.7, persistent, on the matched road) can only turn paved into unpaved, never the reverse (`SurfaceFusion.swift`). The brief uses the file label. On a drive where the camera lowers a surface, the spoken advice can be lower than the brief's.
- **Nationwide build.** `OfflineUSFlag.defaultEnabled = true`. `BundledCurveStore.open` wraps the Arkansas SQLite store and `us.rydu` (197,717,693 bytes, SHA-256 `d928ca8e…af617`, pinned in `tools/ci/fetch_us_rydu.sh`) in `OfflineNationalCurveStore`. v3 does not touch any of this. The brief reads through the same store.

## Parity with v2 alerts

`bash tools/brief/parity.sh --full` builds the replay from build 9 (`a9086bf`) and from this branch. It drives the same inputs through each build's own `TripEngine` against the shipped store composition and compares every spoken warning (drive, fix, exact line, covered curves) byte for byte:

| Input | Spoken warnings | Result |
|---|---|---|
| All 13 GPX fixtures × 5 speeds (65 drives) | 121 | **identical**, sha256 `2c5e892c7a1cebbc` |
| 1,000 seeded curves × 4 speeds, 3 m GPS jitter (4,000 drives) | 11,724 | **identical**, sha256 `c267ec685a3328da` |
| 41 alert-path sources and data files (engine, speech, audio, haptics, stores, curve data, models, plists, Xcode project) | | **unchanged** since `a9086bf` |

Two more checks look at the one place v3 sits next to the live loop: reading `onHandled` after `TripEngine.handle` has already spoken. `BendAheadTests.testCollectingTheRecapDoesNotChangeASingleSpokenLine` drives the demo route with and without the recap collector and compares the lines. `replay drivebench` did the same over 27,350 fixes on five routes: 130 lines, identical.

What v3 changes outside the new files:

- `LiveTrip.swift`: the debrief rows carry the pass log's existing `spoke` flag. The `onHandled` closure appends to a `CueLog` after its existing work. The audio-unavailable observer counts problems for the recap. `finish()` hands the cue log to the bridge.
- `ScreenModels.swift`: `brief` and `recap` on the bridge, `spoke` on `TripCurvePass`. Reset all data (`deleteAllData`) also removes saved routes.
- `ContentView.swift`: shows Trip Recap before the Review when a recap exists.
- `HomeScreen.swift`: the **Curve Brief** button (behind `CurveBriefFlag`) and the **Brief ready** card.

## Performance

**Not measured on an iPhone in this session.** No Mac or device was available. The numbers below come from the Linux replay on an Intel Xeon 6975P-C host, using the real nationwide store (release build). Treat them as relative numbers, not iPhone numbers.

| What | v2 | v3 | Note |
|---|---|---|---|
| Engine time per fix, with the app's `onHandled` work (27,350 fixes, interleaved runs) | p50 102.0 µs, p95 604.8 µs | p50 101.6 µs, p95 569.0 µs | The same within noise. The collector does a set insert only on fixes that speak. |
| Memory held during a trip | | one `CurveBrief` (under 1 MB) and a set of cued curve IDs | |
| Brief compute: 40 real OSRM routes, 290 km, 356 bends | n/a | median 12.3 ms, p90 59.2 ms, max 305.6 ms (18.5 km Pacific Coast, cold RYDU blocks) | Off the main thread, before the trip |
| Brief compute: 384 km stress line across Arkansas | n/a | 70.9 ms | 3,200 store lookups |
| RSS growth per brief | n/a | at most 1.1 MB (peak process RSS 50.9 MB) | |
| App bundle | | + 13 KB demo GPX, 66 KB of new Swift source, 52 catalog strings | Compiled size not measured |

**Same-iPhone numbers, to run before release** (Mac with Xcode 26.6, one iPhone, v2.0.1 build 9 and this branch):

1. `xcodebuild test -project ios/RydAR.xcodeproj -scheme RydARUITests -destination 'platform=iOS,id=<UDID>' -only-testing:RydARUITests/PerformanceUITests` on both builds. Compare `testLaunchTime` and `testMemoryCpuAndClockAcrossScreens`. On v3, also read `testMemoryCpuAndClockThroughCurveBrief`.
2. `-only-testing:RydARTests/PlatformPerformanceTests/testCPUTimePerFixThroughTheEngine` on both builds, for per-fix CPU on the device.
3. Instruments → Allocations during one demo drive on each build, for peak memory with a brief held.

## Dec 21 ship status

| Item | Status | Fallback if it slips |
|---|---|---|
| Learned BendAhead (BendNet, PR #80) in the app | **Will not ship by Dec 21.** It has no sealed result, and its weights are research-only. | The fixed geometry-sequence BendAhead in this PR, which is what ships |
| GPX import → Curve Brief → v2 drive → Trip Recap | **Built.** Model and recap are tested on Linux (15 tests, plus the full replay suite). | Ships as is. |
| iOS build compiles and runs | **Not verified here.** No Xcode on Linux. The SwiftUI files were written against the project's iOS 17 / Swift 5 settings, but nobody has compiled them. CI `ios` job will run on the PR. | `CurveBriefFlag.defaultEnabled = false` hides the entry point. With no brief, there is no recap, and the app is the v2 app. |
| Same-iPhone speed and memory against v2 | **Not measured.** Procedure above. | Ship with Linux numbers stated as such, or hold the flag off until measured. |
| Airplane-mode demo recording | **Scripted, not yet recorded.** The simulator rig runs in one command (`fixtures/brief-demo/record-sim.sh`) with an offline gate and a PASS/FAIL cue check. Its control flow was dry-run on Linux; it has not run on a Mac. | Rig A (iPhone) steps are in the guide; if Xcode playback reports no speed, use the simulator take |
| "Pick route" via offline routing | **Will not ship by Dec 21.** The phone carries curves, not a routable road graph. Apple's routing needs a network and would be turn-by-turn. | GPX import (built first), saved routes, the bundled demo route |
| Spanish copy for the 52 new strings | **Reviewed against the catalog** (22 changed, see [v3-spanish-review.md](maintainers/v3-spanish-review.md)). Native review still pending. | Ship as reviewed, as 2.0.1 did |
| Version number (3.0) and What's New | **Done:** 3.0 (10) in all ten targets and configurations. The installed-upgrade pins expect 3.0 / 10, with a new `v201` source (2.0.1 build 9). What's New is drafted in `docs/app-store-copy.md`. | |
| App Store copy with the download line | **Drafted** in `web/content/app-store.ts` → `docs/app-store-copy.md`: promotional text, Curve Brief and Trip Recap sections, keywords, What's New, and a review note. App Store Connect is not changed. | Paste from `docs/app-store-copy.md` |

## Known limits

- **The forecast is a plan, not a measurement.** If you drive slower or faster than the planning driver, cues differ, and the recap says so ("Cued, not forecast", "No cue: you were already under…").
- **Timing memory and camera.** OnsetNet and timing memory can fire a cue earlier for a driver with history. The camera can lower a surface. The brief assumes neither.
- **Off-route bends.** The engine can cue a bend on a road next to the route (the demo's Indian Creek Dr bend, 21 m from a synthetic connector). The brief does not list these. The recap counts them as off-route cues.
- **Out-and-back routes.** A bend the route drives twice is listed once, at its first pass.
- **iCloud files.** A GPX file in iCloud Drive that is not downloaded cannot be imported in airplane mode. Files on the iPhone can.
- **v2 misses the recap surfaced.** At a constant 56 mph, v2 gives no cue of its own for `44003-19-6339` (Sand Pond Rd) or `11001-18-1128` (Cook Dr SE). Root cause: intended gating. Each bend is hidden behind the bend before it until about 70 m out, which is inside the 75 m minimum warning distance at that speed. Both are cued at speeds the preceding bends can physically carry. Full report: [v3-quiet-bends-56mph.md](results/v3-quiet-bends-56mph.md). v3 does not change it.

## Commands

```bash
bash tools/ci/fetch_us_rydu.sh                       # nationwide store (once)
cd tools/replay && swift build -c release --scratch-path build/replay
R=tools/replay/build/replay/release/replay           # from the repo root
SHIP="--rydu ios/RydAR/us.rydu --arkansas-legacy ios/RydAR/curves.sqlite --arkansas-outline ios/RydAR/ArkansasCounties.json"
$R brief  $SHIP ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx
$R recap  $SHIP --profile legs ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx
$R recap  $SHIP --profile constant --speed 15 fixtures/*.gpx fixtures/synthetic/*.gpx fixtures/system/*.gpx
$R drivebench $SHIP --rounds 10 ios/RydAR/DemoRoutes/shaffer-rd-two-bends.gpx fixtures/haden-rd.gpx
bash tools/brief/parity.sh --full
(cd tools/replay && RYDAR_CURVES_SQLITE=$PWD/../../ios/RydAR/curves.sqlite swift test --filter BendAheadTests)
```
