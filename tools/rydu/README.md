# RYDU: the whole-US offline curve file

RYDU is a lossless, entropy-coded recoding of the curves the app can warn from. One file (`us.rydu`) holds the
United States, so the app needs no state downloads. Measured sizes, accuracy and latency are in
`docs/results/offline-us-format.md`; how the app picks the file is in `docs/OFFLINE_US.md`.

Why lossless: the engine runs `Geo.sight()` on the stored polyline and compares continuous values (distance to the
curve, look-ahead, radius against speed) with thresholds. WS1 measured that moving the geometry by about a metre changes
the warnings of about 5.6% of synthetic drives. So RYDU keeps the polyline exactly (the 1e-5 degree lattice the records
already use) and compresses it with a model instead of simplifying it.

## Layout

```
header (128 B)   magic "RYDU", version 1, flags byte (1 = exact radius), curve / block / group / name counts, 9 section offsets
sections         0 params      trained prior of every adaptive context, step predictor weights, cos(latitude) table
                 1 groups      county FIPS prefix, county name, bounding box and curve count of each county group
                 2 word index, 3 word data    national dictionary of the words road names are made of
                 4 name index, 5 name data    every distinct road name as dictionary word ranks (entropy coded)
                 6 directory   one row per block: byte offset, curve count, first new name id, county range, bounding box
                 7 blocks      the curve data
                 8 coverage    state outlines for the "outside coverage" gate (1e-3 degree, delta coded)
```

A **block** holds 64 curves that are neighbours on the map: the builder keeps each road chain together and orders chains by
the Hilbert key of the chain's first point. Each block is its own range-coder stream whose adaptive state starts from the
trained priors, so a query decodes only the blocks whose bounding box meets it, and decoded blocks are cached.

**Coder.** Adaptive binary range coder (the LZMA construction, 12 bit probabilities). Each context mixes a fast (shift 4)
and a slow (shift 7) estimator and starts from a prior trained on the data and stored in the file. The decoder is integer
arithmetic only (no libm, no floating point in the per-block model), so a block decodes to the same curves on Linux, macOS
and iOS. The encoder and the decoder are one file, `ios/RydAR/RydUCodec.swift`, compiled into the app, the builder and the
Linux test package, so they cannot drift.

**Per curve** (`RydUBlockCoder.code`):

| field | model |
|---|---|
| continuation flag | the curve has the same road name and surface as the previous curve; then name and surface are not coded again |
| id | county group (delta), zone (same as the previous or a gamma code), index (signed delta: ids are `<fips>-<zone>-<index>` and indexes run along a road) |
| name | rank in a list of the 16 most recent names, else new-name or a back reference into the block's names |
| start position | continuation: offset from the previous curve's end plus 8 times its last step; otherwise offset from the previous start; the first curve of a block is coded from the block's anchor corner |
| vertices | count, then each step predicted by a weighted combination of the previous steps (weights in the params section, scaled by cos(latitude)); the prediction error is coded with the size of the last error as context |
| radius | the 0.01 ft code (uint16): bit length, the top four bits modelled, the rest raw. With `--exact-radius` the exact double follows as a bit-pattern delta from `code * 0.01` |
| deflection | rounded degrees, context: radius bucket and vertex-count bucket; 511 escapes to a gamma code so no turn is clamped |
| marker | 8 bit fraction of the path length where the map pin sits, context: vertex-count bucket |

**What is stored exactly:** the polyline (bit-for-bit lattice), the id, county, road name (tabs, newlines and backslashes
included), surface, rounded deflection and the marker. **Radius** is the uint16 x 0.01 ft code of `rydc.quantize_radius`
(chosen so every spoken advisory, radius band and label is unchanged), or, in exact-radius mode, the exact double the
records hold. About 1 curve in 50,000 has no 0.01 ft code that keeps those outputs; its radius is stored as the exact
double in both modes (CT has 1).

Only curves that pass `canWarn` are stored, and only the fields the engine, the map, the passes and search read.

## Files

| file | job |
|---|---|
| `ios/RydAR/RydUCodec.swift` | coder, model, field order (shared by app, builder and tests) |
| `ios/RydAR/RydUStore.swift` | reader: a `CurveStore`, the `rydar.offlineUS` flag (default off), `bundledCoverage` |
| `ios/RydAR/CompactCurveStore.swift` | `BundledCurveStore.open` prefers `RydUStore` when the flag is on and `us.rydu` is bundled |
| `tools/replay/Sources/RydUBuild` | builder (`rydu-build build`, `rydu-build verify`) |
| `tools/rydu/export_records.py` | per-state records (`tools/osm`) to the text export the builder reads; applies `canWarn`, surface, radius code |
| `tools/rydu/build_us.py` | one command: records to `us.rydu`, then verify |
| `tools/rydu/make_reference_sqlite.py` | the same records stored the old way (SQLite, app schema): the reference every comparison uses |
| `tools/rydu/make_test_fixture.py` | writes `ios/RydARTests/RydUFixtures.swift` (a 40-curve file, the same with exact radius, and Delaware) |
| `tools/rydu/test_rydu.py` | export tests |

## Rebuild

```
# 1. per-state records from tools/osm (WS10-build will regenerate them): records/<ST>.sqlite + <ST>.stats.json
# 2. the file (about 3 minutes on 4 cores for the whole US, 2 GB RAM, plus swift build of rydu-build once)
python3 tools/rydu/build_us.py --records ~/.capy/work/ws3/records --work ~/.capy/work/ws11/us --out us.rydu \
    [--exact-radius] [--builder path/to/rydu-build] [--states CA TX]
# 3. bundle it: copy to ios/RydAR/us.rydu (git-ignored) and turn the flag on
```

The builder needs Swift 5.9+ (Linux or macOS). `build_us.py` exports each state (a re-run only re-exports states whose
records changed), builds, then decodes every block it wrote and compares every curve with the export. It fails on any
difference. The format does not depend on where the records came from: anything that writes the export lines
(`export_records.py` documents them) can feed the builder.

## Compare with the lossless reference

```
python3 tools/rydu/make_reference_sqlite.py US.sqlite records/*.sqlite            # the whole US stored the old way (3.76 GB)
cd tools/replay && swift build -c release --product replay --scratch-path ~/.capy/work/ws1/build
R=~/.capy/work/ws1/build/release/replay
$R equal --old US.sqlite --rydu us.rydu --box 24,50,-125,-110                      # every curve, field by field, coordinates bitwise
$R sample --old US.sqlite --seed 11 --count 6000 --out samples.tsv
$R gpx   --old US.sqlite --rydu us.rydu --out gpx.json fixtures/*.gpx
$R synth --old US.sqlite --rydu us.rydu --samples samples.tsv --count 6000 --seed 1 --out synth.json
$R bench --store rydu --path us.rydu --samples samples.tsv --out bench.json
```

Run the replay alone on the machine: the engine reads the wall clock, so a heavily loaded machine can show differences
that are not in the data.

## Versioning

`RydUStore` rejects a file whose magic or version differs, whose flags byte is above 1, or whose section table points
outside the file. RYDC v1 (`CompactCurveStore`) is untouched.
