# Drive corpus and engine stress

**Clean parity passed; the fault safety gate did not.** These are Linux replays through the production
Swift warning engine, not simulator or on-road results. The inputs, comparisons, and pass criteria
are specified in the [replay contract](../maintainers/drive-corpus.md).

## Pinned synthetic-on-real-roads matrix

All 42 synthetic drives passed exact comparison (23,153 fixes, 409 warnings) across candidate
SQLite, candidate RYDU, baseline SQLite and baseline RYDU. That's **0 changed fixes in each
of the three comparisons** against candidate SQLite. The drive set covers 35 states, 293.675 km,
317 independently aligned traversals of 302 distinct curve IDs, and six TIGERweb-confirmed border
crossings. It includes nine dense urban drives, twelve mountain drives, four desert drives,
three gravel drives, seven coastal or lakeshore drives and one non-border highway drive.
Alaska and Hawaii both exercised warning-bearing routes.

The full matrix applied 19 named faults to every drive on both national stores: 1,596 injected
replays and 800,240 fixes, with zero crashes or timeouts and 66,744 KiB maximum observed process
RSS. The matrix took 146.746 s wall time at four workers (Linux operation
`01M8R1PSFN4D5FFGTDQGDKSYV0`); max shard duration was 52.749 s.
Fault replay reached 11 curve cues in a 1 km window and 9 in a 60 s window (limits 12 and 30).

| Screen | Observations across both stores |
| --- | --- |
| Spoken speed versus the equivalent clean curve visit | 17,070 comparisons; 334 higher limits; 248 members without a comparable clean limit |
| Warning after a pass | 944 flags: 870 with route-projected exit evidence, 74 with clean-engine completion evidence; 1,310 members had neither form of pass evidence |
| Repeat on a single passage | 682 flags: 538 with projected exit evidence, 144 with clean-engine evidence; 8 other repeats had no pass evidence |
| Grouped range | 0 radial shortfalls in 4,662 member checks; 748 shortfalls in 2,864 along-route checks |
| Outages | 334/336 had an accepted post-gap fix, all at the scheduled gap end; 224 had a first valid warning (45 s median, 483 s max after accepted GPS); 8 missed clean member opportunities after warmup |
| Launch coverage | 41 confirmed transitions, 0 coverage assertion failures; AR→MO leaves coverage at t=286 s; MO→AR enters at t=422 s after starting outside. The four OR↔WA and IL↔MO drives remain outside after their initial notice at t=6 s. |

The pass flags are replay screens, not confirmed on-road errors. The range rows distinguish
the PR #33 radial contract from the stricter road-along-the-route requirement. Counts include
both stores, so a finding can appear twice. Clean parity doesn't offset failures in the
fault checks.

Curves below are distinct IDs matched, warned or completed by candidate SQLite on the clean
drive, not geometry-target counts. Each route had zero changed fixes. “Clear” refers only to
the fault screens on that row.

| Drive ID | State(s) | km | Curves | Clean warnings | Fault runs | Fault result |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| `ak-rainbow-valley-forward` | AK | 2.765 | 13 | 13 | 38 | 72 fault findings |
| `ak-turnagain-arm-forward` | AK | 9.674 | 5 | 5 | 38 | Clear |
| `al-little-river-forward` | AL | 5.162 | 7 | 5 | 38 | 2 fault findings |
| `ar-haden-forward` | AR | 2.136 | 4 | 3 | 38 | 32 fault findings |
| `ar-haden-reverse` | AR | 2.140 | 5 | 4 | 38 | 2 fault findings |
| `ar-mo-bella-vista-forward` | AR → MO | 9.484 | 13 | 4 | 38 | Clear |
| `az-oak-creek-forward` | AZ | 4.798 | 6 | 5 | 38 | Clear |
| `ca-lombard-forward` | CA | 1.677 | 0 | 0 | 38 | Clear |
| `co-lookout-mountain-forward` | CO | 8.615 | 19 | 9 | 38 | 112 fault findings |
| `ct-merritt-forward` | CT | 9.586 | 42 | 28 | 38 | 52 fault findings |
| `de-cape-henlopen-forward` | DE | 4.343 | 11 | 2 | 38 | 2 fault findings |
| `fl-miami-forward` | FL | 6.256 | 3 | 1 | 38 | Clear |
| `ga-atlanta-forward` | GA | 4.189 | 5 | 4 | 38 | Clear |
| `hi-tantalus-forward` | HI | 10.882 | 57 | 49 | 38 | 1312 fault findings |
| `id-white-bird-forward` | ID | 5.778 | 13 | 8 | 38 | 44 fault findings |
| `il-chicago-forward` | IL | 4.480 | 4 | 0 | 38 | Clear |
| `il-mo-i-70-forward` | IL → MO | 6.863 | 9 | 3 | 38 | 2 fault findings |
| `ky-red-river-gorge-forward` | KY | 12.297 | 34 | 37 | 38 | 198 fault findings |
| `la-new-orleans-forward` | LA | 4.594 | 3 | 1 | 38 | Clear |
| `ma-boston-forward` | MA | 3.493 | 18 | 3 | 38 | Clear |
| `me-acadia-forward` | ME | 11.979 | 15 | 12 | 38 | Clear |
| `mi-detroit-forward` | MI | 2.821 | 8 | 4 | 38 | Clear |
| `mn-duluth-forward` | MN | 3.864 | 3 | 2 | 38 | Clear |
| `ar-mo-bella-vista-reverse` | MO → AR | 9.451 | 14 | 9 | 38 | Clear |
| `il-mo-i-70-reverse` | MO → IL | 6.832 | 9 | 5 | 38 | Clear |
| `mt-beartooth-forward` | MT | 17.854 | 50 | 44 | 38 | 380 fault findings |
| `nc-blue-ridge-forward` | NC | 7.094 | 15 | 10 | 38 | 40 fault findings |
| `nh-kancamagus-forward` | NH | 7.292 | 5 | 4 | 38 | 2 fault findings |
| `nm-sandia-crest-forward` | NM | 5.489 | 17 | 12 | 38 | 36 fault findings |
| `nv-red-rock-forward` | NV | 10.386 | 27 | 23 | 38 | 96 fault findings |
| `ny-manhattan-forward` | NY | 3.596 | 1 | 0 | 38 | Clear |
| `ok-talimena-forward` | OK | 13.025 | 3 | 4 | 38 | Clear |
| `or-pacific-coast-forward` | OR | 18.441 | 61 | 43 | 38 | 232 fault findings |
| `or-wa-interstate-bridge-forward` | OR → WA | 5.847 | 16 | 10 | 38 | 64 fault findings |
| `pa-pittsburgh-forward` | PA | 5.755 | 10 | 2 | 38 | Clear |
| `ri-newport-forward` | RI | 4.070 | 11 | 7 | 38 | Clear |
| `tn-smokies-forward` | TN | 4.146 | 5 | 4 | 38 | Clear |
| `tx-big-bend-forward` | TX | 18.327 | 10 | 14 | 38 | Clear |
| `va-skyline-forward` | VA | 4.394 | 5 | 2 | 38 | Clear |
| `or-wa-interstate-bridge-reverse` | WA → OR | 5.873 | 14 | 4 | 38 | 36 fault findings |
| `wa-deception-pass-forward` | WA | 5.394 | 15 | 6 | 38 | Clear |
| `wy-yellowstone-forward` | WY | 2.533 | 6 | 4 | 38 | Clear |

## Seeded national stress

The same 42 directional routes with 48 seeded pace variants each yielded **2,016 drives** in the
same 35 states, 14,096.943 simulated km, 1,111,753 clean fixes, and 19,572 clean warnings.
Again, there were **0 changed fixes** in candidate RYDU, baseline SQLite and baseline RYDU,
each compared with candidate SQLite. The stress set includes the 42 matrix drives, so the
two drive counts are not additive.

One seeded fault per drive on both candidate stores produced 4,032/4,032 injected runs
covering all 19 faults, with 2,023,854 faulty fixes, 0 crashes or timeouts and 60,856 KiB
maximum observed process RSS. The four-worker run finished in 757.436 s (Linux operation
`01M8R1RR68C89Q4EJHN5E12STN`); the longest shard subprocess took 18.327 s.
Launch coverage recorded 1,968 confirmed transitions and 0 assertion failures.

The stricter fault gate still failed: 936 higher limits in 43,702 common-curve comparisons,
2,416 warnings flagged after a pass, 2,076 repeats, 1,862 along-route range flags,
0 radial range flags in 12,634 checks, and 10 missed post-warmup member opportunities.
Two Hawaii pace variants reached 13 cues within 1 km against the 12-cue limit (four flags
counting both stores); the maximum in 60 s stayed below its limit at 10. GPS reacquired in
858/860 outage arms; 606 subsequently warned, at a median of 38 s and a maximum of 514 s.
Those latencies include driving to the next qualifying curve.

## Recorded GPS inputs

| Source | State | Drives | Native fixes | Nominal 1 Hz fixes | km |
| --- | --- | ---: | ---: | ---: | ---: |
| [comma2k19](https://huggingface.co/datasets/commaai/comma2k19), comma.ai, MIT | CA | 1 | 579 | 60 | 1.00 |
| [NYC telematics](https://doi.org/10.5281/zenodo.6647220), Jinwoo Jang, Patrick Alrassy and Andrew Smyth, CC BY 4.0 | NY | 16 | 143,907 | 15,634 | 67.41 |

The comma2k19 sample uses a u-blox receiver's GPS, speed and bearing; the NYC logs use GPS positions,
speed joined from OBD (assumed km/h) and course derived from successive GPS positions. Neither
provides calibrated accuracy fields for replay; those are supplied by the converter. The tracks are
already noisy and have no independent pass ground truth. The 1 Hz mode keeps the first recorded fix
in each elapsed second; it does not interpolate missing fixes. No raw recordings are checked in.

```bash
W="$HOME/.capy/work/ws23-a"
mkdir -p "$W"
uv run --with numpy tools/replay/corpus_fetch_traces.py --out "$W/public-real.jsonl"
uv run --with numpy tools/replay/corpus_fetch_traces.py --native --out "$W/public-real-native.jsonl"
sha256sum "$W"/public-real*.jsonl
```

Nominal and native JSONL SHA-256: `cacc7fe65e73046d5f0d43a7ed91ae739660389b9811bd27267bfaefe2129713`
and `9e1e8c26e95f14190e11bdb8fce41c7988b2728e28fc084209c7b54c7fc3a360`. The 17 nominal drives
produced 13 warnings and 0 changed fixes in each of the three comparisons against candidate SQLite.
The 68.413 km comparison took 8.097 s with 56,232 KiB peak process RSS. Reproduce below.
The [derived trace manifest](../../tools/replay/corpus_real_trace_ids.json) contains IDs and
per-row SHA-256 only, never coordinates or recorded timestamps.

OpenStreetMap's [trace-point API](https://wiki.openstreetmap.org/wiki/API_v0.6#GPS_traces)
is not used as a source: one I-280-area request returned 5,000 timestamped points across 102
segments, but none passed the 500 m and plausible driving-speed screen. A larger request returned
503. The API can mix transport modes and withhold segment ordering. The
[API policy](https://operations.osmfoundation.org/policies/api/) discourages repeated read-only
use, and the [licensing group's GPX discussion](https://osmfoundation.org/wiki/Licensing_Working_Group/Minutes/2026-08-17)
does not establish a clean redistribution path for this sampling workflow. OSM **road centerline**
data used to synthesize fixes is separate: © OpenStreetMap contributors,
[ODbL 1.0](https://www.openstreetmap.org/copyright).

The Kaggle T-Drive listing did not establish reusable terms or US coverage. The
[I-24 trajectory sample](https://doi.org/10.5281/zenodo.6419937) was not used; the data README requests
contact for access to the underlying data. No competition or login-gated downloads enter the corpus.

## Reproduction

The integration baseline is `0112d448acd492d1cf2f62b8f881a968da841eb0`.
Use Linux, Swift 6.2.1, Python 3.12 and the [national build artifacts](national-offline-validation.md).
The WS10b inputs have these exact SHA-256 values:

| Artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| `reference.sqlite` | 6,523,146,240 | `247e4a6f03798a4c4b37c0ddd5aebc0c5ef8f3dd195b8e8d83e814ae4002fa87` |
| `us_exact.rydu` | 197,717,693 | `d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617` |

```bash
W="$HOME/.capy/work/ws23-a"
python3 tools/replay/corpus_routes.py --gpx-only --out "$W/simulator"
python3 tools/replay/corpus_routes.py --reference "$W/reference.sqlite" \
  --arkansas ios/RydAR/curves.sqlite --out "$W/routes-pinned"
bash tools/replay/run_corpus.sh "$W/national" "$W/routes-pinned/routes.jsonl" \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" --seed 23 --jobs 4 --batch-size 5 --report-only
python3 tools/replay/corpus_routes.py --reference "$W/reference.sqlite" \
  --arkansas ios/RydAR/curves.sqlite --out "$W/routes-stress" --seed 23 --variants 48
python3 tools/replay/corpus_replay.py --drives "$W/routes-stress/routes.jsonl" \
  --replay "$W/national/candidate-build/release/replay" \
  --baseline "$W/national/baseline-build/release/replay" \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" --seed 23 --jobs 4 --batch-size 24 \
  --fault-mode one --work "$W/stress-outputs" --out "$W/stress-results.json" --report-only
bash tools/replay/run_corpus.sh "$W/recorded" "$W/public-real.jsonl" \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" --fault-mode none
bash tools/ci/drive_corpus.sh "$W/smoke"
```

`--report-only` collects fault failures without making them the process exit status; the JSON
still says `"pass": false`. It never bypasses an exact-comparison, coverage or resource failure.

The offline Arkansas fixture smoke had 8 drives, 598 fixes, 16 warnings and zero changed fixes
against the pinned engine. The initial clean-only smoke took 57.5 s including both clean Swift
builds. CI uses all 19 faults on those eight fixtures in report-only mode while keeping clean
parity and launch sidecar verification strict.

The separate simulator-paced export produced 42 matched GPX/JSON pairs at 10 m/s and 1 Hz,
with 29,451 clean replay fixes, 12 default Arkansas warnings, and 301 national warnings.
The two national stores produced identical warning sidecars. The timings are Linux replay
references, not iOS simulator observations; see the [playback and regeneration commands](../maintainers/drive-corpus.md#simulator-handoff).

The 42-drive synthetic JSONL has SHA-256
`e1240374a67862efa8dd754d1af78612750dec437c99d5c1da0e2e17931ae7ba`.
The 2,016-drive input has SHA-256
`3d7f1df5531fcba752513f8572d48321d35448f3bbb11825bc4c382233c34068`.
The 183,493-byte [geometry bundle](../../tools/replay/corpus_route_geometry.json.gz) contains
reduced, hash-pinned OSM centerlines and Census boundary geometry, not GPS recordings.
The real roads are routed with [OSRM](https://project-osrm.org/); the conflated curve store
supplies independent curve alignments where geometry fits the route unambiguously. This uses actual
continuous centerlines rather than extending curve endpoints along synthetic straight lines.

## Public Arkansas Kaggle cross-check

These two private Ubuntu 24.04 CPU sessions use the checked-in Arkansas assets only and are not
national-store or baseline comparisons. Every downloaded file passed `sha256sum -c SHA256SUMS`;
both reports match local runs after excluding resource measurements and scratch paths.

| Notebook under `aravhawk` | Session | Clean drives / fixes | Fault runs / fixes | Replay / total s | Peak RSS, KiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| `ws23-a-ar-fault-shard-0` v1 | 376527285 | 4 / 504 | 76 / 8,229 | 13.513 / 123.654 | 38,648 |
| `ws23-a-ar-fault-shard-1` v1 | 376527287 | 4 / 489 | 76 / 7,963 | 10.769 / 86.948 | 38,684 |

152/152 variants were injected across 19 faults. There were 0 higher speeds in 357 comparable
members, 0 radial shorts in 68 grouped-member checks, 33 along-route shortfalls, two repeats and
one post-pass flag. Neither shard passed the complete fault gate. There were no resource or
launch-coverage failures; these fixtures do not cross a border.

```bash
python3 tools/replay/corpus_kaggle.py --ref 925e39c37e04de3426b654f5241d9dcc6a7c5c86 --out "$W/notebooks"
```

Submit both generated scripts as private, Internet-enabled CPU notebooks. Source archive SHA-256:
`d78efdc40f2086d7d2cf8c1bb81c5232880b5ce5ff82ed42fa8d19930cbff614`.
The notebook emits the exact commands and toolchain in `provenance.json`. No national artifacts
or recorded traces were uploaded.

## Haden four-fix reproducers

The clean engine says 900 ft (274.320 m). Its farthest member is 274.089 m away in a
straight line, so it passes PR #33's radial measurement. The routed distance to the same
member's exit is 287.338 m, so the stricter along-road check fails.
The 8 m jitter input changes the clean 10 mph grouped cue to a 17 mph standalone cue for
`007-517-1495`. That is a higher spoken limit for the same member; it is not evidence that
the member's standalone advisory computation increased.

```bash
python3 tools/replay/corpus_check_case.py "$W/smoke/candidate-build/release/replay" \
  fixtures/synthetic/haden-fault-replay.jsonl
```

Other witnesses use the generated route and retain the original clean replay as the oracle:

| Drive ID | Fault | Violation and curve | Reduced fault fixes |
| --- | --- | --- | ---: |
| `ak-rainbow-valley-forward` | `gps_jitter_3m` | `warning_after_pass`, `02020-6-21431`: t=90 s, 116.875 m past the projected exit; also present in the full clean replay | 3 |
| `ar-haden-reverse` | `teleport_outliers` | `repeat_warning_same_pass`, `007-517-1492`; the reduced case retains the injected outlier at t=69 s | 5 |
| `nm-sandia-crest-forward` | `dropout_30s` | `missing_warning_after_dropout`, `35001-13-286302`; GPS accepted at t=162 s and a different warning recovered at t=183 s | 141 |
| `hi-tantalus-forward-p5` | `gps_jitter_15m` | `max_warnings_per_km`; 13 cues against a limit of 12; no single curve ID | 208 |

To reproduce any row, set `ID`, `FAULT`, `KIND`, and optionally `CURVE` from the table.
Use `DRIVES="$W/routes-stress/routes.jsonl"` for the Hawaii pace variant:

```bash
R="$W/national/candidate-build/release/replay"
B="$W/national/baseline-build/release/replay"
curve_opt=()
if [[ -n ${CURVE:-} ]]; then curve_opt=(--curve "$CURVE"); fi
python3 tools/replay/corpus_replay.py --replay "$R" --baseline "$B" \
  --drives "${DRIVES:-$W/routes-pinned/routes.jsonl}" --only "$ID" --fault "$FAULT" --seed 23 \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" \
  --out "$W/case.json" --work "$W/cases" --report-only
CASE="$(jq -r .work "$W/case.json")/0000/failure-fault_old-$KIND.jsonl"
python3 tools/replay/corpus_check_case.py "$R" "$CASE" --arm old \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" \
  --reduce "$KIND" "${curve_opt[@]}" --reduced-out "$W/reduced.jsonl"
python3 tools/replay/corpus_check_case.py "$R" "$W/reduced.jsonl" --arm old \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" --expect-clear
```

The last command fails when the condition is reproduced. Dropout reduction keeps the complete
callback window from before the gap through the projected passage; it cannot make a false missing
warning by deleting the observation window.

## Real drive only

- Native iPhone Core Location behavior under trees, between tall buildings, or emerging from a
  tunnel: replay injects predetermined errors and cannot measure the actual fix age, horizontal
  accuracy, heading error, multipath correlation, or reacquisition time.
- What the driver hears and when: replay observes the chosen phrase, not AVAudioSession routing,
  Bluetooth/CarPlay delay, interruption/resume, actual voice overlap, or cabin audibility.
- Locked/background duty cycle and device endurance: replay can thin fixes but cannot prove
  iOS delivery while locked or suspended, thermal behavior, sustained battery use, or memory pressure.
- Physical warning usefulness: replay cannot verify that road inventory, surface, bank, sightline,
  vehicle response, mounting, or the actual time and distance available to a driver match the model.
