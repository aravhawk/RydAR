# Replay harness: the app's own warning logic on Linux

`tools/replay` is a SwiftPM package that **compiles the app's real Swift files** (symlinked from `ios/RydAR`):
`TripEngine.swift` (TripMatcher, TripEngine, Geo, canWarn), `Screening.swift`, `SurfaceFusion.swift`,
`Tread.swift`, `OnsetNet.swift`, `PassLog.swift`, `SQLiteCurveStore.swift`, `CompactCurveStore.swift`,
`Curve.swift`, `DebugLog.swift`. Nothing is copied or re-implemented. It runs on Linux with Swift 6.2.

## What is shimmed

| Shim | Why | Effect on logic under test |
|---|---|---|
| `Sources/Shims/CoreLocation` | `TripEngine.swift` imports it for `CLLocationManager`/`CLLocation` | none: the harness feeds `LocationFix` values straight to `TripEngine.handle`, as the XCTests do |
| `Sources/Shims/CoreMotion`, `UIKit` | same file imports them (motion manager, idle timer) | none: `startSensors: false`, no motion |
| `Sources/SQLite3` | system library module so `import SQLite3` finds libsqlite3 | none |
| `Sources/Replay/AppShims.swift` | `PromptPlaying`, `SpeechPrompt`, `DriveLiveActivity`, `TripScreenDebrief`, `LiveTripDebrief` live in SwiftUI/AVFoundation/ActivityKit files | speech and Lock Screen are no-ops. The spoken *string* is read from `TripUpdate.spokenLine`, which the engine itself builds |

`PassLog` is the real one, on a fresh temporary SQLite file per drive, so approach memory never leaks between runs.

## Commands

```
swift build -c release --scratch-path ~/.capy/work/ws1/build        # in tools/replay
R=~/.capy/work/ws1/build/release/replay
$R sample --old ios/RydAR/curves.sqlite --seed 1 --count 3000 --out samples.tsv
$R gpx    --old ios/RydAR/curves.sqlite --compact ios/RydAR/curves.rydc --out gpx.json fixtures/*.gpx
$R trace  --old ios/RydAR/curves.sqlite --speed 15 --spacing 10 --course-noise 27 fixtures/haden-rd.gpx
$R synth  --old ... --compact ... --samples samples.tsv --count 1000 --seed 1 [--jitter 3] [--speeds 8,13,18,24] --out synth.json
$R bench  --store old|compact --path <file> --samples samples.tsv --out bench.json
swift test --scratch-path ~/.capy/work/ws1/build-test   # RYDAR_CURVES_SQLITE=... RYDAR_CURVES_RYDC=... ; runs ios/RydARTests/CompactCurveStoreTests.swift
```

`trace` lists the engine's spoken lines and all warned curve IDs at each announcement. Omit
`--spacing` to use the original waypoints; `--speed` is the reported speed, independent of spacing.
Use `--compact <pack.rydc>` instead of `--old <curves.sqlite>` to replay against a state-pack fixture.
See [WS21](../../docs/results/haden-grouped-warnings.md) for timestamp jitter and simulator capture examples.

`run_all.sh` runs the whole chain and writes `docs/results/compact-format.json`.

## What a "drive" is

* `gpx`: each `fixtures/*.gpx` is resampled at 6, 10, 15, 20 and 25 m/s, one fix per second (what `simctl location start` does).
* `synth`: a seeded random curve from the old file. The path is a straight run-up of 450 m plus a seeded 0 to 30 m along the curve's first tangent (the offset keeps a drive from landing exactly on a look-ahead threshold), the curve's own stored vertices, then 150 m straight out. Half of the drives run in reverse. Each drive is replayed at four speeds. Real neighbouring curves in the file take part, so junctions and S-bends are exercised. `--jitter 3` adds seeded Gaussian GPS noise (sigma 3 m) to both runs, identical for old and new.
* Both road files get the same fixes. Compared per drive: the list of spoken warnings (fix index, curve id, string), the focus curve and advisory text at every fix, and the completed passes.

## Not covered

Camera fusion (`CameraEvidence`), braking onset and the on-device network are fed their neutral defaults, because the fixtures carry no sensor data. Real device GPS noise is only approximated by the jitter run.

## Personalization evaluation (WS12)

`replay personalize --old ios/RydAR/curves.sqlite --trips 30 --out raw.json fixtures/*.gpx` drives six simulated driver profiles over each GPX route (both
directions) through the real TripEngine twice, with personalization off and on, then replays the personalized arm's own fixes with and without the learned profile to check
every safety invariant fix by fix. `tools/replay/run_ws12.sh` runs it with the Linux XCTests and writes docs/results/personalization.{md,json}.
The package also compiles the Study and multi-state sources now, so it builds on the integration branch again (CryptoKit is the shim from tools/osm/swiftcheck).
## Morrow Drive fixed-input check

The hosted drive compares against `fixtures/synthetic/dc-morrow-drive-northwest.simulator-reference.json`. `GPXReferenceTests` separately pins the original 53 resampled fixes, cue times, exact lines and matched IDs before writing the hosted reference. To check the two national stores on the original GPX from macOS without a simulator, use the built `replay` binary and the pinned national SQLite and RYDU files:

```bash
"$REPLAY" gpx --old "$SQLITE" --rydu "$RYDU" --speeds 12 \
  --warnings "$OUT/morrow.jsonl" --out "$OUT/morrow-summary.json" \
  fixtures/synthetic/dc-morrow-drive-northwest.gpx
jq -se '
  group_by(.store) | map(map({fix, line, curves})) |
  length == 2 and .[0] == .[1] and (.[0] | length == 4) and
  .[0][2].line == "Curves ahead for the next 550 feet, keep it under 17 mph."
' "$OUT/morrow.jsonl"
```

Sand Pond's 45-fix reference is also pinned in `GPXReferenceTests`: two 11 mph groups and one 17 mph cue. The full-engine Mac replay uses slightly different fix timing, so compare the two stores and the advisory speeds, not the iOS matcher's exact cue text:

```bash
"$REPLAY" gpx --old "$SQLITE" --rydu "$RYDU" --speeds 12 \
  --warnings "$OUT/sand-pond.jsonl" --out "$OUT/sand-pond-summary.json" \
  fixtures/system/ri-sand-pond-road.gpx
jq -se '
  group_by(.store) | map(map({fix, line, curves})) |
  length == 2 and .[0] == .[1] and
  ([.[0][].line | capture("(?<mph>[0-9]+) mph").mph] == ["11", "11", "17"])
' "$OUT/sand-pond.jsonl"
```

## Curve Brief and Trip Recap (v3)

`BendAhead.swift`, `RouteTrack.swift` and `TripRecap.swift` are symlinked into both targets like the engine files. With the shipped store composition (`--rydu ios/RydAR/us.rydu --arkansas-legacy ios/RydAR/curves.sqlite --arkansas-outline ios/RydAR/ArkansasCounties.json`, or `--old curves.sqlite` alone):

```
$R brief  $SHIP [--cruise 55] [--alert-level standard] [--quiet 1] [--out brief.json] route.gpx ...
$R recap  $SHIP --profile forecast|constant|legs|grip [--speed 15] [--lateral-g 0.8] [--legs fixtures/brief-demo/legs.json] [--out recap.json] route.gpx ...
$R drivebench $SHIP [--rounds 20] route.gpx ...
```

`brief` prints the BendAhead ranking with the compute time and RSS. `recap` drives the route through the real `TripEngine`: `forecast` follows the brief's planning driver, `constant` holds one speed, `legs` replays what `fixtures/run-brief-demo.sh` plays, and `grip` drives as fast as each bend allows at `--lateral-g` while ignoring every cue (cruise from `--cruise`). It collects cues from `onHandled` the way `LiveTripSession` does, then prints the Trip Recap and every spoken line. Set `RECAP_VERBOSE=1` for each fix. `drivebench` times `TripEngine.handle` with and without the recap collector, alternating runs, and checks that the spoken lines match. `tools/brief/parity.sh [--full]` builds this package at a reference commit (default `a9086bf`, 2.0.1 build 9) and at the working tree, and compares the `gpx` (and `synth`) warning dumps byte for byte. `swift test --filter BendAheadTests` runs `ios/RydARTests/BendAheadTests.swift`.
