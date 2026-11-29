# WS6: pilot study mode, measured results

There is no real study data. Every statistical number here is from synthetic data made under stated assumptions. It shows that the logging code behaves and the analysis recovers an effect it was told about. It says nothing about whether warnings change driving.

Machine-readable copy: [ws6-study-mode.json](ws6-study-mode.json). Protocol: [../STUDY_PROTOCOL.md](../STUDY_PROTOCOL.md).

## 1. Swift study logic on Linux

| check | result | command |
|---|---|---|
| New study XCTests (assignment, settings, CSV, store, recorder, muting, engine) | 17 passed, 0 failed | `tools/study/linux-swift/run_tests.sh` |
| Matcher output with study hooks versus origin/main, 96 simulated drives | 3,215 fix updates, byte-identical (sha256 `f10f5377...e5f8932`) | `tools/study/linux-swift/trace_diff.sh` |

Swift 6.0.3 on Ubuntu 24.04. The scratch package compiles the real TripEngine.swift, PassLog.swift, SQLiteCurveStore.swift, Screening.swift, StudyModel.swift and StudyStore.swift against small shims for CoreLocation, CoreMotion, and UIKit. It does not compile any SwiftUI file and does not run the existing ~138 XCTests (they need AVFoundation, UIKit views and more). Those, and the SwiftUI screens, still need `xcodebuild test` on the Mac.

The trace compares prompt, spoken line, matched curve, confidence, streak, junction flag, look-ahead, distance, completed passes, advisory notice and warning, and prompt speed for every fix.

## 2. Analysis code (synthetic data)

| check | result | command |
|---|---|---|
| pytest suite | 12 passed | `python3 -m pytest tools/study -q` |
| Injected effect recovery | see below | `python3 tools/study/validate_analysis.py --sims 200 --boot 300 --out docs/results/ws6-analysis-validation.json` |

200 synthetic studies per effect size, 12 drivers each, primary outcome (entry speed minus advisory on warned passes), true effect -3 mph or 0:

| quantity | value |
|---|---|
| bias of the within-curve estimate | -0.016 mph |
| RMSE | 0.463 mph |
| 95% coverage, driver-clustered CR1 t | 97.0% |
| 95% coverage, driver bootstrap | 90.5% |
| 95% coverage, trip-clustered CR1 t | 73.5% |
| zero-effect false positives, driver-clustered CR1 t | 3.0% |
| detection at -3 mph, driver-clustered CR1 t | 100.0% |

Finding: the trip-clustered interval is too narrow when drivers respond differently to warnings (assumed spread 1.5 mph), covering only 73.5%. The analysis therefore uses the driver-clustered interval as primary. With 12 drivers the percentile bootstrap is a little narrow (90.5%).

One example run, injected -3 mph, seed 1: within-curve estimate -3.41 mph, driver-clustered 95% CI [-4.06, -2.76], 1436 passes. Report and plots: [ws6-synthetic-example/](ws6-synthetic-example/study_report.md), labeled synthetic.

## 2b. End to end: app to CSV to analysis

`ios/RydARTests/StudyEndToEndTests.swift` drives the real TripEngine (matcher, speech boundary, pass log, study recorder, store, CSV export) along the repo's GPX fixtures with the bundled curve database:

- Old Wire Rd (`fixtures/old-wire-approach.gpx`), one trip warnings on and one muted: the shared sentence is spoken only when on, muted speaks nothing and plays no haptic, the CSV has the app's exact header and four rows (the route also takes in curve 007-2-4), muted passes carry `warning_triggered=1` and the same warning distance as the on pass, and the ordinary pass log still records the muted pass.
- Haden Rd (`fixtures/haden-rd.gpx`, four curves): four simulated drivers, eight randomized trips each, and a simulated driver who eases off 2.0 m/s for 18 s after hearing a warning (a closed loop through the app's own speech output; muted trips never trigger it). The CSVs go to `build/study-e2e/`.
- `python3 tools/study/check_e2e.py build/study-e2e` validates those files against the app's contract and runs `analyze_study.py` on them. In the Linux run it estimated `-4.31` mph (driver-clustered 95% CI [-5.25, -3.36], 128 passes, 4 drivers) against an injected 4.47 mph. This checks the pipeline, not a study result. The Linux-exported CSVs are committed in `tools/study/fixtures/e2e/`, so `python3 -m pytest tools/study -q` (14 tests) covers the chain without a Mac. In CI the macOS job uploads its own CSVs and a `study-e2e` job analyzes them.
- Finding: in the Haden run the counterfactual warning distance differs between arms (for example 144 m on versus 196 m muted on the first curve) because the existing personalization learns "late" from muted passes and moves the warning earlier. The balance table reports it. Freezing personalization during study trips is a follow-up.

## 3. Power

`python3 tools/study/power_analysis.py --sims 200 --out docs/results/ws6-power.json`. Residual sd 3.90 mph and intra-trip correlation 0.066 come from a large simulated draw. They are consequences of assumed variance components in tools/study/synth_study.py, not measurements. The full grid, with a closed-form cross-check, is in the protocol (section 7) and ws6-power.json. Rerun it with variance estimated from the first five real drivers.

## 4. Not measured

- Anything about real driving, real warning effects, or real GPS error. No device has run this code.
- App behavior on a phone: SwiftUI rendering, share sheet, backup exclusion on iOS, audio and haptics suppression on hardware. Linux tests cover the muting at the engine boundary (no speech call, no haptic call), not the speaker.
- Runtime of the existing ~138 iOS XCTests with this change.
