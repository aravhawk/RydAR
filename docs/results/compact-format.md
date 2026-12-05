# WS1: compact on-device curve format (RYDC)

Every number in this file comes from a command in "Reproduce" below. The raw JSON is next to this file (compact-format.json, difference-classes.json). Linux numbers are Linux numbers: nothing here was run on an iPhone or in Xcode.

## Result in one paragraph

The Arkansas road file went from 92.47 MB (curves.sqlite, 168,357 rows) to **4.02 MB** (curves.rydc, 153,309 curves, 26.2 bytes per curve), a 23x reduction, with the same curve ids. The app's own TripEngine, compiled on Linux, was replayed on the 10 GPX fixture runs and 4,000 seeded synthetic drives with both road files. On the fixtures every spoken line, curve and timing is identical. On the synthetic drives 96.2% have an identical warning sequence and 96.9% warn the same curves. The rest are sub-metre threshold effects in grouped warnings, classified below. A finer pack (fit tolerance 0.25 m, 6.03 MB) raises identical sequences to 98.6%. Near-point lookups are about 8x faster than SQLite on Linux (p50 53 us vs 410 us).

## Design

* **Per curve:** quantised start point (28 bits inside a 0.02 degree tile), start heading (10 bits), then a chain of constant-curvature arc pieces (length in 0.25 m, turn in 0.1 degree). A piece of length 0 is a corner, used only where a source line is kinked. Radius is stored as uint16 x 0.01 ft, deflection as the rounded integer the map prints, surface as 1 bit (after the app's own normalisation of labels like "paved: asphalt", "p", "u", "unknown", blank), the marker point as an 8 bit fraction of path length. Ids are stored as group index plus two integers and rebuilt as the same text. Road names go through a dictionary with "same as previous curve" coding.
* **Spatial index:** curves are sorted into 0.02 degree tiles by start point, tile directory is a delta-coded bit stream, and a query binary-searches one key range per latitude row. The old four bbox columns and two B-tree indexes are gone.
* **Fit:** greedy farthest-reach. Each piece starts from the decoder's real state and is solved in closed form to end on a source vertex, so quantisation error never accumulates. The encoder keeps the best of five start headings.
* **What is not stored** (no code reads it): length_m, turn_dir, osm_maxspeed, bbox columns, rd_class/rd_design text, quality flags. Curves the app rejects with canWarn (15,048 rows: quality flags, closed loops, radius under 50 ft, private roads, ramps) are not stored, because the app never scores, draws or searches them.
* **Container:** one custom binary file, read through a memory map, not SQLite BLOB rows. Measured: the same payload as BLOB rows in SQLite (random bytes of the average record length plus a tile index, tools/compact/sqlite_container_estimate.py) is 7.39 MB, 1.84x the pack, before counting padding. The reader needs no SQLite on the road path (CompactCurveStore.swift, about 700 lines including the bit reader).
* **Not done:** clothoid segments (multi-arc covered the data: mean 3.4 pieces per curve at 1.0 m); app-thinning numbers from a real archive (gzip -9 is shown as a proxy).

## Measured results

### Size

| file | raw | gzip -9 | xz -9 | bytes/curve | vs SQLite |
|---|---|---|---|---|---|
| curves.sqlite (168,357 rows) | 92.47 MB | 33.04 MB | 18.80 MB | 549 per row | 1x |
| curves.rydc, fit tolerance 0.25 m (153,309 curves) | 6.03 MB | 5.56 MB | 5.34 MB | 39.3 | 15.3x smaller |
| curves.rydc, fit tolerance 0.5 m (153,309 curves) | 5.34 MB | 4.89 MB | 4.75 MB | 34.8 | 17.3x smaller |
| curves.rydc, fit tolerance 1.0 m (bundled default) (153,309 curves) | 4.02 MB | 3.65 MB | 3.60 MB | 26.2 | 23.0x smaller |

### Reconstruction error (symmetric Hausdorff vs the stored polyline, meters, all curves)

| tolerance | curves | mean | p50 | p95 | p99 | max | mean pieces/curve | curves over tolerance |
|---|---|---|---|---|---|---|---|---|
| 0.25 m | 153,309 | 0.163 | 0.178 | 0.245 | 0.249 | 0.25 | 8.38 | 0 |
| 0.5 m | 153,309 | 0.370 | 0.417 | 0.495 | 0.499 | 0.50 | 6.52 | 0 |
| 1.0 m | 153,309 | 0.793 | 0.866 | 0.992 | 0.998 | 1.01 | 3.40 | 0 |

### Equivalence of the app's warnings, old SQLite vs compact

Each run feeds the same fixes to the app's own TripEngine twice, once per road file. 'Identical' means the same spoken lines, on the same fixes, for the same curves.

| tolerance | drive set | drives | identical | same curves warned | different warnings | fix focus curve same | fix advisory text same | focus distance delta mean / p95 / max (m) |
|---|---|---|---|---|---|---|---|---|
| 0.25 m | 10 GPX fixture drives | 10 | 100.00% | 100.00% | 0 | 100.00% | 100.00% | 0.064 / 0.091 / 0.18 |
| 0.25 m | 4,000 synthetic drives | 4,000 | 98.60% | 99.15% | 34 | 99.84% | 99.80% | 0.041 / 0.107 / 0.25 |
| 0.25 m | 4,000 synthetic, 3 m GPS jitter | 4,000 | 98.12% | 98.97% | 41 | 99.83% | 99.79% | 0.040 / 0.109 / 0.25 |
| 0.5 m | 10 GPX fixture drives | 10 | 100.00% | 100.00% | 0 | 100.00% | 100.00% | 0.060 / 0.080 / 0.39 |
| 0.5 m | 4,000 synthetic drives | 4,000 | 97.45% | 98.10% | 76 | 99.55% | 99.55% | 0.054 / 0.148 / 0.50 |
| 0.5 m | 4,000 synthetic, 3 m GPS jitter | 4,000 | 97.45% | 98.20% | 72 | 99.52% | 99.51% | 0.053 / 0.149 / 0.50 |
| 1.0 m | 10 GPX fixture drives | 10 | 100.00% | 100.00% | 0 | 100.00% | 100.00% | 0.098 / 0.508 / 0.93 |
| 1.0 m | 4,000 synthetic drives | 4,000 | 96.17% | 96.85% | 126 | 99.09% | 99.08% | 0.092 / 0.470 / 1.00 |
| 1.0 m | 4,000 synthetic, 3 m GPS jitter | 4,000 | 95.92% | 96.90% | 124 | 99.11% | 99.12% | 0.092 / 0.467 / 1.00 |

### Lookup latency and memory (Linux x86_64, release build, warm OS cache, microseconds)

| query | old SQLite p50 / p95 | compact p50 / p95 |
|---|---|---|
| near a point, 550 m radius (TripEngine lookup), 2,000 seeded points, second pass | 410 / 1263 | 53 / 273 |
| viewport 0.05 deg, limit 400, with coordinates, 500 boxes | 12215 / 24158 | 260 / 1201 |
| viewport 0.3 deg, limit 800, points only, 100 boxes | 9874 / 16170 | 4447 / 10047 |
| curve by id, 100 lookups | 41 / 66 | 22 / 68 |
| road-name search, limit 8, 7 queries x 20 | 6386 / 21032 | 4739 / 19108 |

| | old SQLite | compact |
|---|---|---|
| open | 0.34 ms | 4.85 ms |
| counties() | 93.73 ms | 0.08 ms |
| one-time id + search index | 805 ms (search only) | 152 ms (id and search) |
| resident memory after open / after queries / peak (kB) | 19,724 / 32,716 / 35,168 | 21,704 / 31,288 / 36,516 |

### Size breakdown of the bundled pack (1.0 m)

Tile data 3,393,129 B (22.1 B per curve), road names 476,374 B (37,311 names), tile directory 145,287 B (21,727 tiles), groups 2,390 B, header 64 B. Total 4,017,244 B. The old file compresses to 33.04 MB with gzip -9, the pack to 3.65 MB: the pack is already near its entropy, so the saving in a compressed download is about 29.4 MB (gzip proxy, not an actual App Store thinned size).

### Why the warnings differ in 3.8% of synthetic drives (1.0 m pack)

tools/replay/classify_differences.py puts every non-identical drive in one bucket (153 of 4,000, all listed):

| count | what differs |
|---|---|
| 40 | same curves warned; only the spoken distance ("quarter mile" vs "900 feet") or limit differs: the focus distance moved by under 1 m across a rounding boundary of stretchDistancePhrase |
| 27 | same warnings, spoken one fix earlier or later: the distance to the curve crossed the look-ahead distance between two fixes |
| 27 / 19 | the compact run omits / adds one warning of a back-to-back group |
| 20 | same text, a neighbouring curve of the same group is named |
| 14 | a different curve warned |
| 5 | same curves, but one run speaks a grouped warning and the other a single one |
| 1 | same curves, different number of warnings |

The mechanism behind the last five rows is the group logic in TripMatcher: a stretch of back-to-back bends is chained on gaps of 400 m and a speed margin of 8 mph, and the focus curve is the nearest one. When two bends are nearly the same distance away, a shift of a few decimetres changes which one is named and whether the next joins the stretch. tools/replay/curve_pair_evidence.py checks this on the 32 slots where the two runs named different curves: 29 are on the same road, 28 have curve numbers within 3 of each other, and the curves' marker points are 45 to 294 m apart (median 124 m), so they are neighbouring bends, not unrelated roads. The largest focus-distance difference over all compared fixes is 1.00 m at the 1.0 m tolerance and 0.25 m at 0.25 m, which equals the fit tolerance.

Equivalence is a function of the fit tolerance. At 0.25 m, 22 of the 56 differing drives are one-fix timing shifts and 12 are spoken-distance rounding. Judged by the first property in the brief (which curves warn): at 1.0 m, 96.85% of synthetic drives warn the same curves, at 0.5 m 98.10%, at 0.25 m 99.15%.

### Findings along the way

* **Kinked source lines.** The first full build left 2% of curves above the fit tolerance (worst 5.6 m) because a tangent-continuous arc chain cannot follow a kink. The format now allows a zero-length corner piece. With it, 0 of 153,309 curves exceed the tolerance, and the 0.5 m pack got smaller (5.34 MB vs 5.42 MB).
* **A harness artifact, found and fixed.** The first synthetic run gave 87.8% identical because the 450 m run-up put the car exactly on the look-ahead threshold (18 m/s x 12 s = 216 m = 450 - 18 x 13). The run-up is now 450 m plus a seeded 0 to 30 m, which removed the artifact.
* **Harness validity.** Run on the old SQLite file, the real engine reproduces the strings in fixtures/old-wire-approach.expect.json at 10 m/s and the four Haden Rd lines in fixtures/README.md at 15 m/s. The harness is therefore running the app's logic and not a lookalike.

## What was verified where

| | Linux (this PR) | Needs the Mac |
|---|---|---|
| Real TripEngine, TripMatcher, Screening, PassLog, SQLiteCurveStore, CompactCurveStore sources compile (Swift 6.2.1) | yes | Xcode build of all targets |
| ios/RydARTests/CompactCurveStoreTests.swift (9 tests, real file, real data) | passes under swift test, 0 failures | run in xcodebuild test; XCTest measure() blocks give device latency |
| Existing ~138 XCTests | not runnable (need UIKit/SwiftUI/CoreML) | **must run**: Curve.swift, LiveTrip.swift, MapScreen.swift, RydARApp.swift and TripEngine.swift were edited, only Curve.swift and TripEngine.swift compile on Linux |
| Swift reader equals the Python reference decoder | yes, 0.0 m difference over 1,000 curves (500 with corner pieces) | |
| Latency and memory | Linux x86_64 release, warm page cache | simulator and device numbers: **to be measured on Mac** (tests testNearbyLookupLatency / testSQLiteNearbyLookupLatencyForComparison) |
| curves.rydc bundled in the app | file is in ios/RydAR, project uses a synchronized folder so it is added without a project edit | confirm it lands in the app bundle |

## Reproduce

```
bash tools/replay/run_all.sh      # about 50 minutes on 4 cores; writes compact-format.generated.md in the work directory and docs/results/compact-format.json
python3 tools/replay/classify_differences.py <work>/synth_tol1.0.json ...   # difference buckets
python3 tools/replay/curve_pair_evidence.py ios/RydAR/curves.sqlite <work>/synth_tol1.0.json
python3 tools/compact/sqlite_container_estimate.py <work>/full_tol1.0.rydc
python3 -m unittest discover -s tools/compact -p "test_*.py"
```

Individual numbers: pack size, tool tools/compact/build_from_sqlite.py `--tol T`; reconstruction error, tools/compact/measure_error.py; equivalence, `replay gpx` and `replay synth` (seeds 1 and 2, 1,000 curves, speeds 8, 13, 18, 24 m/s); latency, `replay bench`.
