# Conrad Challenge engineering results

Everything below was measured by a committed script or a CI run; each row names the PR that holds the code, the results file, and the command that reproduces it. Nothing here is an estimate unless it says so. **Nothing is merged to main.** The build to test is branch `conrad/integration` (all workstreams merged, nationwide on by default; it has no PR because it contains the temporary CI workflow). This document lives on its own branch: the results files, scripts and commands it cites exist on the PR branches listed below (and on `conrad/integration`), not on main, until those PRs land.

> **Before merging any conrad/* branch to main:** delete `.github/workflows/conrad-temp-macos.yml`. It is a temporary workflow that exists only to borrow free GitHub macOS runners for this push.

## Pull requests

| WS | PR | Branch | Topic |
|---|---|---|---|
| 1 | #12 | conrad/ws1-compact-format | Compact curve format (RYDC) |
| 2 | #11 | conrad/ws2-radius-accuracy | Robust radius fit, guard, advisory-sign validation tool |
| 3 | #13 | conrad/ws3-nationwide | OSM pipeline, 51 state packs, multi-state app support |
| 4 | #7 | conrad/ws4-counts | One generated source of truth for counts, national/state pages |
| 5 | #10 | conrad/ws5-surface-model | Multi-dataset training, Kaggle runs, labeling tool, licenses |
| 6 | #9 | conrad/ws6-study-mode | Opt-in pilot study mode + analysis |
| 7 | #8 | conrad/ws7-security | Pass API / App Attest audit and fixes, SECURITY.md |
| 9 | #15 | conrad/ws9-web-redesign | Website redesign and audit |
| 17 | #25 | conrad/ws17-dash-model | Dash camera model comparison, calibrated Core ML and cleared-only backup; merged into integration |
| 19 | #27 | conrad/ws19-mac-verify | Real-Mac verification (Xcode 27.2, Core ML on the ANE, Release archive, drives, MPS); merged into integration |
| - | - | conrad/integration | All of the above merged (test this build); no PR |

PR #14 was opened by mistake (it carried only the temporary CI workflow) and is closed.

## CI evidence

The temporary workflow runs xcodebuild build+test (unsigned, iOS Simulator) on a GitHub macOS runner, plus Python, web and Lighthouse/axe jobs. Its first run on unmodified main found a real defect: `TripEngineTests.swift` did not compile on Xcode 26.6 (missing `import CoreLocation`). It was fixed and the fix is on every branch.

| What | Run |
|---|---|
| Integration, final | https://github.com/aravhawk/RydAR/actions/runs/46232141485 (commit d88c596: macOS 189 iOS tests, 0 failures; study e2e, Python, web, Lighthouse+axe all green) |
| Integration, earlier merge | https://github.com/aravhawk/RydAR/actions/runs/46228719056 |
| Baseline: unmodified main + workflow, 138 original iOS tests (WS5 branch run, ml-only changes) | https://github.com/aravhawk/RydAR/actions/runs/46230856120 (138 tests, 0 failures) |
| WS3 (PR #13), iOS + Python + Web green | https://github.com/aravhawk/RydAR/actions/runs/46229274264 |
| WS4 (PR #7), web + python green | https://github.com/aravhawk/RydAR/actions/runs/46225710696 |
| WS6 (PR #9), 157 iOS tests, 0 failures, study e2e job | see PR #9 checks (commit 252d4be) |
| WS8 (PR #8), macOS XCTest 139 tests, 0 failures | see PR #8 checks (commit 9bc8b37) |
| WS1, WS2, WS9 | see each PR's checks |

What a green macOS job verifies: the app and all unit tests compile and pass on the simulator, including the original suite. What it does not verify: real-device behaviour, sensors, Core ML on device, camera, App Attest on hardware, App Store signing.

## Test counts

| Suite | Count | Result |
|---|---|---|
| iOS XCTest, original suite | 138 | 0 failures (macOS runner, run 46230856120) |
| iOS XCTest, integration (original + compact store, state packs, study, e2e, others) | 189 | 0 failures (run 46232141485) |
| Web (node --test) | 83 (was 29) | pass |
| Python tools/ml/study/stats | see each PR | pass in the Python CI job |

## WS1: compact curve format (PR #12)

Files: `docs/results/ws1-compact-format.{md,json}`, `tools/compact/`, `tools/replay/`. Reproduce: `bash tools/replay/run_all.sh` (about 50 minutes on 4 cores).

| Metric | Result |
|---|---|
| Old curves.sqlite (168,357 rows) | 92.47 MB (33.04 MB gzip -9) |
| Compact pack, 1.0 m tolerance (bundled) | 4.02 MB (3.65 MB gzip -9), 153,309 curves, 26.2 bytes/curve (23x smaller) |
| Compact 0.5 m / 0.25 m | 5.34 MB / 6.03 MB |
| Same payload as SQLite BLOB rows | 7.39 MB (1.84x the binary) |
| Reconstruction error vs original geometry, all curves (1.0 m build) | mean 0.79 m, p95 0.99 m, max 1.01 m |
| Warning equivalence, 10 GPX fixture drives | 100% identical |
| Warning equivalence, 4,000 synthetic drives (1.0 m pack) | 96.17% identical sequence, 96.85% same curves warned |
| Same at 0.5 m / 0.25 m | 97.45% / 98.60% identical |
| Lookup p50/p95, near-point query (Linux, release) | old 410/1263 us, compact 53/273 us |
| Viewport query | old 12.2 ms, compact 0.26 ms |

The 153 differing drives at 1.0 m are each classified in the results file (spoken-distance rounding boundary 40, one-fix timing shift 27, grouped-warning differences 46, neighbouring bend named 20, different curve warned 14, other 6). 15,048 rows that the app's `canWarn` rejects are not stored. Simulator/device latency and memory are not yet measured (XCTest `measure` tests are ready).

## WS2: radius accuracy (PR #11)

Files: `docs/results/ws2-radius-accuracy.{md,json}`, `tools/radius_fit.py`, `tools/advisory_validation/`. Reproduce: `python3 -m pytest tools/tests -q`, `python3 tools/tests/sensitivity_eval.py`, `python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite`.

Speed MAE in mph on the synthetic sweep (rmin = shipped method):

| Slice | rmin | fit | fit_guarded (production) |
|---|---|---|---|
| Realistic domain (n=1,850) | 2.72 | 1.06 | 1.24 |
| Whole production domain (n=5,801) | 3.60 | 2.63 | 2.89 |
| R < 50 m | 2.29 | 2.72 | 2.37 |
| 40 m vertex spacing | 8.63 | 7.82 | 8.20 |
| 3 m noise | 15.18 | 11.80 | 14.59 |

Guard: keep rmin when the radius is under 50 m, when the fit is more than 2.5x rmin, or when the fit is degenerate/noisy; never lower than rmin; cap 600 ft. Full database (168,345 usable curves): the guard changes 20.5% of spoken speeds (34,499), all raised, none lowered, largest raise +12 mph, 2,274 change by 5 mph or more, highest spoken speed 34 mph. The unguarded fit changes 74.2% with a +113 mph worst case, which is why it is not used. Default stays rmin; the guarded method is selected with `--radius-method fit_guarded`.

Real-world check (New Zealand Crash Analysis System posted advisory speeds from Kaggle, CC BY 4.0, 641 sites, OSM geometry): MAE rmin 12.8, fit_guarded 11.3 mph; paired reduction 1.52 mph (95% CI 1.36 to 1.68). All methods sit about 10 mph below the posted sign. The check cannot tell whether that is the formula's deliberate conservatism or radius error. **No Arkansas sign photos exist yet**; the CSV/EXIF/validation workflow in `tools/advisory_validation/` is ready for the team to fill. The example CSV there is fake and labeled as such.

## WS3: nationwide pipeline (PR #13)

Files: `docs/results/ws3-nationwide.{md,json}`, `data/state-manifest.json`, `data/county-counts.json`, `docs/NATIONWIDE.md`. Reproduce: `python3 tools/osm/build_state.py AR && python3 tools/osm/validate_arkansas.py`, `python3 tools/osm/run_all.py`, `python3 tools/osm/make_packs.py && python3 tools/osm/make_manifest.py && python3 tools/osm/report.py`.

OSM versus the Arkansas GIS curves (a curve matches when at least 50% of its length is within 15 m of the other source's curves):

| Measure | Result |
|---|---|
| GIS app-eligible curves found in OSM (recall) | 61.6% (154,823 GIS vs 244,655 OSM curves) |
| OSM curves confirmed by GIS | 39.5% |
| Same app quality filter on both sides | 27.0% recall, 53.7% confirmed (77,144 OSM curves) |
| Recall for tight GIS curves (under 300 ft / 150 ft) | 65.0% / 68.7% |
| Radius agreement, 95,340 matched pairs | median abs diff 13.8 ft (9.5%); 51.7% within 10%, 75.5% within 20% |
| Radius agreement, filter on both sides (41,735 pairs) | 8.1 ft, 65.7% within 10%, 85.8% within 20% |
| Surface agreement | 93.4% where OSM has an explicit tag (n=17,118) |

Nationwide build: all 50 states and DC; 15,593,043 curves in total, 6,734,114 app-eligible, 16,539,373 ways; slowest state (CA) 429 s, peak memory 6.5 GB. 51 RYDC packs total 246,911,237 bytes (246.9 MB; largest CA 29.2 MB; 31.9 to 43.5 bytes/curve; AR 2.98 MB vs 43.2 MB as SQLite). SQLite packs for all states would be 3.80 GB. Decision from these numbers: bundle Arkansas, ship every other state as an on-demand pack verified by size and sha256 (a national file at 246.9 MB is far above the 50 MB break-even). Per-county counts: 3,144 counties.

App side: `rydar.multiStateCoverage` (one constant, `MultiStateFlag.defaultEnabled`) switches the trip gate, store, Settings road-data section, and US-wide copy; "Outside coverage" stays for gaps. **On `conrad/integration` it is ON.** The pack download host is not configured (`StatePackManager.defaultManifestURL` is nil on purpose), so no network request is made until Arav sets one.

Not done: a replay of a non-Arkansas state through the app engine, and a UI pass with a real pack download.

## WS4: counts (PR #7)

Files: `docs/results/ws4-counts.{md,json}`, `web/content/stats.json`, `tools/stats/`. Reproduce: `python3 tools/stats/generate_stats.py --check`, `cd web && npm run build && npm run check:seo && npm test`.

The old site number 153,328 was not a county-class filter. Path: 168,357 rows minus 1,186 closed loops, 154 ramp/circle/connector designs, 723 radius under 50 ft and 11,471 sparse-vertex rows leaves 154,823 flag-free rows; minus 1,495 Private-class rows gives the old 153,328 (the four public geojson files, verified id by id); minus 19 Ramp-class rows (all in Miller County, which the app's `canWarn` refuses) gives **153,309**. A curve is now defined as a bend that passes the app's own `canWarn`. The site, README and `llms.txt` read one generated `stats.json`, and `check:seo` fails on any hand-typed count that disagrees. National total in the generated file: see `web/content/stats.json` (Arkansas is counted from the state GIS file; every other state is OpenStreetMap, and the pages say so). The two sources are not like-for-like: the same filter on OSM Arkansas gives 77,144.

## WS5: road-surface model (PR #10)

Files: `docs/results/ws5-surface-model.{md,json}` (20-epoch, headline), `ws5-surface-model-8ep.*`, `ws5-dataset-licenses.md`, `ml/kaggle/`. Reproduce: `python3 ml/kaggle/build_script.py`, run on a Kaggle T4 (Internet on), then `python3 ml/kaggle/summarize.py`. Seed 17, one run per experiment, CIs are 95% cluster bootstraps. The RSCD split is by capture day (44 train, 9 validation, 9 test days).

| Held-out RSCD days (material / friction / uneven) | |
|---|---|
| e1 RSCD, no augmentation | 0.906 / 0.802 / 0.772 |
| e2 RSCD, strong augmentation | 0.906 / 0.785 / 0.793 |
| e3 RSCD+RTK, strong augmentation | 0.904 / 0.769 / 0.800 |
| Official later-month sequences, e2 vs shipped model | material 0.918 vs 0.879; friction 0.693 vs 0.717; uneven 0.802 vs 0.705 |

Cross-dataset: RSCD-trained models scored 0.725 (e1) and 0.750 (e2) zero-shot on the RTK dataset (701 images, Brazil), against 0.715 for always guessing paved; both confidence intervals include that baseline. Training on RTK alone scored 0.566 on RSCD days, below always-paved. **None of this is Arkansas accuracy**: no labeled Arkansas data exists. The labeling tool (`ml/labeling/`) and Arkansas eval script (`ml/eval_arkansas.py`) are ready.

**License finding (needs a decision):** the dataset authors' own site (thu-rsxd.com) states RSCD is CC BY-NC for academic research only. The shipped `RoadSurface.mlpackage` was trained on RSCD, so its license basis for a free App Store app is unsupported. Only RTK (CC BY 4.0) is cleared. Options: obtain written permission from the authors, retrain on cleared data (e.g. Arav's own labeled Arkansas video), or ship without a learned model. I did not change the shipped model.

## WS6: study mode (PR #9)

Files: `docs/results/ws6-study-mode.{md,json}`, `docs/STUDY_PROTOCOL.md`, `tools/study/`. On macOS CI: 157 tests, 0 failures (17 study tests, 2 end-to-end). The end-to-end chain (real trip engine on GPX fixtures, warnings on vs muted, CSV export, then the analysis script) recovered an injected effect of 4.47 mph as −4.31 mph with a driver-clustered interval excluding zero. **All study statistics are synthetic; there is no real study data.** Known issue: the per-driver timing memory learns from muted passes, so the counterfactual warning distance differs between arms (for example 144 m vs 196 m on one curve). The analysis reports this in its balance table; freezing that learning during study trips would fix it but changes shipping engine behaviour, so it is not done.

## WS7/WS8: security (PR #8)

Files: `SECURITY.md`, `docs/results/ws7-security.{md,json}`. Reproduce: `cd web && npm ci && npm run check && npm test && npm run measure:security`. Web tests 29 before, 83 now; `npm audit`: 0 vulnerabilities. 18 findings, all documented with tests. Highlights: no rate limiting (now DB-backed token buckets per address and key; one address gets 8,670 requests/day, one key 10,000 passes in its first 24 hours then 5,000/day); malformed-certificate 500 fixed; unbounded passes per key capped; duplicate batch retries; flipping every bit of the recorded real attestation outside Apple's receipt field: 12,480 of 12,480 rejected. Pass-to-trip linkability (F-12): passes are no longer stored as rows but as per-curve/hour/speed counters; the share of physically adjacent row pairs from the same batch fell from 96.69% to 0.67% (chance 0.81%) after compaction; counters created since the last compaction, a counter of 1, and pre-migration backups remain residual risks and are documented. National pass validation uses grammar + manifest state + per-state Bloom filters (0.1% false-positive target). Not done: infra recommendations (Vercel cron for exact 180-day deletion, least-privilege Neon role, security headers for static pages, generating the challenge secret with `openssl rand -base64 48`).

## WS9: website (PR #15)

Files: `docs/web-redesign.md`, `docs/web-redesign/`. The audit found that the old site's tells were not purple gradients but an iOS-settings look (card around every block, icon tiles, stat strip, uppercase eyebrows, system font only, no imagery of real curves). The redesign is a road-plan-sheet identity with real curves drawn from the data. Lighthouse 12.8.2 mobile and axe 4.11: all information, state and county pages 100/100/100/100 before and after, 0 axe violations in light and dark; the Arkansas map page performance is 58 before and 65 after (about 13 MB gzipped of GeoJSON). Page weight rose from about 8 KB to about 91 KB (fonts, figures); LCP about 0.9 s to 1.5 s. Not tested on real iOS Safari or Android Chrome.

## WS17: dash-mode camera model (PR #25, `conrad/ws17-dash-model`)

Everything is measured by committed scripts on Kaggle T4 runs and local scoring; full tables with 95% intervals are in `docs/results/ws17-dash-model.{md,json}`. No labeled Arkansas data exists, so none of this is an Arkansas accuracy. Unevenness on RTK-Q is a quality-class proxy; rows labeled SYNTHETIC are camera effects, not recorded weather.

**License:** RSCD is CC BY-NC, author permission requested 2026-11-29. Permission remains unconfirmed. Dataset attribution: Zhao et al., *IEEE Transactions on Intelligent Transportation Systems* (2023), [doi:10.1109/TITS.2023.3264588](https://doi.org/10.1109/TITS.2023.3264588). Shipping an RSCD-trained model depends on permission. The variants that include RSCD are marked "CC BY-NC, needs author permission for shipping". The backup branch `conrad/integration-cleared-model` (`tools/make_cleared_branch.sh`) ships a model trained only on datasets whose publishers allow commercial reuse.

| Variant | Data | License status | RSCD test sequences (material / friction / unevenness) | Cleared test sets (mean of 6) | Size / latency proxy |
|---|---|---|---|---|---|
| Shipped `RoadSurface` (exact normalization) | RSCD only | CC BY-NC, needs author permission for shipping | 0.881 / 0.720 / 0.716 | 0.604 | 5.7 MB, 14 ms CPU |
| **Best overall** `b_repvit_m09` (RepViT-M0.9) | RSCD + 5 cleared datasets | CC BY-NC, needs author permission for shipping | 0.925 / 0.709 / 0.798 | 0.921 | 9.5 MB, 87 ms CPU |
| Alternative `b_mnv3_large` | RSCD + 5 cleared datasets | CC BY-NC, needs author permission for shipping | 0.911 / 0.732 / 0.793 | 0.917 | 8.8 MB, 23 ms CPU |
| RSCD only `r1_rscd_only` | RSCD only | CC BY-NC, needs author permission for shipping | 0.897 / 0.700 / 0.781 | 0.560 | 5.7 MB, 14 ms CPU |
| **Best cleared-only** `s2_student_kd_cleared` (MobileNetV4-Small, cleared teacher) | RTK, RTK-Q, Seasons, Loudoun gravel, weather-adverse | cleared data only | 0.780 / 0.535 / 0.475 | 0.915 | 5.5 MB, 14 ms CPU |

Gap between best overall and best cleared-only (mean of RSCD sequences, RSCD test days and cleared sets): 0.861 against 0.700, i.e. 0.161. It sits on RSCD-style data (+0.21 on the sequences, +0.26 on the test days) and on the two classes the app acts on: the cleared data has no real water, snow or ice, so the cleared-only model has zero recall for them (the best model finds water in 0.93 of sequence patches and snow/ice in 0.89 of test-day images) and a weak unevenness head. On the cleared test sets the two are level (+0.006).

Against the shipped model on sets it never trained on, every new model is far better: RTK held-out blocks 0.69 to 0.99+, RTK-Q material 0.80 to 1.00, Loudoun gravel 0.49 to 0.99, weather-adverse wet/dry 0.50 to 0.92; unpaved recall on RTK 0.06 to 1.00. On the RSCD sequences the gain is small and inside the intervals. One seed per variant; the mixed models span 0.839 to 0.861 in score, which is a near tie.

The model is the build-time constant `DashModelChoice.bundled` (`.best` on integration, `.clearedOnly` on the backup branch); `rydar.dashModelV2` is on by default and `RoadSurface.mlpackage` stays as the fallback on integration. Credits (RSCD, RTK, RTK-Q, Seasons, Loudoun, weather-adverse, backbone) are in Settings, About, Camera model credits. Reproduce: `ml/README.md` (WS17 section). Risks: the app gate keeps water/snow recall near 0.3 and severe near 0 for every model; the cleared-only model cannot see water or snow; the RepViT package passed simulator parity; physical-device parity and latency are unmeasured.

## WS19: real-Mac verification (PR: conrad/ws19-mac-verify)

Measured on an M1 Pro MacBook with Xcode 27.2 and iOS 27.2 simulators; details, commands and raw outputs in `docs/results/ws19-mac.md`, `ws19-mac.json` and `ws19-raw/` (on `conrad/integration`). **Simulator and Mac-process numbers are not iPhone numbers**; they compare builds with each other and do not predict an iPhone's speed, memory or battery.

| What | Result |
|---|---|
| Unit suite, Xcode 27.2 | 422 of 422 pass on iPhone 17 (70.9 s) and iPhone 18 Pro Max (65.9 s), iOS 27.2; CI on Xcode 26.6 / iOS 26.5 also 422 of 422 (152.4 s) |
| Compiler warnings | 2, both older than this work (`CurveHaptic.swift:96`, `SpeechPrompt.swift:35`); same in Release |
| Core ML, bundled RoadSurface, per frame | ANE 0.57 ms, default 0.86 ms, CPU 1.70 ms, GPU 3.06 ms (p50); first load 0.39 s, later loads 18 ms; on the ANE 79% of the plan cost, only the six input/output edge ops (mul, add, 4 cast) on CPU |
| Core ML parity vs fp32 torch evaluation | max probability difference 0.006 on ANE and GPU, 0.018 CPU-only; no argmax flips |
| WS17 architecture, random weights (conv_small, conv_medium, hybrid_medium) | all ops on the ANE; ANE p50 0.43 / 0.85 / 1.01 ms; parity to PyTorch within 0.005 (ANE) |
| Finding: shipped package normalization | all channels scaled by 1/(255 x 0.229) against training's per-channel std; old converter up to 0.033 probability off PyTorch with one argmax flip, WS17's converter 0.005 or less; reconvert with `ml/ws17/convert.py` |
| Unsigned Release archive | 104.55 MB, 42.80 MB zipped; `curves.sqlite` 92.47 MB; no `us.rydu` in the bundle (about 130 MB more); real thinning size needs your signed export |
| Simulator memory and CPU (Debug app, 10-minute drive, 578 fixes) | CPU mean 21% of one core; memory 54 MB then 88 to 90 MB from minute 3 to the end (flat) |
| Real-simulator drives (WS18's harness) | Old Wire Rd passes as Driver (spoken line), Teen and Passenger; DC and RI routes pass; Haden Rd, the Oklahoma pack and the old-wire distance tolerance fail on live playback (causes in the results file) |
| MPS smoke test | `ml/train_multi.py` crashed on macOS (spawn pickling), fixed; 5 epochs in 129 to 168 s on MPS against 409 to 441 s on the CPU smoke run |
| Labeling tool | passes in Chromium and WebKit 26.0 with screenshots |
| What still needs you | `docs/MAC_CHECKLIST.md`: a real phone drive, signing, upload, thinning size, TestFlight, Siri and calls |

Failures found by the real-Mac run, not fixed (diagnosis in `docs/results/ws19-mac.md` section 4): Haden Rd live playback speaks 17, a grouped "Curves ahead" line, 13, 12 where the engine reference expects 10, 17, 13, 12; the Oklahoma state-pack prompt never appears in the UI test although the manifest is fetched; five of 15 UI flow tests fail (`allowLocation`, `treadSetting` and `statePackPrompt` not found without scrolling, two audio-banner tests that find the drive screen Paused); four largest-text screenshot tours fail before any screenshot.

## How to flip each flag (on `conrad/integration`)

| Feature | How |
|---|---|
| Nationwide coverage (ON by default here) | `MultiStateFlag.defaultEnabled` in `ios/RydAR/MultiStateCoverage.swift`; override per run with launch argument `-rydar.multiStateCoverage NO` |
| State pack download host | launch argument `-rydar.statePackManifestURL https://.../manifest.json` or `StatePackManager.defaultManifestURL`; layout in `docs/NATIONWIDE.md` |
| Compact bundled curve store | UserDefaults `rydar.compactCurves` (default off; see `tools/compact/MIGRATION.md`) |
| WS17 dash model | UserDefaults `rydar.dashModelV2` (on by default); the integration build retains the earlier model as fallback. |
| Study mode | Settings, Research section (off, needs consent) |
| Guarded radius | rebuild data with `--radius-method fit_guarded` (default rmin); not applied to shipped data |

Mac test command: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR -destination 'platform=iOS Simulator,name=iPhone 17'`.

## Unverified items (flagged)

- Anything that needs a physical iPhone: Core ML on device, camera, haptics, App Attest on hardware, real GPS, simulator/device latency and memory for the compact store.
- `xcodebuild test` on Arav's own Mac (CI used a GitHub macOS runner, Xcode 26.6, unsigned).
- A real state-pack download (no host), non-Arkansas trip replay through the app engine, MPS training on the M1, Core ML numeric parity, the labeling UI in a real browser, mobile Safari/Chrome for the website, anything against production Neon/Vercel.

## Limitations (honest list)

- **No Arkansas ground truth yet** for either the radius/advisory speeds (no sign photos) or the surface model (no labeled Arkansas video). The New Zealand check is out of country and OSM-based.
- **Arkansas versus other states are different sources.** Arkansas is state GIS (153,309 curves); the other states are OpenStreetMap. OSM Arkansas gives 77,144 curves under the same filter and recalls 61.6% of the GIS curves, so counts are not comparable across states. 62% of OSM curves fail the app's sparse-vertex flag; whether to loosen it for OSM packs is undecided.
- **Compact format is not bit-identical**: 96 to 99% of replayed drives are identical depending on tolerance, and rejected curves are not stored. Simulator latency and memory were measured by WS19 on a Mac; device (iPhone) numbers are still unmeasured.
- **The guarded radius fit only ever raises speeds** (about 1 in 5 Arkansas curves, up to +12 mph); it is tuned on synthetic data and is not applied to shipped data without a decision.
- **Surface model:** one seed per variant. The WS17 cleared student has zero water/snow recall on the RSCD evaluation, and RSCD shipping permission remains unconfirmed. Physical-device latency is unmeasured. WS19's normalization finding applies to the old fallback; the default V2 package uses per-channel normalization.
- **Study mode** has no real data and the timing-memory confound above.
- **Security:** nothing was run against production Neon or Vercel; the residual F-12 risks above remain; infra recommendations are not applied.
- **Nationwide app:** untested on a real device or with a real pack download; no host exists yet; passes from non-Arkansas trips need the national validation to be deployed with the matching server data.
- **Website:** not deployed; imagery for non-Arkansas states is not yet drawn; the nationwide map's detailed tiles (about 1.9 GB of PMTiles) are generated but not hosted.
- **Real-Mac run (WS19):** all simulator and Mac-process numbers are not iPhone numbers. Live simulator drives of Haden Rd, the Oklahoma pack prompt, five UI flow tests and four largest-text screenshot tours fail in WS18's harness on Xcode 27.2 (causes undiagnosed or harness-side; see the WS19 section). WS19 measured the old fallback; the default WS17 package was built with the corrected `ml/ws17/convert.py`. The app-size measurement excludes `us.rydu` (about 130 MB). Launch time, energy, thermals, haptics, GPS, camera on a real road and App Store thinning remain unmeasured (`docs/MAC_CHECKLIST.md`).
- **CI:** the temporary macOS workflow must be deleted before merging to main.

