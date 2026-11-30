# Conrad Challenge engineering results

Everything below was measured by a committed script or a CI run; each row names the PR that holds the code, the results file, and the command that reproduces it. Nothing here is an estimate unless it says so. **Nothing is merged to main.** The build to test is branch `conrad/integration`; nationwide flags are off by default. The results files and build tools are on `conrad/integration`; branch and pull request names below identify the original work.

> **Before merging any conrad/* branch to main:** delete both temporary workflows: `.github/workflows/conrad-temp-macos.yml` and `.github/workflows/conrad-temp-macos-ui.yml`.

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
| 10 | — | conrad/ws10-build-b | Conflated official / HPMS / OSM / TIGER records; separate licensed inputs and evaluation |
| 11 | #24 | conrad/ws11-offline-us | Exact-radius national RYDU, legacy Arkansas, identical-warning replay |
| 17 | #25 | conrad/ws17-dash-model | Dash camera model comparison, calibrated Core ML and cleared-only backup; merged into integration |
| 18 | — | conrad/ws18-mac-ci | Hosted Mac and iOS simulator verification |
| 19 | #27 | conrad/ws19-mac-verify | Real-Mac verification (Xcode 27.2, Core ML on the ANE, Release archive, drives, MPS); merged into integration |
| 21 | #33 | conrad/ws21-haden-investigation | Grouped warning range and post-fix replay |
| - | - | conrad/integration | All of the above merged (test this build); no PR |

PR #14 was opened by mistake (it carried only the temporary CI workflow) and is closed.

## CI evidence

The temporary workflow runs xcodebuild build+test (unsigned, iOS Simulator) on a GitHub macOS runner, plus Python, web and Lighthouse/axe jobs. Its first run on unmodified main found a real defect: `TripEngineTests.swift` did not compile on Xcode 26.6 (missing `import CoreLocation`). It was fixed and the fix is on every branch.

| What | Run |
|---|---|
| Integration, earlier full run | https://github.com/aravhawk/RydAR/actions/runs/46232141485 (commit d88c596: macOS 189 iOS tests, 0 failures; study e2e, Python, web, Lighthouse+axe all green) |
| Post-Haden integration | https://github.com/aravhawk/rydar/actions/runs/46502204733 (commit 85d9e23: 441 iOS tests, 0 failures) |
| WS11 integration | https://github.com/aravhawk/RydAR/actions/runs/46440897173 (contains merge e800a17; 439 iOS tests, including 12 RydUStore tests, 0 failures) |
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
| iOS XCTest, post-Haden integration | 441 | 0 failures (run 46502204733) |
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

## WS10/WS11: licensed conflated records and exact-radius offline coverage

The national file covers **49 states plus DC**. Arkansas keeps the unchanged shipped store. Across all 51 jurisdictions, full evaluation records total 21,212,927 curves before filtering. The 50 non-Arkansas app inputs total 20,789,032 before filtering, of which 10,339,070 are warnable. The original 24-state transfer passed row and provenance-count checks; the remaining Linux x86-64 builds ran on the 16 GB VM and Kaggle. The evaluation inventory went from 49 of 51 to all 51 after MT and NC arrived. CA completed without tiling (2,014,381 evaluation curves, 2,659 s and 10,520 MiB peak RSS). RI matched byte for byte on the VM rerun, and TN matched the pinned Linux handoff. The Mac's RI differed by five curves despite identical OSM bytes and package pins, so macOS was excluded from production data generation.

| File | Bytes | Curves | Bytes per curve | Decoder differences |
|---|---:|---:|---:|---:|
| Licensed exact-radius RYDU | 197,717,693 | 10,339,070 | 19.12 | 0 |
| Full-union evaluation RYDU, not for distribution | 199,203,346 | 10,440,668 | 19.08 | 0 |

The licensed file is **30.55× smaller** than the 6,041,026,560-byte lossless SQLite reference. It is **7.74% above** the earlier 142-bit/curve floor model, not a new bound. Incremental packing and verification took 93.34 s; reference generation took 195.19 s. The complete warning replay took 34m38s:

| Replay | Drives | Reference / RYDU warnings | Differences |
|---|---:|---:|---:|
| Original GPX fixtures (unchanged Arkansas on both sides) | 10 | 20 / 20 | 0 |
| National synthetic | 24,000 | 42,141 / 42,141 | 0 |
| National synthetic with 3 m GPS jitter | 12,000 | 21,693 / 21,693 | 0 |

Focus, notices, and ordered passes also matched. All nine geographic comparison windows had zero field mismatches and zero radius-bit differences. The dry run's lost Washington warning was reproducible at fix 51 on `53025-11-171779@8.0`. Candidate sets agreed, but RYDU returned block order instead of SQLite's bounding-box index order. Matching the SQLite order restored the warning at the same speed and fix, without changing the engine thresholds, radius or geometry.

**Post-Haden replay (integration `85d9e23`).** Rebuilt the replay engine and regenerated the conflated SQLite reference; the 197,717,693-byte RYDU was unchanged. The rerun matched **20/20 GPX, 42,141/42,141 synthetic, and 21,693/21,693 jittered warnings** across 10, 24,000, and 12,000 drives respectively, with zero differences in warnings, focus, notices, or ordered passes. [PR #33](https://github.com/aravhawk/RydAR/pull/33) extends the grouped Haden cue’s stated range to reach every curve it marks warned, without changing the warning fix or speed; see [the Haden investigation](https://github.com/aravhawk/RydAR/blob/85d9e23/docs/results/ws21-haden.md).

**Arkansas overlay stays off.** All 153,309 shipped warnable curves keep their original store and history keys. Adding union neighbors still produced a silent approach for 295 curves (384 approaches) after a 60 m exclusion around contested curves. A hypothetical exact legacy payload for original IDs and off-grid vertices costs an additional **1,777,714 bytes (1.78 MB)**; it was measured with a bit-exact round trip and not shipped.

**Licensing and retention.** The app uses HPMS, OSM and Census TIGER/Line where official terms don't establish redistributability. This excluded routes or attributes in AZ, CT, DE, FL, ID, IN, KS, LA, ME, MI, MT, NC, ND, NH, OH, PA, VT, WI and WV. IL, OK, SC and TX restricted layers were withheld; RI E911 was not used; VA VDOT pavement/centerlines and ODU curves are evaluation-only, with federal Socrata HPMS in the candidate. NE, NM, NV, NY, OR and TN use the national baselines rather than the catalog's state layers; NY's official endpoint did not yield usable geometry. The evaluation Idaho set omitted TIGER, which its app variant includes. See [publisher terms and exact dispositions](https://github.com/aravhawk/RydAR/blob/f589466/docs/results/ws10-app-licensing.md) and the [51-row provenance and retention table](https://github.com/aravhawk/RydAR/blob/f589466/docs/results/ws10-national-provenance.md). “Retained %” measures input road length represented in the union, not warning recall or the accuracy of a match. Attribution, share-alike obligations and hosting still need to be handled before release.

### Per-jurisdiction provenance and retained input road length

| State | Catalog tier | Eval warnable / total | Eval official / OSM / HPMS / TIGER | Eval retained % official / OSM / HPMS / TIGER | App warnable / total | App official / OSM / HPMS / TIGER | App retained % official / OSM / HPMS / TIGER |
|---|---|---:|---:|---:|---:|---:|---:|
| AK | A | 37,918 / 80,678 | 30,262 / 41,677 / 0 / 8,739 | 100.0 / 99.58 / — / 99.36 | 37,918 / 80,678 | 30,262 / 41,677 / 0 / 8,739 | 100.0 / 99.58 / — / 99.36 |
| AL | B | 228,693 / 444,249 | 0 / 170,835 / 217,322 / 56,092 | — / 99.4 / 100.0 / 99.3 | 228,693 / 444,249 | 0 / 170,835 / 217,322 / 56,092 | — / 99.4 / 100.0 / 99.3 |
| AR | A | 190,881 / 414,837 | 288,376 / 65,901 / 0 / 60,560 | 100.0 / 99.37 / — / 99.5 | 153,309 / 168,357 (legacy) | — | — |
| AZ | B | 247,798 / 628,653 | 0 / 375,143 / 51,568 / 201,942 | — / 99.61 / 99.96 / 99.1 | 247,753 / 628,788 | 0 / 375,227 / 51,507 / 202,054 | — / 99.61 / 99.96 / 99.1 |
| CA | B | 1,139,427 / 2,014,381 | 0 / 1,446,473 / 125,756 / 442,152 | — / 99.75 / 99.18 / 99.1 | 1,139,427 / 2,014,381 | 0 / 1,446,473 / 125,756 / 442,152 | — / 99.75 / 99.18 / 99.1 |
| CO | A | 277,378 / 626,296 | 197,350 / 272,384 / 0 / 156,562 | 100.0 / 99.61 / — / 99.39 | 277,378 / 626,296 | 197,350 / 272,384 / 0 / 156,562 | 100.0 / 99.61 / — / 99.39 |
| CT | A | 76,130 / 106,365 | 0 / 28,601 / 55,292 / 22,472 | — / 99.26 / 100.0 / 98.95 | 76,065 / 106,279 | 0 / 28,593 / 55,215 / 22,471 | — / 99.26 / 100.0 / 98.95 |
| DC | A | 1,529 / 1,860 | 1,565 / 230 / 0 / 65 | 100.0 / 99.05 / — / 99.48 | 1,529 / 1,860 | 1,565 / 230 / 0 / 65 | 100.0 / 99.05 / — / 99.48 |
| DE | A | 16,948 / 24,935 | 0 / 10,360 / 10,345 / 4,230 | — / 99.02 / 100.0 / 98.9 | 17,011 / 24,915 | 0 / 10,360 / 10,325 / 4,230 | — / 99.02 / 100.0 / 98.9 |
| FL | B | 221,267 / 503,756 | 0 / 370,524 / 24,687 / 108,545 | — / 99.92 / 99.32 / 99.23 | 221,278 / 503,881 | 0 / 370,594 / 24,713 / 108,574 | — / 99.92 / 99.32 / 99.23 |
| GA | B | 279,513 / 558,342 | 0 / 212,238 / 218,690 / 127,414 | — / 99.39 / 100.0 / 99.31 | 279,513 / 558,342 | 0 / 212,238 / 218,690 / 127,414 | — / 99.39 / 100.0 / 99.31 |
| HI | B | 24,731 / 48,275 | 0 / 22,540 / 11,487 / 14,248 | — / 97.89 / 97.02 / 97.18 | 24,731 / 48,275 | 0 / 22,540 / 11,487 / 14,248 | — / 97.89 / 97.02 / 97.18 |
| IA | A | 61,934 / 125,652 | 59,962 / 22,949 / 0 / 42,741 | 100.0 / 99.82 / — / 99.83 | 61,934 / 125,652 | 59,962 / 22,949 / 0 / 42,741 | 100.0 / 99.82 / — / 99.83 |
| ID | A | 310,872 / 644,325 | 59,650 / 583,152 / 1,523 / 0 | 100.0 / 99.96 / 99.79 / — | 354,655 / 753,235 | 0 / 608,058 / 2,555 / 142,622 | — / 100.0 / 99.71 / 99.36 |
| IL | A | 133,196 / 252,669 | 0 / 165,653 / 18,478 / 68,538 | — / 100.0 / 99.49 / 99.55 | 133,196 / 252,669 | 0 / 165,653 / 18,478 / 68,538 | — / 100.0 / 99.49 / 99.55 |
| IN | A | 90,408 / 234,502 | 124,677 / 47,029 / 0 / 62,796 | 100.0 / 99.56 / — / 99.57 | 112,814 / 221,607 | 0 / 131,617 / 13,199 / 76,791 | — / 99.73 / 99.3 / 99.26 |
| KS | A | 87,245 / 200,007 | 76,810 / 57,910 / 0 / 65,287 | 100.0 / 99.84 / — / 99.81 | 79,730 / 186,850 | 0 / 63,418 / 56,135 / 67,297 | — / 99.79 / 100.0 / 99.74 |
| KY | A | 208,018 / 408,198 | 309,490 / 59,239 / 0 / 39,469 | 100.0 / 99.76 / — / 99.67 | 208,018 / 408,198 | 309,490 / 59,239 / 0 / 39,469 | 100.0 / 99.76 / — / 99.67 |
| LA | A | 180,141 / 272,537 | 162,923 / 66,062 / 0 / 43,552 | 100.0 / 99.56 / — / 99.55 | 126,069 / 211,657 | 0 / 68,365 / 98,486 / 44,806 | — / 99.41 / 100.0 / 99.4 |
| MA | A | 124,543 / 192,058 | 161,209 / 21,042 / 0 / 9,807 | 100.0 / 99.47 / — / 99.6 | 124,543 / 192,058 | 161,209 / 21,042 / 0 / 9,807 | 100.0 / 99.47 / — / 99.6 |
| MD | B | 135,224 / 196,651 | 0 / 52,471 / 85,084 / 59,096 | — / 99.14 / 99.89 / 99.05 | 135,224 / 196,651 | 0 / 52,471 / 85,084 / 59,096 | — / 99.14 / 99.89 / 99.05 |
| ME | A | 90,583 / 212,246 | 31,231 / 109,183 / 0 / 71,832 | 100.0 / 99.69 / — / 99.49 | 95,173 / 211,721 | 0 / 112,158 / 22,768 / 76,795 | — / 99.39 / 99.87 / 99.01 |
| MI | A | 156,183 / 430,284 | 193,699 / 165,140 / 0 / 71,445 | 100.0 / 99.66 / — / 99.62 | 151,844 / 423,754 | 0 / 322,069 / 9,822 / 91,863 | — / 100.0 / 99.55 / 99.42 |
| MN | B | 118,793 / 281,351 | 0 / 153,030 / 19,037 / 109,284 | — / 100.0 / 99.6 / 99.65 | 118,793 / 281,351 | 0 / 153,030 / 19,037 / 109,284 | — / 100.0 / 99.6 / 99.65 |
| MO | B | 214,273 / 513,606 | 0 / 305,706 / 7,710 / 200,190 | — / 99.97 / 99.41 / 99.51 | 214,273 / 513,606 | 0 / 305,706 / 7,710 / 200,190 | — / 99.97 / 99.41 / 99.51 |
| MS | B | 130,893 / 318,812 | 162,255 / 72,396 / 0 / 84,161 | 100.0 / 99.36 / — / 99.45 | 130,893 / 318,812 | 162,255 / 72,396 / 0 / 84,161 | 100.0 / 99.36 / — / 99.45 |
| MT | A | 308,188 / 638,612 | 142,368 / 273,609 / 0 / 222,635 | 100.0 / 99.64 / — / 99.36 | 235,118 / 630,562 | 0 / 346,816 / 19,982 / 263,764 | — / 99.85 / 99.56 / 99.36 |
| NC | A | 435,035 / 636,658 | 0 / 244,353 / 262,079 / 130,226 | — / 99.44 / 100.0 / 99.19 | 434,949 / 636,693 | 0 / 244,401 / 262,026 / 130,266 | — / 99.44 / 100.0 / 99.19 |
| ND | A | 113,868 / 227,443 | 51,947 / 112,071 / 0 / 63,425 | 100.0 / 99.93 / — / 99.83 | 101,567 / 219,807 | 0 / 137,442 / 16,558 / 65,807 | — / 100.0 / 99.93 / 99.85 |
| NE | B | 59,802 / 155,717 | 0 / 24,512 / 22,212 / 108,993 | — / 99.61 / 100.0 / 99.65 | 59,802 / 155,717 | 0 / 24,512 / 22,212 / 108,993 | — / 99.61 / 100.0 / 99.65 |
| NH | A | 53,324 / 124,455 | 75,664 / 32,243 / 0 / 16,548 | 100.0 / 99.28 / — / 98.95 | 64,304 / 114,904 | 0 / 54,821 / 38,489 / 21,594 | — / 99.26 / 100.0 / 98.73 |
| NJ | A | 91,988 / 143,891 | 122,891 / 12,999 / 0 / 8,001 | 100.0 / 99.35 / — / 99.31 | 91,988 / 143,891 | 122,891 / 12,999 / 0 / 8,001 | 100.0 / 99.35 / — / 99.31 |
| NM | B | 136,815 / 457,491 | 0 / 292,246 / 20,255 / 144,990 | — / 99.94 / 99.26 / 99.41 | 136,815 / 457,491 | 0 / 292,246 / 20,255 / 144,990 | — / 99.94 / 99.26 / 99.41 |
| NV | B | 205,900 / 445,410 | 0 / 271,026 / 79,141 / 95,243 | — / 99.73 / 99.92 / 99.42 | 205,900 / 445,410 | 0 / 271,026 / 79,141 / 95,243 | — / 99.73 / 99.92 / 99.42 |
| NY | B | 159,894 / 355,129 | 0 / 127,001 / 159,916 / 68,212 | — / 99.29 / 100.0 / 99.1 | 159,894 / 355,129 | 0 / 127,001 / 159,916 / 68,212 | — / 99.29 / 100.0 / 99.1 |
| OH | A | 273,945 / 355,013 | 249,082 / 35,891 / 0 / 70,040 | 100.0 / 99.61 / — / 99.58 | 236,807 / 350,082 | 0 / 43,551 / 232,048 / 74,483 | — / 99.42 / 100.0 / 99.42 |
| OK | A | 121,593 / 342,269 | 0 / 174,105 / 16,136 / 152,028 | — / 100.0 / 99.54 / 99.51 | 121,593 / 342,269 | 0 / 174,105 / 16,136 / 152,028 | — / 100.0 / 99.54 / 99.51 |
| OR | B | 597,319 / 1,233,876 | 0 / 649,352 / 45,547 / 538,977 | — / 99.56 / 99.92 / 98.98 | 597,319 / 1,233,876 | 0 / 649,352 / 45,547 / 538,977 | — / 99.56 / 99.92 / 98.98 |
| PA | A | 332,653 / 553,212 | 0 / 178,176 / 204,175 / 170,861 | — / 99.15 / 100.0 / 99.14 | 332,681 / 553,426 | 0 / 178,238 / 204,306 / 170,882 | — / 99.15 / 100.0 / 99.14 |
| RI | B | 15,158 / 22,277 | 0 / 2,965 / 16,820 / 2,492 | — / 98.9 / 100.0 / 98.81 | 15,158 / 22,277 | 0 / 2,965 / 16,820 / 2,492 | — / 98.9 / 100.0 / 98.81 |
| SC | B | 157,089 / 268,396 | 0 / 80,621 / 139,757 / 48,018 | — / 99.42 / 100.0 / 99.45 | 157,089 / 268,396 | 0 / 80,621 / 139,757 / 48,018 | — / 99.42 / 100.0 / 99.45 |
| SD | A | 32,580 / 100,209 | 38,579 / 39,868 / 0 / 21,762 | 100.0 / 99.91 / — / 99.84 | 32,580 / 100,209 | 38,579 / 39,868 / 0 / 21,762 | 100.0 / 99.91 / — / 99.84 |
| TN | B | 382,013 / 522,032 | 0 / 93,040 / 315,906 / 113,086 | — / 99.17 / 100.0 / 99.29 | 382,013 / 522,032 | 0 / 93,040 / 315,906 / 113,086 | — / 99.17 / 100.0 / 99.29 |
| TX | B | 495,205 / 1,394,963 | 0 / 608,124 / 323,079 / 463,760 | — / 99.49 / 100.0 / 99.35 | 495,205 / 1,394,963 | 0 / 608,124 / 323,079 / 463,760 | — / 99.49 / 100.0 / 99.35 |
| UT | A | 279,419 / 648,038 | 455,922 / 118,357 / 0 / 73,759 | 100.0 / 99.08 / — / 99.63 | 279,419 / 648,038 | 455,922 / 118,357 / 0 / 73,759 | 100.0 / 99.08 / — / 99.63 |
| VA | A | 688,792 / 897,491 | 0 / 428,466 / 216,869 / 252,156 | — / 99.5 / 100.0 / 99.37 | 688,792 / 897,491 | 0 / 428,466 / 216,869 / 252,156 | — / 99.5 / 100.0 / 99.37 |
| VT | A | 58,562 / 89,190 | 42,147 / 31,394 / 0 / 15,649 | 100.0 / 99.7 / — / 99.48 | 55,197 / 86,502 | 0 / 38,841 / 30,495 / 17,166 | — / 99.61 / 100.0 / 99.29 |
| WA | B | 354,933 / 752,658 | 0 / 490,533 / 38,343 / 223,782 | — / 99.86 / 99.38 / 98.92 | 354,933 / 752,658 | 0 / 490,533 / 38,343 / 223,782 | — / 99.86 / 99.38 / 98.92 |
| WI | A | 111,696 / 287,853 | 147,003 / 84,765 / 0 / 56,085 | 100.0 / 99.48 / — / 99.44 | 120,435 / 296,509 | 0 / 208,288 / 18,742 / 69,479 | — / 100.0 / 99.39 / 99.48 |
| WV | A | 267,923 / 440,984 | 0 / 90,587 / 147,782 / 202,615 | — / 98.7 / 100.0 / 99.36 | 267,721 / 440,800 | 0 / 90,594 / 147,570 / 202,636 | — / 98.7 / 100.0 / 99.36 |
| WY | B | 113,336 / 384,135 | 0 / 263,308 / 25,607 / 95,220 | — / 99.91 / 100.0 / 99.22 | 113,336 / 384,135 | 0 / 263,308 / 25,607 / 95,220 | — / 99.91 / 100.0 / 99.22 |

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

## WS18: hosted Mac and iOS simulator

The [latest hosted macOS run, 46495689447](https://github.com/aravhawk/rydar/actions/runs/46495689447), passed all six small/large simulator jobs (iOS 17.5, 18.6, 26.5), the unsigned Release archive, both Core ML checks, both screenshot matrices (8/8 each), and Haden. The two-model archive measured 114.45 MB uncompressed and 51.81 MB in an IPA-like zip in [run 46393083285](https://github.com/aravhawk/rydar/actions/runs/46393083285).

Three UI assertions remained red in run 46495689447:

- **First-launch Continue:** It stayed disabled after the automated tire tap, likely a harness hit-target issue. On a clean iPhone, choose “Not sure” and check that Continue enables.
- **Oklahoma:** Simulated playback grouped the warnings at the more conservative 15 mph instead of separate 15 and 16 mph cues. Verify cue timing, speed and range on a real phone with a passenger observing. This run predates PR #33, which changes spoken range, not group membership.
- **Study consent:** The consent sheet did not appear on one run, with the switch at the viewport edge. On a study-enabled iPhone, bring the switch fully into view and check that it opens consent.

See [the WS18 report](results/ws18-mac-ci.md) and [the Mac and iPhone checklist](MAC_CHECKLIST.md) for evidence and on-device follow-up.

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
| Nationwide state-pack coverage (off by default) | `MultiStateFlag.defaultEnabled` in `ios/RydAR/MultiStateCoverage.swift`; enable for a test run with `-rydar.multiStateCoverage YES` and a pack host |
| Offline national coverage (off by default) | `OfflineUSFlag.defaultEnabled` in `ios/RydAR/RydUStore.swift`; test with `-rydar.offlineUS YES` and the licensed `us.rydu` in the bundle |
| State pack download host | launch argument `-rydar.statePackManifestURL https://.../manifest.json` or `StatePackManager.defaultManifestURL`; layout in `docs/NATIONWIDE.md` |
| Compact bundled curve store | UserDefaults `rydar.compactCurves` (default off; see `tools/compact/MIGRATION.md`) |
| WS17 dash model | UserDefaults `rydar.dashModelV2` (on by default); the integration build retains the earlier model as fallback. |
| Study mode | Settings, Research section (off, needs consent) |
| Guarded radius | rebuild data with `--radius-method fit_guarded` (default rmin); not applied to shipped data |

Mac test command: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project ios/RydAR.xcodeproj -scheme RydAR -destination 'platform=iOS Simulator,name=iPhone 17'`.

## What still needs verification

- Physical iPhone behavior: Core ML, camera, haptics, App Attest, real GPS and compact-store latency and memory. See the Mac and iPhone checklist above.
- A production state-pack download, mobile Safari/Chrome for the website, and production Neon/Vercel behavior.

## Limitations (honest list)

- **No Arkansas ground truth yet** for either the radius/advisory speeds (no sign photos) or the surface model (no labeled Arkansas video). The New Zealand check is out of country and OSM-based.
- **Road counts do not establish Arkansas-equivalent source quality.** Arkansas keeps its unchanged state-GIS bundle, while the national file uses conflated sources with variable geometry and surface completeness. The earlier WS3 packs are OSM-only. Neither road-length retention nor exact encoding tests measures real-road warning recall.
- **Compact format is not bit-identical**: 96 to 99% of replayed drives are identical depending on tolerance, and rejected curves are not stored. Simulator latency and memory were measured by WS19 on a Mac; device (iPhone) numbers are still unmeasured.
- **The guarded radius fit only ever raises speeds** (about 1 in 5 Arkansas curves, up to +12 mph); it is tuned on synthetic data and is not applied to shipped data without a decision.
- **Surface model:** one seed per variant. The WS17 cleared student has zero water/snow recall on the RSCD evaluation, and RSCD shipping permission remains unconfirmed. Physical-device latency is unmeasured. WS19's normalization finding applies to the old fallback; the default V2 package uses per-channel normalization.
- **Study mode** has no real data and the timing-memory confound above.
- **Security:** nothing was run against production Neon or Vercel; the residual F-12 risks above remain; infra recommendations are not applied.
- **Nationwide app:** untested on a real device or with a real pack download; no host exists yet; passes from non-Arkansas trips need the national validation to be deployed with the matching server data.
- **Website:** not deployed; imagery for non-Arkansas states is not yet drawn; the nationwide map's detailed tiles (about 1.9 GB of PMTiles) are generated but not hosted.
- **Real-Mac run (WS19):** all simulator and Mac-process numbers are not iPhone numbers. Live simulator drives of Haden Rd, the Oklahoma pack prompt, five UI flow tests and four largest-text screenshot tours fail in WS18's harness on Xcode 27.2 (causes undiagnosed or harness-side; see the WS19 section). WS19 measured the old fallback; the default WS17 package was built with the corrected `ml/ws17/convert.py`. The app-size measurement excludes `us.rydu` (about 130 MB). Launch time, energy, thermals, haptics, GPS, camera on a real road and App Store thinning remain unmeasured (`docs/MAC_CHECKLIST.md`).
- **CI:** both temporary macOS workflows must be deleted before merging to main.
