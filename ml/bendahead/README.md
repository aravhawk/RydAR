# BendAhead: which bends make drivers slow before entry

BendAhead scores each bend on the road ahead by how likely drivers are to slow by 3 m/s or more before they reach it, and where that slowdown starts. It reads only the road's centerline geometry, in travel order. It does not read live traffic, reports, or the network.

The model ranks and prioritizes bends only. It never sets an advisory speed and never suppresses, delays, or silences a warning.

## Status: not yet run on Argoverse 2

**No held-out result exists yet.** The code, the locked split rule, the tests, and the on-device ranker are done. The Argoverse 2 run has not happened, because the build sandbox had no route to the Argoverse S3 bucket or to PyPI, and no AV2 data on disk. The headline, the per-city tables, the failure analysis, and the iPhone latency all come from `run_av2.sh` on a machine that has the data. Until that run is done, nobody should claim that BendAhead beats the fixed rule or that travel order matters.

The numbers below under "Synthetic smoke run" come from a made-up world that has order built in. They show that the pipeline can find an order effect when one exists, and that the ablation removes it. They say nothing about real drivers.

## The question

Two bends with the same tightest radius can differ: one tightens late, one opens up. The Slowdown Horizon thesis says the order of the geometry predicts where drivers slow, beyond what a single radius tells you. The test compares three methods on two cities that stay sealed until the final evaluation:

| Method | Input | Code |
|---|---|---|
| BendNet (the model) | 41-station curvature profile from 80 m before entry to 80 m after, in travel order | `model.py`, `train.py` |
| Best fixed rule | Single-curve summaries: min radius, RydAR physics speed, turn angle, length, and combinations, tuned on train cities | `baselines.py` |
| Ablation (same model, no order) | Same network, same training, fed the curvature distribution of the same road with order removed | `geometry.order_free_profile` |

If the ablation matches the model, order does not matter and the thesis fails. `evaluate.py` prints that verdict from the bootstrap interval.

## Data and labels

- **Source:** Argoverse 2 Motion Forecasting, train and val splits: 11 s scenarios at 10 Hz, with the local HD map. The AV2 test split is not used because it hides the future, so it has no observed approach.
- **Passes:** vehicles whose track AV2 marks scored or focal, with at least 30 samples. Each track is matched to lane segments (2.5 m, 45 degrees), chained through successors, and extended up to 100 m backward and forward by the straightest predecessor or successor. The extension is geometric, so the road a feature sees does not depend on how fast the vehicle drove.
- **Bends:** same-sign runs on the 1 m resampled centerline with radius at most 150 m, at least 15 degrees of turn, and minimum radius at most 100 m. Curve entry is the first point of the run. Bend identity is city plus the lane segment at the apex.
- **Label (whether):** the largest speed drop between two samples inside the 60 m before entry, ending at or before entry, is at least 3.0 m/s. The approach must be observed for at least 40 m. Passes whose speed never exceeds 2 m/s in the window are excluded as queued traffic.
- **Label (where):** for slowdown passes, the distance before entry of the first sample 1 m/s below the drop's starting peak.
- **No leakage:** features come only from map centerlines (`features.profile`, `features.profile_order_free`, `features.scalars`). Speeds, stops, lead vehicles, and the intersection flag are stored under `meta` for failure analysis and never reach a model. `test_features_do_not_depend_on_speed` checks this: scaling a track's speeds leaves every feature unchanged.

## The locked split

`split_manifest.json` was written before any training and does not depend on the data:

- Train: Austin, Detroit (AV2 writes "dearborn"), Miami, Palo Alto.
- Sealed: Pittsburgh, Washington, D.C. `extract.py` writes them to a separate `sealed/` directory. `split.load_train` never opens it. `split.load_sealed` raises unless `evaluate.py` passes `--unseal`.
- Validation (early stopping and the small hyperparameter grid): train-city passes whose apex falls in a 500 m tile with `sha256("bendahead-v1:{city}:{tx}:{ty}") % 5 == 0`. Whole tiles move together, so a bend never sits on both sides.
- `split.py lock` writes `split_lock.json` once: counts and the sha256 of the sorted example ids per partition. `train.py` and `evaluate.py` refuse to run if the data no longer matches. Commit the lock file before training.
- `evaluate.py` appends each unsealing to `seal_log.jsonl`. It refuses to open the sealed cities for a second, different frozen run unless `--reuse-seal` is given, and then every table says the seal was reused.

## Metrics

- **Headline:** reviewing the top 10% of sealed-city bends by score, the share of all observed slowdown passes that fall on those bends. Model versus best fixed rule, with a 95% bootstrap interval over bends (seed 20260101, 1,000 draws). The target is +10 percentage points; the report prints the measured gap and whether it met the target.
- **Per sealed city:** the same catch for model, fixed rule, and ablation, with intervals for model minus fixed and model minus ablation; pass-level AUROC, average precision, and Brier; and onset-distance MAE ("where") with its intervals.
- **Seeds:** the model is the mean of three networks (seeds 0, 1, 2). Per-seed catch is reported so a lucky seed is visible.
- **Failure analysis** (`failures.py`): slowdowns caught by the model only, by the fixed rule only, and by neither; top-10% bends with no slowdown; per-slice AUROC and MAE (intersection, stop, lead vehicle, S-bend, guessed junction, truncated road, radius, turn, approach speed); a "miss lift" per slice; and the worst cases with scenario ids for a person to open in the AV2 map viewer. The slices are leads for the "why". They do not prove a cause.

## Ablation design note

Sorting the 41 stations, or sorting a window anchored at entry, still leaks order. A bend that starts sharp crosses the entry threshold earlier on its curvature ramp than one that starts gently, so the share of curved samples in the window tells them apart. In the synthetic order-only world, those versions of the ablation came within 1 to 2.5 points of the model. `order_free_profile` therefore sorts every 1 m sample from 80 m before the bend starts to 80 m after it ends. That window covers the same road in either travel direction (`test_order_free_input_is_unchanged_by_driving_the_road_backwards`) and at least as much road as the profile. It knows at least as much as the model about how sharp the bend is and for how long.

## Synthetic smoke run (pipeline check, not a result)

`smoke.sh` builds a world where drivers slow only when the first 15 m of a bend is tight, using two mirror-image shapes with the same radii. It then runs every step, including Swift parity. Seed 0, 200 bends per city, 4 passes per bend:

| Sealed (synthetic) | Model | Fixed rule (`radius_plus_length_w2.0`) | Ablation | Oracle ceiling |
|---|---:|---:|---:|---:|
| Catch at top 10% of bends | 29.0% | 17.2% | 16.9% | 33.4% |

Model minus fixed is +6.0 to +16.8 points; model minus ablation is +6.9 to +17.4 points. In this world, only order separates the shapes, and the ablation does no better than the fixed rule. That is the expected result, so the ablation does remove order.

## On-device

`export.py` writes `bendahead_ondevice.json`: the geometry constants and the three-seed ensemble. `swift/` is a dependency-free Swift package (`BendAheadKit`) that does the whole on-phone path: resample, curvature, bend detection, profile, and the ensemble forward pass. It needs no Core ML, no network, and no extra download. `bendahead-bench` checks parity against Python and times the path.

Measured in the build sandbox, with the synthetic-trained weights (the architecture and cost match a real run with the same hidden size):

| | Value |
|---|---|
| Parameters | 2,118 (3 x 706, hidden 16); hidden 8 would be 3 x 362 |
| Weights in memory | 16.9 KB as Float64 |
| Export file | 47 KB JSON |
| Python/Swift parity | 32 bends: identical bends; max score difference 8e-14 |
| Latency per 267 m road, all steps | 9.5 us median, 12.9 us p99 |
| Latency per forward pass (3 nets) | 1.2 us median |
| Peak RSS of the bench process | 20.3 MB, of which 16.4 MB is the Swift runtime before loading |
| Machine | Linux x86_64 sandbox, `swift build -c release`, Swift 6.2.1 |

**These are not iPhone numbers.** No iPhone or Mac was available. To measure on iPhone-class hardware, build `bendahead-bench` on an Apple-silicon Mac (a stand-in) or link `BendAheadKit` into a research-build test target on a device, then run it with the exported files. The work per bend is about 2,000 multiply-adds plus a few thousand trig calls for curvature, so it should stay far below a millisecond on an A-series chip. That expectation is not a measurement.

### Integration gap

The phone's curve table (`Contracts/curve.sql`) stores each curve's own coordinates. It does not store the straights between curves or how ways connect. BendAhead needs the travel-order centerline from 80 m before entry to 80 m after. On the phone, that means stitching adjacent curves along a matched route, or shipping road polylines. Neither exists today. AV2 lane centerlines are also surveyed HD-map lines, while RydAR's 10,492,379 curves (`web/content/curve-totals.json`) come from OSM and state GIS lines with different vertex spacing and noise. No result here covers those curves.

## License: research build only

Argoverse 2 is published under CC BY-NC-SA 4.0 (non-commercial, ShareAlike), plus the Argoverse terms of use. The sandbox had no network, so those terms were not re-read for this change. Check https://www.argoverse.org before any release decision. Weights trained on AV2 are **not cleared** for the public app:

- `bendahead.LICENSE_STATUS = "research-only"`. `export.py --public` refuses while it says that.
- `export.py` refuses to write anywhere under `ios/`. The weights stay in `ml/runs/` (gitignored).
- Each exported file carries `"license_status": "research-only"` and `"distribution": "research-build-only"`.
- ShareAlike may also reach the weights, as with StreetSurfaceVis in `docs/results/datasets.md`. That is a legal question for the maintainers.
- The fixed ranking fallback (`FALLBACK_SPEC.md`) uses no trained weights and carries no dataset terms.

## Reproduce

Python 3.12. The tests and the synthetic run use only the standard library. The AV2 extract step needs `pyarrow`.

```bash
# Tests (about 5 s) and the Swift unit tests
python -m unittest ml.tests.test_bendahead
(cd ml/bendahead/swift && swift test)

# Synthetic end-to-end, including Swift parity and latency (about 70 s)
ml/bendahead/smoke.sh

# The real run (see the script header for the s5cmd download)
python -m pip install pyarrow
ml/bendahead/run_av2.sh /path/to/av2/motion-forecasting
```

The steps in `run_av2.sh`, all from `ml/`:

```bash
python -m bendahead.extract  --av2-root $AV2 --out data/bendahead/examples --workers 8
python -m bendahead.split lock   --examples data/bendahead/examples      # once; commit split_lock.json
python -m bendahead.train    --examples data/bendahead/examples --out runs/bendahead
python -m bendahead.evaluate --examples data/bendahead/examples --run runs/bendahead --out runs/bendahead/sealed --unseal
python -m bendahead.failures --pred runs/bendahead/sealed/predictions.jsonl.gz --out runs/bendahead/sealed/failures.md
python -m bendahead.export   --run runs/bendahead --out runs/bendahead/ondevice
```

Seeds: model 0, 1, 2; bootstrap 20260101 with 1,000 draws; validation salt `bendahead-v1`; synthetic world seed 0; parity fixture seed 7. The grid is hidden 8 or 16 by L2 1e-4 or 1e-3. Training is Adam with lr 3e-3, batch 64, at most 40 epochs, and patience 6 on validation average precision. The config is the one with the best validation catch.

## Known risks to check when the real numbers come in

- **Urban data, rural app.** AV2 is six US cities. Many of its bends are intersection turns, where signals, stop signs, and right-of-way drive slowdowns that no geometry can see. The failure analysis splits out `in_intersection` and `stopped`. A model that wins only inside intersections does not support RydAR's use.
- **Lead vehicles.** A slowdown behind another car is labeled a slowdown. `lead_frac` measures how often a vehicle was within 30 m ahead in the same path.
- **Selection.** A pass needs 40 m of observed approach within an 11 s window, so slow approaches are under-sampled.
- **Repeat passes.** AV2 scenarios can overlap in time, so one physical pass may appear twice. That affects counts within a city but does not cross the city split.
- **Small sealed bends count.** The headline interval is over bends. With few bends, it will be wide. Report it as measured.

## Files

| File | Job |
|---|---|
| `split_manifest.json` | The split rule, label definition, seeds (locked before training) |
| `split.py` | Partitioning, `lock` and `verify`, the sealed-read guard |
| `av2_io.py` | AV2 parquet and map JSON to plain dicts |
| `geometry.py` | Resampling, curvature, bend detection, profile, order-free profile, physics speed |
| `extract.py` | Lane matching, path building, labels, slice metadata |
| `baselines.py` | Fixed-rule family and tuning |
| `model.py` | BendNet (pure Python, Adam) |
| `train.py`, `evaluate.py`, `failures.py`, `export.py` | The pipeline |
| `synthetic.py`, `smoke.sh` | The synthetic world and the end-to-end check |
| `swift/` | `BendAheadKit` and `bendahead-bench` |
| `FALLBACK_SPEC.md` | What ships if the model loses |
