# WS19: real-Mac verification (Xcode 27.2, iOS 27.2, Apple silicon)

Everything here ran on one Mac: MacBook Pro, Apple M1 Pro (8 cores), 16 GB, macOS 27.0.1 (26A434), Xcode 27.2 (27B52), iOS 27.2 simulators (24B8117), Python 3.13 with torch 2.15 / coremltools 9.0 / timm 1.0.31 in a throwaway venv, Playwright 1.58 (Chromium and WebKit 26.0). Branch `conrad/ws19-mac-verify` on `conrad/integration` (4803a4c). Nothing was signed, uploaded or sent to App Store Connect (`CODE_SIGNING_ALLOWED=NO` throughout), and no secret was used. Run by Claude Sonnet 5.5 (high). Raw outputs are in `docs/results/real-mac-evidence/`, screenshots in `docs/results/real-mac-screenshots/`, helper scripts in `tools/mac/`.

**Simulator and Mac-process numbers below are not iPhone numbers.** The simulator runs the app as an arm64 Mac process on this M1 Pro. They rank builds against each other; they do not predict an iPhone's CPU, memory, launch time or battery.

## Summary

| Item | Result |
|---|---|
| Unit suite, Xcode 27.2, iPhone 17 and iPhone 18 Pro Max (iOS 27.2) | 422 of 422 pass on both. CI on Xcode 26.6 / iOS 26.5 also 422 of 422. |
| Compiler warnings | 2, both in code that already existed. Same 2 in the Release archive. No test-target warnings. |
| Core ML on the Neural Engine | Bundled RoadSurface runs fully on the ANE: p50 0.57 ms per frame (CPU 1.70 ms, GPU 3.06 ms, default `all` 0.86 ms). Max probability difference against a fp32 torch evaluation 0.006 on the ANE and GPU, 0.018 on CPU-only; no argmax flips. |
| **Found: shipped model's input normalization** | The package multiplies all three channels by 1/(255 x 0.229); training divided by 0.229, 0.224, 0.225. On a trained smoke checkpoint this makes real Core ML differ from PyTorch by up to 0.033 in probability with an argmax flip; WS17's converter (`ml/ws17/convert.py`) differs by 0.005 or less with no flip. |
| Unsigned Release archive | 104.55 MB uncompressed, 42.80 MB zipped. `curves.sqlite` is 92.47 MB of it. `us.rydu` is not in the bundle (git-ignored, about 130 MB). |
| 10-minute simulated drive | 578 fixes, 18 spoken warnings, Debug app: CPU averages 21% of one core, memory 54 MB at launch, 89 MB after 3 minutes, flat to the end. |
| Simulated drives (WS18's harness, real `simctl location`) | Old Wire Rd passes as Driver (line), Teen and Passenger (silent); DC and RI routes pass. Haden Rd, the Oklahoma pack and one distance check fail; causes below. |
| **Fixed: `DEVICE=mps bash ml/smoke_test.sh` could not start on a Mac** | `ml/train_multi.py` crashed with "Can't get local object build_dataset_class.<locals>.Roads" (macOS spawns DataLoader workers). Fixed; the MPS run then trained: 129 to 168 s for 5 epochs against 409 to 441 s on the CPU smoke run. |
| Labeling tool in a real browser | Passes in Chromium and WebKit (keys, save, export), screenshots saved. |

## 1. Xcode 27.2 build and full test

Commands (`ios/`, DerivedData in a scratch folder, removed afterwards):

```
xcodebuild build-for-testing -project RydAR.xcodeproj -scheme RydAR -destination 'id=<iPhone 17>' -derivedDataPath <dd> CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=''
xcodebuild test-without-building ... -destination 'id=<iPhone 17>'            -resultBundlePath small.xcresult
xcodebuild test-without-building ... -destination 'id=<iPhone 18 Pro Max>'    -resultBundlePath large.xcresult
```

| | iPhone 17, iOS 27.2 (Xcode 27.2) | iPhone 18 Pro Max, iOS 27.2 (Xcode 27.2) | CI: macos-26 runner, iPhone 17, iOS 26.5 (Xcode 26.6, 17F113, Swift 6.3.3) |
|---|---|---|---|
| Passed / failed / skipped | 422 / 0 / 0 | 422 / 0 / 0 | 422 / 0 / 0 |
| XCTest executed time | 70.9 s | 65.9 s | 152.4 s |
| `engine_handle_cpu_us_per_fix` | 185.8 | 185.0 | 338.8 |
| `power_policy_cpu_us_per_fix` | 0.295 | 0.293 | 0.646 |
| RYDU open / near-550 m p50 / p95 | 6.42 ms / 0.81 / 4.20 ms | 6.02 ms / 0.76 / 1.64 ms | 16.19 ms / 1.08 / 3.77 ms |
| RYDU decode all 13,334 curves | 1,840 ms | 1,338 ms | 2,231 ms |
| RYDU RSS before / after queries | 283 / 288 MB | 343 / 353 MB | 271 / 239 MB |
| 100 nearby lookups, RYDC vs SQLite | 35 ms vs 55 ms | 34 ms vs 54 ms | not in the (truncated) CI log |

All tests were green on first run; nothing was fixed. The test count is 422 (it was 138 when the project started). The CI numbers come from a shared macOS VM, so the speed-ups are mostly the M1 Pro against that VM, not a change in the code.

**Warnings (Xcode 27.2, whole project, clean build, and again in the Release archive):**

1. `ios/RydAR/CurveHaptic.swift:96:106`: 'weak' ownership of capture 'self' differs from implicitly-captured strong reference in outer scope [#ImplicitStrongCapture].
2. `ios/RydAR/SpeechPrompt.swift:35:17`: stored property 'synthesizer' of 'Sendable'-conforming class 'SpeechPrompt' has non-Sendable type 'AVSpeechSynthesizer'.

The CI log keeps only its last 200 lines, so I could not diff these against Xcode 26.6. Both lines predate this work (`git log -L`: 5d196e2 for CurveHaptic, 9f6f943 for SpeechPrompt).

## 2. Core ML on Apple silicon

Tool: `tools/mac/coremlbench` (Swift CLI, `swiftc -O tools/mac/coremlbench/main.swift`). For each `MLComputeUnits` it times load (first and subsequent), the first prediction, 300 steady predictions after 30 warm-up, the Vision path the app uses (`VNCoreMLRequest`, scaleFill), dumps all three heads for 21 fixed 224x224 images, and asks `MLComputePlan` which device each op prefers. Parity: `tools/mac/parity_compare.py`. Images: `tools/mac/make_parity_images.py` (seeded) plus WS18's seven in `ml/parity/images`.

There is no PyTorch checkpoint for the shipped model (`ml/runs/roadsurface.pt` is git-ignored) and no `conrad/integration-cleared-model` branch yet, and `conrad/ws17-dash-model` carries no new package, only converters. So I measured four packages:

- **bundled**: `ios/RydAR/RoadSurface.mlpackage` (5.70 MB, compiles to 5.72 MB `.mlmodelc` in 86 ms).
- **candidate-small / conv_medium / hybrid_medium**: the WS17 architecture (`RoadNet` on `mobilenetv4_conv_small`, `_conv_medium`, `_hybrid_medium`) with random weights, converted by WS17's `ml/ws17/convert.py` (`tools/mac/make_candidate.py`). Random weights say nothing about accuracy. They test whether the conversion runs, places on the ANE, matches PyTorch and how fast it is.

Latency per frame, milliseconds, p50 (p95), raw `MLModel.prediction`:

| Package (size) | CPU only | CPU + GPU | CPU + ANE | all (the app's setting) |
|---|---|---|---|---|
| bundled (5.7 MB) | 1.70 (2.04) | 3.06 (6.14) | **0.57 (0.92)** | 0.86 (1.04) |
| candidate small (5.7 MB) | 1.69 (1.92) | 3.18 (5.41) | **0.43 (0.59)** | 0.47 (0.60) |
| candidate conv_medium (17.6 MB) | 5.30 (25.4) | 4.46 (6.21) | **0.85 (1.54)** | 1.43 (2.56) |
| candidate hybrid_medium (20.4 MB) | 6.79 (8.68) | 5.13 (6.83) | **1.01 (1.34)** | 2.14 (3.52) |

Load and first-prediction cost for the bundled model: first `MLModel(contentsOf:)` takes 99 ms on CPU, 156 ms GPU, 632 ms ANE, 394 ms with `all`; later loads take 18 to 19 ms (ANE) because the compiled ANE program is cached. The first GPU prediction takes 2.4 s (Metal shader compile; 0.3 to 0.8 s for the others), the first ANE prediction 4.9 ms. The Vision path (what the app does) runs 0.57 ms on ANE, 0.57 ms with `all`, 1.67 ms CPU, 4.0 ms GPU for the bundled model. On this Mac `cpuAndNeuralEngine` is faster than the default `all` for every package (the plan splits some work across the GPU); at a few frames per second this does not matter, so the app setting is left alone.

**ANE op support.** `MLComputePlan` puts 104 ops of the bundled model on one plan: 78.8% of the estimated cost on the Neural Engine and 21.2% on the CPU. The six CPU ops are the input and output edges: `mul` and `add` (image scale and bias), and four `cast` ops (fp16 conversions). Every conv (46), relu (30), linear (4), softmax (3), add (10), reduce_mean, reshape, sigmoid_hard and thresholded_relu is ANE-supported. For all three random-weight candidates every op, including MobileNetV4's hybrid attention blocks, reports the ANE as preferred and supported; there are no unsupported ops. The hybrid model's first ANE load takes 2.0 s against 0.4 to 0.6 s for the convolutional ones, which is the only ANE penalty visible here.

**Numeric parity**, maximum absolute probability difference across 21 images and each head (material / friction / uneven), argmax flips in brackets:

| Package vs reference | CPU only | CPU + GPU | CPU + ANE | all |
|---|---|---|---|---|
| bundled vs fp32 torch evaluation of its own ops (`ml/coreml_ref.py`, WS17) | .0151 / .0179 / .0100 (0) | .0004 / .0046 / .0009 (0) | .0023 / .0063 / .0019 (0) | same as ANE (0) |
| candidate small vs PyTorch | .0018 / .0011 / .0017 (1 *) | .0009 / .0004 / .0006 (0) | .0017 / .0018 / .0021 (1 *) | same as ANE |
| candidate conv_medium vs PyTorch | .0099 / .0157 / .0058 (0) | .0017 / .0023 / .0023 (0) | .0031 / .0029 / .0034 (0) | same as ANE |
| candidate hybrid_medium vs PyTorch | .0001 / .0001 / .0002 (0) | .0001 / .0001 / .0001 (0) | .0002 / .0002 / .0004 (0) | same as ANE |

* The one flip is a flat gray image whose top two classes differ by 0.0006 in the reference (a tie), not a real disagreement. CPU-only differs more from fp32 than the ANE for the bundled model because the Mac CPU path accumulates in fp16.

**Finding: the shipped package's normalization differs from training.** Reading the package's first ops: `mul(image, 0.017124753)` and `add` of the bias `[-2.1179, -2.0357, -1.8044]`. The scale is 1/(255 x 0.229) for all three channels, but training divided by std 0.229, 0.224, 0.225 (`ml/convert_coreml.py` passes a single scale; WS17's notes in `ml/ws17/convert.py` describe it). So green is scaled 2.2% and blue 1.7% too low. On the trained smoke checkpoint from section 5 the old converter gives, against PyTorch, max probability differences of 0.026 / 0.033 / 0.013 (CPU: 0.026 / 0.032 / 0.012) with one argmax flip on the 21 images, and `ml/check_coreml.py` fails its own 0.02 tolerance (0.0128 / 0.0210 / 0.0218 on 8 random images); WS17's `convert.py` on the same checkpoint gives 0.0013 / 0.0009 / 0.0018 on the ANE (0.0026 / 0.0040 / 0.0049 on CPU) and no flip (`tools/mac/checkpoint_parity.py`, `ckpt-old.json`, `ckpt-new.json`). I did not change `convert_coreml.py` or the shipped package; the fix is to reconvert with `ml/ws17/convert.py`, which WS17 already wrote. How much it changes accuracy is not measured here.

## 3. Release archive, launch, memory, lookup, 10-minute drive

**Unsigned archive** (`xcodebuild archive -scheme RydAR -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO`, 43.5 s): Release builds with `-O`, whole-module, `dwarf-with-dsym`, arm64 only, minimum iOS 17.0, SDK 27.2, version 1.0.0 (5). The app is not signed (`codesign`: "code object is not signed at all"), as intended. App Store thinning and the real download size need your signed export; the zipped Payload below is the unsigned proxy.

| Part | Size | Zipped |
|---|---|---|
| `curves.sqlite` (Arkansas road data) | 92.47 MB | 32.96 MB |
| `RoadSurface.mlmodelc` | 5.72 MB | 5.25 MB |
| `curves.rydc` (compact Arkansas file) | 4.02 MB | 3.65 MB |
| executable and frameworks (arm64, 2.1 MB; `__TEXT` 1.77 MB) | 2.12 MB | 0.85 MB |
| Live Activity extension | 0.10 MB | 0.02 MB |
| localizations (en, es), assets, JSON, other | 0.13 MB | 0.04 MB |
| **Total** | **104.55 MB (24 files)** | **42.80 MB** (200 MB cellular-download prompt limit: 157 MB of headroom) |

dSYMs: 11 MB app, 1.3 MB extension (not shipped). The bundle holds both `curves.sqlite` and `curves.rydc`; the compact file is 4.3% of the SQLite file, so dropping the SQLite copy would take the app to about 12 MB, but only if the compact path ships on by default (a product decision, not made here). The measured archive has no `us.rydu`: the whole-US file is git-ignored, about 130 MB, and would roughly triple the unzipped size.

**Launch, memory and CPU** (WS18's `PerformanceUITests` at `f82397f`, iPhone 17 simulator, iOS 27.2, five launches / three screen tours):

| | Release app | Debug app |
|---|---|---|
| `XCTApplicationLaunchMetric(waitUntilResponsive)` | 4.42 s average (3.99 to 5.27) | 3.75 s |
| Peak physical memory during a Home, Map, Settings tour | 98.2 MB average (86.4 to 119.5) | 82.1 MB |
| Absolute physical memory | 64.6 MB | 56.0 MB |
| CPU time for the 8 s tour | 1.61 s | 1.54 s |
| Instructions retired | 8.14 billion | 8.07 billion |

The launch metric on a simulator includes the test runner's own waiting, and Release came out slower than Debug, so this number is a ceiling for the harness and not a launch time to quote; use Instruments' App Launch on a phone (see `docs/maintainers/mac-checklist.md`).

**10-minute simulated drive** (CPU, memory, energy): Debug app (the drive hooks that fill in course and speed accuracy exist only in Debug builds, see section 4) on the iPhone 17 simulator, Haden Rd back and forth four times (`tools/mac/make_long_gpx.py`, 600 waypoints at 14.35 m/s), the app handled 578 fixes over 597 s and spoke 18 warnings. `tools/mac/profile_process.py` sampled the app process with `top` every 2.3 s (297 samples):

| | |
|---|---|
| CPU, percent of one core | mean 21.1, median 20.0, p95 29.4, max 49.5 (first 60 s: 22.5, steady state: 20.9) |
| Resident memory | 54 MB at launch, 68 MB at 60 s, 88 to 90 MB from 160 s to the end of the drive, 57 MB after the trip ended |
| `top` POWER column (a CPU-derived Mac score) | tracks CPU exactly, so it adds nothing; real energy needs a phone |

The test harness polls the app's accessibility tree every 0.7 s, which costs CPU a real drive does not pay, so 21% overstates a real trip. Memory is flat after the first three minutes: no growth over the next seven. I did not run `xctrace`; `top` was enough for these three columns, and Energy Log templates only work on a device.

**Lookup latency** (existing tests, fixture and bundled files): see the RYDU and RYDC rows in section 1. The whole-US `us.rydu` is not available yet, so the 13,334-curve test fixture was used.

## 4. Simulated drives on a real simulator

WS18 (`conrad/ws18-mac-ci`) already built the UI-test harness: an XCUITest target and `tools/ci/sim_host_agent.py`, which plays a GPX with `xcrun simctl location <udid> start --speed=S --interval=1`, and a DEBUG-only probe that records every spoken line. I ran it unchanged on Xcode 27.2 and iOS 27.2 at two heads (`f82397f`, then `6b0ca3b`, extracted to a scratch folder; not part of this PR) because it is the only way to tap Start trip and choose Driver, Teen or Passenger. The harness compares what the app spoke with `GPXReferenceTests`' answer for the same route.

| Drive (iPhone 17, iOS 27.2) | Head f82397f | Head 6b0ca3b |
|---|---|---|
| Old Wire Rd as Driver, "Slow to 11 mph for the curve ahead." | pass | **fail**: line correct, distance 160 m vs 110 m (tolerance 32 m) |
| Old Wire Rd as Teen driver (same line, no camera) | pass | pass |
| Old Wire Rd as Passenger (silent) | pass | pass |
| DC Morrow Dr, DC Sycamore St, RI Billington Ave, RI Poppin John Ln | fail: "Start trip never became enabled", coverage text "only has curve data for Arkansas" | pass x4 |
| Haden Rd, four curves | fail | fail |
| Oklahoma downloaded pack, then drive | fail: `statePackPrompt` never appeared | fail, same |

- **The four DC/RI failures** were the harness not passing the offline-US launch flag; WS18's later commit fixed them and they pass on Xcode 27.2.
- **Haden Rd** differs in both runs: the app speaks "Slow to 17 mph", "Curves ahead for the next 550 feet, keep it under 10 mph.", 13, 12; the engine reference expects "Slow to 10 mph", 17, 13, 12 (the fixture README lists those four lines). I ruled out the playback speed: `simctl location start --speed=15 --interval=1` on this simulator emits one fix per waypoint per second, so a route with waypoints 10 m apart (Haden's) moves at 10 m/s while Core Location reports 15 m/s. Resampling the route to 15 m steps (`tools/mac/make_long_gpx.py --step 15`) gives 14.3 to 15.7 m between fixes, and the lines are still the same wrong ones. What differs is the engine's input: the simulator's course values differ from the bearing between consecutive fixes by more than 10 degrees on 17 of 168 fixes, and the app first matches the gentler curve 007-517-1495 at 250 m and then groups. I did not trace it further; it is a question for WS18 and the engine owners (a real drive will tell, but the grouped line is also a valid warning).
- **Old Wire Driver distance** changed between runs on identical code, so a 32 m tolerance is too tight for live playback, whose start phase varies; the spoken line was the contract line both times.
- **Oklahoma pack**: the app fetched `manifest.json` from the local server (HTTP 200 in the pack server log) and then never showed the prompt. Not diagnosed.
- The spoken-line list comes from the harness's probe, not from audio. Speech works in the simulator but is not captured.

Screenshots (`docs/results/real-mac-screenshots/`, 640 px JPEG, English and Spanish, light and dark, 14 screens each from onboarding to debrief, on iPhone 17 `iphone17/` and iPhone 18 Pro Max `iphone18promax/`; `drives/` has the end-of-drive screen for each route and mode). The tour passes 4 of 8 variants on each phone. The four largest-text variants fail in the harness before any screenshot: `allowLocation` is not in the accessibility tree at the largest accessibility size without scrolling, so the harness cannot press it. Largest-text Home screenshots taken with `simctl` are described under "UI flows" below.

One cosmetic thing visible in `en-light/12-drive-warning.jpg` and `es-dark/12-drive-warning.jpg`: the red warning banner is an overlay over the top of the drive screen and the "Camera off" status line shows through it. It is the design (`DriveScreen.swift` overlay), but the banner is not opaque, so the covered text reads as ghosting.

### UI flows on Xcode 27.2 (WS18 harness, iPhone 17, head 6b0ca3b)

15 tests from `FirstLaunchUITests`, `ModesAndSettingsUITests`, `PacksAndOfflineUITests` and `AudioAndLifecycleUITests` (`StudyModeUITests` needs a study build and was not run): 10 pass, 5 fail.

- **Pass:** the driver gate offers Driver, Teen driver and Passenger and needs one chosen; each of the three modes starts a trip; the largest accessibility text keeps the actions reachable; the Spanish interface; Home button then reactivation keeps the trip alive (background and foreground); an audio interruption while a warning is spoken shows the "Audio interrupted." banner; onboarding relaunch and the denied-location link; the whole-US file makes packs unnecessary; without the flag Washington is outside coverage.
- **Fail, element not in the accessibility tree:** `allowLocation` (first launch) and `treadSetting` (Settings). Both rows sit below the fold and the harness does not scroll to them; `statePackPrompt` (also in the drives) is missing for the same suspected reason or a real timing problem, not diagnosed. These look like iOS 27 lazy-view behaviour meeting a harness that has no scroll step, and they explain the largest-text tour failures too. I did not confirm it in the app.
- **Fail, audio:** `audioBanner` never appeared after the injected "audio unavailable" notice, and "the trip ended after an audio interruption or route loss" (`pauseTrip` was missing). In the failure dump of the first one the drive screen was in its Paused state ("Trip paused", button reads "Resume"), so a hidden injection button may have been tapped next to Pause; I did not diagnose it. The interruption-while-speaking test, which uses a launch flag and no tap, passes.

Large-text and Spanish Home screens without the harness (`xcrun simctl ui <udid> content_size accessibility-extra-extra-extra-large`, `-AppleLanguages (es)`, preset onboarding by launch arguments, `simctl io screenshot`) are in `docs/results/real-mac-screenshots/simctl-large-text/`.

## 5. ML on Apple silicon, labeling tool

**MPS smoke test.** `DEVICE=mps bash ml/smoke_test.sh` (data in a scratch folder: 5,400 RSCD images, 701 RTK frames, 5 epochs, batch 32, 3 workers). **It could not run on macOS before this PR**: `ml/train_multi.py` builds its dataset class inside a function, and macOS starts DataLoader workers by spawn, which pickles the class by name: `AttributeError: Can't get local object 'build_dataset_class.<locals>.Roads'` (log in `real-mac-evidence/ml-mps`). Fix on this branch: the class is now cached (`functools.cache`), named `Roads` in the module and found through a module-level `__getattr__`. The 26 `ml/tests` still pass. After the fix:

| Run | MPS, 5 epochs (train seconds) | Per epoch | CPU smoke run (`smoke-test.md`, a Linux x86 box) | Speed-up |
|---|---|---|---|---|
| r1 RSCD, no augmentation | 167.9 s | 28 to 37 s | 416.5 s (83 s) | 2.5x |
| r2 RSCD, strong augmentation | 129.1 s | 24 to 30 s | 409.1 s (82 s) | 3.2x |
| r3 RSCD + RTK, strong, balanced | 158.4 s | 30 to 36 s | 440.6 s (88 s) | 2.8x |

The script took 705 s up to the Core ML step (r3 done at 631 s), against 870 s at the same point on the CPU run. The CPU baseline was a different machine (the speed-ups combine MPS and a faster CPU). Final-epoch RSCD material accuracy 0.881 / 0.797 / 0.735 for r1 / r2 / r3; these are smoke numbers and differ from the CPU run's (0.868 for r1) because MPS and the data order are not bitwise reproducible. They are not Arkansas results.

The script's last step, `ml/check_coreml.py`, **exits 1 on a real Mac** (its first run with a real Core ML runtime): parity 0.0128 / 0.0210 / 0.0218 against the 0.02 tolerance. That is the normalization finding in section 2, not a regression of the pipeline; the structure checks (input, outputs, labels) pass. I left the script and `convert_coreml.py` as they are.

**Labeling tool in a real browser.** `tools/mac/label_browser_smoke.py` starts `ml/labeling/label_server.py` on a free port with four synthetic frames, drives the page with Playwright (keys 1/q/a Enter, 2/w/d Enter, 1/q/s Enter, then Shift+E to export), screenshots each stage and checks `labels.jsonl` and `labels.csv`: Chromium (Playwright's build) passes, WebKit 26.0 (Safari's engine) passes, no page errors. Screenshots: `real-mac-screenshots/label-tool-*.png`. I did not open Safari.app (its window would take over your screen) and `safaridriver` needs `sudo safaridriver --enable`; WebKit stands in for it.

## 6. What changed in the repository

- `ml/train_multi.py`: the macOS DataLoader pickling fix (section 5).
- `tools/mac/`: `coremlbench/main.swift`, `parity_compare.py`, `make_parity_images.py`, `make_candidate.py`, `checkpoint_parity.py`, `make_long_gpx.py`, `profile_process.py`, `label_browser_smoke.py`.
- `docs/results/real-mac.{md,json}`, `docs/results/real-mac-evidence/`, `docs/results/real-mac-screenshots/`, `docs/maintainers/mac-checklist.md`, a section for `docs/CONRAD_RESULTS.md`.
- No app source was changed. WS18's branch has its own `docs/maintainers/mac-checklist.md` (not on `conrad/integration` yet); when both land, keep this one and merge any lines WS18 still needs.

## Reproduce

```
bash: swiftc -O tools/mac/coremlbench/main.swift -o /tmp/coremlbench
      /tmp/coremlbench ios/RydAR/RoadSurface.mlpackage --out bundled.json --images <dir> --iters 300 --warmup 30
      python3 tools/mac/parity_compare.py --images <dir> --bench bundled.json --package ios/RydAR/RoadSurface.mlpackage --coreml-ref ml/coreml_ref.py --out parity.json   # ml/coreml_ref.py is on conrad/ws17-dash-model
      python3 tools/mac/make_candidate.py --ml-dir <ml dir with ws17/convert.py> --out <dir> --images <dir>
      DATA=<dir> OUT=<dir> DEVICE=mps PY=<venv python> bash ml/smoke_test.sh
      python3 tools/mac/label_browser_smoke.py --out docs/results/real-mac-screenshots --browser webkit
```
