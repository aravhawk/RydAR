# Drive corpus and engine stress

**Release gate: pending the full national run.** These are Linux replays through the production
Swift warning engine, not simulator or on-road results. The inputs, comparisons, and pass criteria
are specified in the [replay contract](../maintainers/drive-corpus.md).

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
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" --seed 23 --jobs 4 --batch-size 5
bash tools/replay/run_corpus.sh "$W/recorded" "$W/public-real.jsonl" \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" --fault-mode none
bash tools/ci/drive_corpus.sh "$W/smoke"
```

The offline Arkansas fixture smoke had 8 drives, 598 fixes, 16 warnings and zero changed fixes
against the pinned engine (28 Python tests; 57.5 s including both clean Swift builds).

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
