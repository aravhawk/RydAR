# BendAhead: which bends make drivers slow before entry

BendAhead scores each bend by how likely drivers are to slow by at least 3 m/s before they reach it, and where that slowdown starts. It reads only the road's centerline geometry, in travel order. It does not use live traffic, reports, or the network.

The model ranks and prioritizes bends only. It never sets an advisory speed and never suppresses, delays, or silences a warning. Nothing in `ios/` uses it.

## Result: the model did not beat the fixed rule, and order did not help

These come from one sealed evaluation on Argoverse 2 (AV2), Pittsburgh and Washington, D.C. The split was locked in commit `8fcc7d0` before training. Frozen run `14b4dd0c`. One model was evaluated on the sealed cities. `seal_log.jsonl` shows two openings, both for that same frozen run: the eval run (50529221750), and an unintended re-run (50530618037) started when the merge to main carried `trigger.json`. The re-run produced identical tables. Nothing was retrained or tuned between the two. The workflow now ignores pushes to main. The full tables are in [`results/sealed_results.md`](results/sealed_results.md).

**Headline:** reviewing the top 10% of sealed-city bends by model rank catches **11.9%** of observed slowdowns. The best fixed rule catches **11.6%**. That is +0.3 percentage points (95% bootstrap interval over bends, -1.2 to +1.8). The target was +10 points; it was not met.

| Top 10% of bends: share of observed slowdowns caught | Pittsburgh | Washington, D.C. | Both |
|---|---:|---:|---:|
| Bends / passes / slowdown passes | 5,834 / 12,362 / 3,169 | 3,130 / 6,050 / 1,605 | 8,964 / 18,412 / 4,774 |
| BendNet (travel order) | 11.8% | 11.8% | 11.9% |
| Best fixed rule (`radius_plus_length_w2.0`, tuned on train cities) | 11.5% | 12.1% | 11.6% |
| Same model, order removed (ablation) | 12.9% | 14.6% | 13.6% |
| Model minus fixed, 95% CI (pp) | -1.8 to +2.1 | -2.6 to +2.4 | -1.2 to +1.8 |
| Model minus ablation, 95% CI (pp) | -3.3 to +0.7 | -4.7 to -0.5 | -3.1 to -0.3 |
| Reference: random order (mean of 200) | 10.0% | 10.0% | 10.0% |
| Reference: oracle (true slowdown rate per bend) | 33.9% | 33.0% | 33.6% |

| Pass level | AUROC model / fixed / ablation | Where: onset MAE, model / fixed / ablation (m) |
|---|---|---|
| Pittsburgh | 0.584 / 0.558 / 0.583 | 9.3 / 9.4 / 9.5 |
| Washington, D.C. | 0.560 / 0.530 / 0.568 | 9.8 / 10.0 / 10.1 |
| Both | 0.577 / 0.550 / 0.576 | 9.5 / 9.6 / 9.7 |

What this means:

- **Whether:** the model ties the fixed rule; the interval includes 0. All three methods are only 2 to 4 points above random ordering. The oracle shows these bends do differ (33.6%), so geometry alone captures little of what makes drivers slow in this data.
- **Order:** the order-removed ablation beat the model on both cities pooled (interval -3.1 to -0.3 points), and on D.C. alone. **The Slowdown Horizon thesis is not supported by this test.** The ablation was a control, not a pre-registered candidate. Its 2.0-point lead over the fixed rule is post hoc and is not a reason to ship it.
- **Where:** the model's onset error is 0.1 to 0.2 m lower than a constant guess at about 9.5 m. That interval excludes 0, but the gain is far too small to matter for a warning placed 100 to 450 m ahead.
- **Decision:** ship the fixed ranking fallback ([`FALLBACK_SPEC.md`](FALLBACK_SPEC.md)), not the model.

## Failure analysis

Full slices and the worst cases with AV2 scenario ids: [`results/failures.md`](results/failures.md).

- **The data is mostly intersection turns.** 83% of sealed passes (15,258 of 18,412) have the bend apex inside an AV2 intersection lane, and 76% have a minimum radius under 20 m. There, signals, stop signs, and right of way decide who slows, and geometry cannot see any of them. Inside intersections, the model's AUROC is 0.558 and the fixed rule's is 0.536.
- **Curves like RydAR's are scarce, and they are where the model does worst.** In the 1,617 passes with a minimum radius of 50 to 100 m, the model's AUROC is 0.480, below random, and its miss lift is 1.11. The ablation scores 0.548 there and the fixed rule 0.407. The worst-ranked misses are gentle D.C. bends (87 to 88 m radius, 15 to 27 degrees) where drivers slowed about 4.5 m/s from 11 m/s with no lead vehicle. Nothing in the geometry predicts those slowdowns.
- **Lead vehicles matter.** In 6,958 passes, a vehicle was within 30 m ahead for more than half the approach. There, AUROC drops to 0.558 for the model and 0.550 for the ablation. The fixed rule scores 0.541, so the model is barely ahead.
- **False alarms:** 493 of the model's 897 top-10% bends had no observed slowdown.
- **Model and fixed rule miss different passes but the same amount.** 404 slowdown passes were caught by the model only and 392 by the fixed rule only; 3,814 of 4,774 were caught by neither.

## Data and labels

- **Source:** AV2 Motion Forecasting, train and val splits: 224,896 scenarios, 11 s at 10 Hz, with each scenario's map. The test split hides the future, so it is not used. The data was downloaded from the public bucket (`s3://argoverse/datasets/av2/motion-forecasting`) by 24 GitHub Actions runners.
- **Passes:** vehicle tracks in the unscored, scored, or focal AV2 categories, with at least 30 samples. That is 907,360 moving tracks. Each track is matched to lane segments, and the lane chain is extended up to 100 m back and forward by the straightest predecessor or successor. The extension is geometric, so a feature never depends on how fast the vehicle drove. Each track contributes one pass per bend.
- **Bends:** same-sign runs on the 1 m resampled centerline with radius at most 150 m, at least 15 degrees of turn, and minimum radius at most 100 m. Curvature is the heading change over ±10 m. Entry is the start of the run.
- **Label (whether):** the largest speed drop inside the 60 m before entry is at least 3.0 m/s. The approach must be observed for at least 40 m. **Label (where):** the distance before entry where speed first falls 1 m/s below the drop's starting peak.
- **Volume:** 732,911 bend candidates. 56,025 passes kept; most of the rest (487,810) were dropped because the 11 s window did not show 40 m of approach. Train cities: 37,613 passes (31,695 train, 5,918 validation, in 500 m tiles). Sealed: 18,412. Counts are in `av2_extract_summary.json` and `split_lock.json`.
- **No leakage:** features come only from map centerlines. Speeds, stops, lead vehicles, and the intersection flag sit in `meta`, which no model reads. `test_features_do_not_depend_on_speed` checks this.

## Methods

| Method | Input | Code |
|---|---|---|
| BendNet | 41-station curvature profile, 80 m before entry to 80 m after, in travel order; one tanh layer; mean of seeds 0, 1, 2 | `model.py`, `train.py` |
| Fixed rules | min radius, RydAR physics speed, turn angle, length, and combinations; the best on train cities is frozen | `baselines.py` |
| Ablation | the same network on the sorted curvature distribution of the same road, in a window anchored on both ends of the bend | `geometry.order_free_profile` |

The grid was hidden size 8 or 16 by L2 1e-4 or 1e-3, chosen by validation catch. The order model used hidden 8; the ablation used hidden 16. Training was Adam with lr 3e-3, batch 64, at most 40 epochs, and patience 6 on validation average precision. The fixed rule picked on train cities was `-ln(min radius) + 2 ln(bend length)`. The training log is in `results/train.log`, and `results/frozen.json` holds the configs and weight hashes.

The ablation window covers the same road in either travel direction. A sorted window anchored at entry still leaks order through where entry falls on the curvature ramp: in a synthetic world built so that only order matters, that version came within 1 to 2.5 points of the model. The final ablation dropped to the fixed rule's level in that world, as it should. (The synthetic world checks the pipeline only; `smoke.sh`.)

## On-device

`export.py` writes the geometry constants and the three-seed ensemble. `swift/BendAheadKit` is dependency-free Swift: resample, curvature, bend detection, profile, forward pass, and `FixedBendRanker` for the fallback. It needs no Core ML, no network, and no download. Measured with the real frozen weights by `bendahead-bench` in the eval run:

| | Apple silicon (`macos-15-arm64` GitHub runner) | Linux x86_64 runner |
|---|---:|---:|
| Python/Swift parity (32 bends; model, profile, fallback score) | identical bends, max score difference 4e-15 | same |
| One 267 m road, all steps, median / p99 | 7.7 / 36.3 µs | 9.6 / 14.5 µs |
| Forward pass, three nets, median / p99 | 0.9 / 2.5 µs | 1.5 / 1.5 µs |
| Peak RSS of the bench, before load / after | 2.7 / 9.0 MB | 16.8 / 23.0 MB |
| Parameters / weights in memory / file | 1,062 / 8.5 KB / 22.6 KB | same |

The `BendAheadKit` tests pass on an iPhone simulator under Xcode (`results/ios-sim-tests.txt`). The Mac runner is an Apple-silicon stand-in, not an iPhone: no physical iPhone was available. The work is about 1,000 multiply-adds per bend, so it should stay in the microseconds on an A-series chip. That last point is an estimate, not a measurement.

## Integration: road sequences from the app's curve records

The phone stores each curve's own polyline, not the road between curves. `road_sequences.py` rebuilds the travel-order road from 80 m before each curve to 80 m after it, in both directions, from the curve records alone.

- Curves are grouped by chain: the `<fips>-<zone>` id prefix plus the road name, ordered by index. Consecutive curves up to 400 m apart are stitched. Overlapping vertices are trimmed so the road never doubles back.
- A gap between stored curves is road the builder found gentler than its 600 ft threshold. It is filled with a cubic Hermite curve that leaves one curve and enters the next on their circle-fit tangents. On 400 synthetic gaps with radius 183 to 2,000 m, this gave a median profile error of 0.032 and no false bends. A straight chord gave 0.049 and 11 false bends (`test_hermite_fill_tracks_a_gentle_gap_better_than_a_chord`).
- National input is `us_exact.rydu` (release `data-us-exact-v1`), read with the app's own `RydUStore` through `tools/replay export-lines`. Arkansas input is the shipped `curves.sqlite`, keeping only rows that pass `canWarn`.

Coverage over all **10,492,379** curves in `web/content/curve-totals.json`: 10,339,070 from RYDU plus 153,309 from Arkansas, an exact match. Details are in [`results/road_sequences_coverage.json`](results/road_sequences_coverage.json).

| Of 20,984,758 directional sequences | Share |
|---|---:|
| BendAhead detects the stored curve as a bend | 89.6% |
| Full 80 m of road known before entry | 43.6% |
| Full 80 m known on both sides | 25.6% |
| No filled gap in the window | 34.9% |

Where the chain ends, the road beyond it is unknown and reads as straight, the same convention as a truncated AV2 lane. On the app's 5 m-vertex lines, a ±3 m curvature window read 11% of matched bends at under 10 m radius, which is vertex noise. The ±10 m window used everywhere now reads 0.07%. BendAhead's minimum radius is still smaller than the app's stored radius (median ratio 0.66), so the two radii are not interchangeable. **No result here measures BendAhead on RydAR's curves.** AV2 has no rural roads, and RydAR curves have no observed speeds.

## License: research build only

The Argoverse 2 terms (CC BY-NC-SA 4.0, as recorded in `docs/results/datasets.md`) were not re-read here. argoverse.org returned 403 to this environment. The trained weights are **not cleared** for the public app:

- `bendahead.LICENSE_STATUS = "research-only"`. `export.py --public` refuses to run, and the export refuses to write under `ios/`.
- No weights are committed. Only their hashes are, in `results/frozen.json`. Predictions are not committed either, because they carry AV2-derived trajectories.
- The fallback that ships uses no trained weights and carries no dataset terms.

## Reproduce

Python 3.12. The tests and the synthetic smoke run use only the standard library. The CI paths use numpy, and extraction uses pyarrow.

```bash
python -m unittest ml.tests.test_bendahead                 # 24 tests; 2 need numpy and skip without it
(cd ml/bendahead/swift && swift test)
ml/bendahead/smoke.sh                                      # synthetic pipeline check, not a result
```

**AV2 run (GitHub Actions, `.github/workflows/bendahead-av2.yml`).** The plan job now rejects active stages in `ml/bendahead/ci/trigger.json`. The original run used these stages:

1. `{"stage": "extract"}`: 24 runners download a hash-sharded slice of AV2 train and val, run `python -m bendahead.extract`, merge the shards, and upload `split-lock`. The run used here was 50526010089.
2. After `split_lock.json` was committed in `8fcc7d0`, training used `{"stage": "train", "extract_run": 50526010089}`. The run used here was 50527114514.
3. `{"stage": "eval", "extract_run": …, "train_run": …}` opened the seal and ran the failure analysis, the export, and the Linux and macOS benches and iOS simulator tests. The run used here was 50529221750.

The same steps on one machine are in `run_av2.sh`. Seeds: model 0, 1, 2; bootstrap 20260101 with 1,000 draws; validation salt `bendahead-v1`; shard = sha256(scenario id) mod 24.

**Road sequences:**

```bash
(cd tools/replay && swift build -c release)
tools/replay/.build/release/replay export-lines --rydu us_exact.rydu | gzip > us_lines.tsv.gz
cd ml
python -m bendahead.road_sequences --export-lines us_lines.tsv.gz --out data/bendahead/us_sequences --no-points
python -m bendahead.road_sequences --sqlite ../ios/RydAR/curves.sqlite --out data/bendahead/ar_sequences.jsonl.gz
```

## Files

| File | Job |
|---|---|
| `split_manifest.json`, `split_lock.json`, `seal_log.jsonl` | The split rule, the locked ids, and the one unsealing |
| `av2_io.py`, `extract.py` | AV2 reading, lane matching, labels, metadata, shard merge |
| `geometry.py`, `baselines.py`, `model.py` | Bends and profiles, fixed rules, BendNet (pure Python, plus numpy for CI) |
| `train.py`, `evaluate.py`, `failures.py`, `export.py` | The pipeline |
| `road_sequences.py` | Road sequences from curve records |
| `results/` | Sealed results, failures, frozen config, benches, coverage |
| `swift/` | `BendAheadKit` (model and fallback ranker) and `bendahead-bench` |
| `FALLBACK_SPEC.md` | What ships |
| `synthetic.py`, `smoke.sh` | Pipeline check |
