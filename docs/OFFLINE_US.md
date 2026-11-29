# Offline US: the whole country inside the app, no downloads

Flag **off** by default. With it on, RydAR reads every state from one bundled file (`us.rydu`, format RYDU) instead of the
bundled Arkansas data plus downloaded state packs. Measured results: `docs/results/ws11-offline-us.md`. Format and
rebuild: `tools/rydu/README.md`.

## The flag

| | |
|---|---|
| UserDefaults key | `rydar.offlineUS` |
| Shipped default | `OfflineUSFlag.defaultEnabled` in `ios/RydAR/RydUStore.swift` (one constant, `false` on this branch) |
| Override | any stored value wins: launch argument `-rydar.offlineUS YES`, a debug setting, a test |

Off is the app as it was: nothing in this branch changes behavior until the flag is on and `us.rydu` is in the bundle.

## How the app picks the file

`BundledCurveStore.open` (`CompactCurveStore.swift`) is the one place that picks the road file:

1. flag `rydar.offlineUS` on and `us.rydu` in the bundle: `RydUStore`. It already holds every state, so installed state
   packs are not added to it (`MultiStateCurveStore` is not used);
2. else the compact Arkansas file when `rydar.compactCurves` is on;
3. else the SQLite file, plus state packs when `rydar.multiStateCoverage` is on. Unchanged.

If the flag is on but the file is missing or unreadable, the app falls through to 2 and 3 (it never opens with no data).
The coverage gate (`AppCoverage.current`) and the copy (`CoverageCopy`: "Outside coverage", "All coverage") use the outlines stored
in `us.rydu` and the US-wide wording while the flag is on and the file is present.

The file is bundled as a resource named `us.rydu` (`RydUStore.bundleURL`). It is git-ignored: build it with
`tools/rydu/build_us.py` (about 3 minutes) and add it to the app target before an archive. The reader memory-maps the
file, so the size costs disk, not memory.

## Decisions, with the measurement behind each

- **Lossless, not simplified.** The engine compares continuous values with thresholds. Moving the geometry by about a metre
  changes about 5.6% of synthetic drives (WS1), so the polyline is stored exactly and entropy coded.
- **Radius.** The engine compares the speed with `sqrt(15 * R * (f - 0.02))` (`shouldSpeak`), a continuous threshold. The
  0.01 ft radius code keeps every spoken advisory, radius band and label, but on one curve in 24,000 synthetic drives a
  0.0047 ft change put the threshold 8e-5 mph past the effective speed and flipped a warning (curve 51059-18-101711,
  reproduced in a quiet rerun). So there are two build modes. **Exact radius** (`--exact-radius`, header flag) stores
  every radius bit for bit, gave 0 differences in 36,000 synthetic drives and 10 GPX drives, and is the one that meets
  "identical warnings". The 0.01 ft file is 28% smaller and is the right pick only if one flipped warning in tens of
  thousands of drives is acceptable.
- **Radius is not derivable from the geometry.** The records' radius is the minimum over a window on unrounded geometry,
  and the stored lattice is rounded to about 1 m. A circumradius estimate on the lattice (CT, 6,000 curves) leaves a
  residual of 0.32 in log ratio, about 13.8 bits against 14.9 spent, so a predictor would save under 1 bit per curve.
- **Quantising radius further was rejected** (about 6 bits per curve) for the same reason: it moves the continuous
  threshold.
- **Names and deflection.** Names are stored byte for byte (five OSM names contain a tab). Deflection is exact; the 3
  curves over 511 degrees use an escape.
- **Marker.** The map pin position is an 8 bit fraction of the path length. It is used only for the pin (the engine uses
  the polyline). Measured displacement against the reference is in the results file; it is the same coding RYDC uses.
- **Arkansas.** In `us.rydu` Arkansas comes from OpenStreetMap like every other state (WS3), not from the Arkansas GIS
  Office file the app bundles today. The comparisons are against the same OSM data stored losslessly. Replacing the GIS
  data by OSM data in Arkansas is a separate decision.
- **Order of co-located curves.** The store returns nearby curves in map order, SQLite in row order. In 5 of 24,000
  synthetic drives that changes only the order of the completed-pass list inside one update; the same curves complete,
  no spoken warning, focus curve or notice differs.
- **Download size.** The file is already entropy coded: gzip -6 shrinks 92,976,797 bytes to 92,516,085 and 129,831,367 to
  129,366,587. The bundled `curves.sqlite` is 92,467,200 bytes (33,119,267 gzipped). Apple's page on build metadata
  (https://developer.apple.com/help/app-store-connect/manage-builds/view-builds-and-metadata/) says a variant over the
  200 MB over-the-air download limit gets a warning in App Store Connect and an email; the build-size page
  (https://developer.apple.com/help/app-store-connect/reference/app-uploads/maximum-build-file-sizes/) gives 4 GB as the
  maximum uncompressed iOS app size. The download size is not measured here (CI builds an unsigned simulator app). If
  `curves.sqlite` is dropped when the flag ships, the 93 MB file adds about 60 MB to the download and the 130 MB file about
  97 MB; with `curves.sqlite` kept, add 33 MB. That arithmetic is an estimate; check the real figure in App Store
  Connect on the first build.

## Known limits

- `curve(id:)` decodes the blocks of the id's county until it finds the curve: p50 185 ms on Linux for the whole US
  (SQLite 1.7 ms). It runs when a curve is tapped on the map or a trip debrief opens. A per-block id-range index in the
  directory (about 0.8 MB) would cut it to one or two blocks; not done here.
- `searchRoads` scans the name table: p50 88 ms (SQLite 23 ms).
- No on-device measurement exists. macOS CI prints the Delaware numbers (`RYDU-MEASURE` lines in the iOS job log).
- The engine's pass log and approach memory are per device and are not part of the file.

## Rebuild

```
python3 tools/rydu/build_us.py --records <records dir> --work <scratch> --out us.rydu --exact-radius
cp us.rydu ios/RydAR/us.rydu        # then add it to the app target's resources
```

WS10-build can regenerate any state's records and rerun the same command; only changed states are re-exported.
