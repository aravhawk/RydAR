# Offline US: the whole country inside the app, no downloads

Flag **off** by default. With it on, RydAR reads 49 states and DC from `us.rydu` and keeps Arkansas on the unchanged
bundled store. No state-pack downloads are needed in this mode. Measured conflated-build results:
`docs/results/ws11-conflated-national.md`. Format: `tools/rydu/README.md`.

## The flag

| | |
|---|---|
| UserDefaults key | `rydar.offlineUS` |
| Shipped default | `OfflineUSFlag.defaultEnabled` in `ios/RydAR/RydUStore.swift` (one constant, `false` on this branch) |
| Override | any stored value wins: launch argument `-rydar.offlineUS YES`, a debug setting, a test |

Off is the app as it was: nothing in this branch changes behavior until the flag is on and `us.rydu` is in the bundle.

## How the app picks the file

`BundledCurveStore.open` (`CompactCurveStore.swift`) is the one place that picks the road file:

1. flag `rydar.offlineUS` on and `us.rydu` in the bundle: a composite of the Arkansas store and `RydUStore`. Warning
   lookups use one store at a time. Installed state packs and the experimental Arkansas overlay are not added;
2. else the compact Arkansas file when `rydar.compactCurves` is on;
3. else the SQLite file, plus state packs when `rydar.multiStateCoverage` is on. Unchanged.

If the flag is on but the file is missing or unreadable, the app falls through to 2 and 3 (it never opens with no data). One question decides the rest of the app: `OfflineUSFlag.isActive` (flag on and a readable file in the bundle). It gates the coverage outline, the US-wide copy, and hides the state-pack controls, the Home download prompt and the manifest refresh.
The coverage gate (`AppCoverage.current`) and the copy (`CoverageCopy`: "Outside coverage", "All coverage") use the outlines stored
in `us.rydu` plus the bundled Arkansas outline, and use the US-wide wording while the flag is on and the file is present.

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
- **Arkansas.** Keep the 153,309 shipped warnable curves and legacy history. The experimental overlay still silenced at
  least one approach for 295 curves after a 60 m exclusion, so it stays off. A hypothetical exact-ID/off-grid escape
  payload adds 1,777,714 bytes; it was measured but not shipped.
- **Lookup order.** A Washington dry-run warning went missing because RYDU returned block order and SQLite returned
  bounding-box index order. The RYDU lookup now sorts by those bounding-box fields. The exact drive warns at the
  same fix and speed, and the final replay gave identical 20/20 GPX, 42,141/42,141 synthetic, and 21,693/21,693
  jittered warnings, with identical focus, notices and ordered passes.
- **Source gate.** Use the licensed variants, not the evaluation artifact. The
  [licensing table](https://github.com/aravhawk/RydAR/blob/f589466/docs/results/ws10-app-licensing.md) documents
  exclusions, including evaluation-only VDOT/ODU inputs. The [provenance table](https://github.com/aravhawk/RydAR/blob/f589466/docs/results/ws10-national-provenance.md)
  marks retained input road length, not warning recall. Attribution and applicable share-alike duties remain.
- **Download size.** Not measured; see Size limits below.

## Bundling us_exact.rydu for a TestFlight build

The licensed file is 197,717,693 bytes (10,339,070 curves, 19.12 B/curve), 30.55× smaller than its lossless SQLite
reference and 7.74% above the earlier modeled floor. It is git-ignored and never travels with a checkout.

**1. Get the file.** Either build it or copy the one built for this PR.

- Build from 50 selected, license-gated WS10 SQLite files and their stats. Name them `<ST>.sqlite` and
  `<ST>.stats.json`, substituting the licensed variant wherever necessary. Omit Arkansas from both input records
  and the coverage manifest's `packs` list. For this run the incremental pack/verify took 93 s:
  ```
  cd tools/replay && swift build -c release --product rydu-build && cd ../..
  python3 tools/rydu/build_us.py --records <licensed-records-dir> --coverage <coverage-without-AR.json> --work /tmp/rydu-work \
      --out ios/RydAR/us.rydu --exact-radius --builder tools/replay/.build/release/rydu-build
  ```
  The measured build ended with "verify: 0 of 10339070 curves differ". Use `--exact-radius`; lossy radius made a
  warning differ in earlier testing and is not a release fallback.
- Or copy the licensed artifact from the build machine (`~/.capy/work/ws10b/national/us_exact.rydu`). Its SHA-256 is
  `d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617`.

**2. Place it.** Save it as `ios/RydAR/us.rydu`, next to `curves.sqlite`. The `RydAR` folder is a file-system synchronized group
in the Xcode project (`PBXFileSystemSynchronizedRootGroup`, only `Info.plist` is excluded), the same mechanism that already ships
`curves.sqlite` and `curves.rydc`. So there is no project edit: the file is copied into the app bundle's Resources on the next
build. To check, open `ios/RydAR.xcodeproj`, select the RydAR target, Build Phases, Copy Bundle Resources (the synchronized
folder's files are listed under the group), or run `unzip -l RydAR.ipa | grep us.rydu` after archiving. I could not run Xcode
here, so this is the documented behavior of synchronized groups and not something I observed; CI builds without the file.
If Xcode does not list it, drag the file onto the RydAR target and tick "RydAR" under Target Membership; nothing else changes.

**3. Switch it on.** The flag is one constant, `OfflineUSFlag.defaultEnabled` in `ios/RydAR/RydUStore.swift`: set it to `true`.
With it on and the file in the bundle (`OfflineUSFlag.isActive`):
- `BundledCurveStore.open` preserves the Arkansas store alongside RYDU (state packs are not added);
- `AppCoverage.current` combines the file and Arkansas outlines; the copy switches to the US-wide wording (`CoverageCopy`);
- the Settings Road data pack controls, the Home "download this state" prompt and the manifest refresh stay off, the
  OpenStreetMap attribution link stays on.

With it on and the file missing or unreadable, everything behaves as with it off. For a run from Xcode on your own device you
can skip the constant: add `-rydar.offlineUS YES` under Edit Scheme, Run, Arguments.

**4. The launch guards.** `tools/check-launch-state.mjs` (run by `web/test`) and `LaunchStateTests` treat an offline default of
`true` as "nationwide": the README line "Launch coverage: nationwide", the location purpose string, `web/content/app.mjs` `appCoverage.nationwide`,
the built iPhone page and `docs/app-store-copy.md` must all say so, or the web job fails. That is deliberate (the store listing must not say
"Arkansas only" for a build that covers the country). For a TestFlight build, change those lines in the same commit, or keep
the constant `false` and use the scheme argument above on test devices.

Keep `curves.sqlite` in the bundle. It serves Arkansas in offline mode and is also the fallback when the flag is off.
Both nationwide flags remain off by default. State-pack hosting is separate and is not configured here.

### Size limits

The 200 MB figure in Apple's documentation is the over-the-air download limit and applies to the **compressed download size** of
a device variant, which App Store Connect shows per build (https://developer.apple.com/help/app-store-connect/manage-builds/view-builds-and-metadata/;
a variant above it gets a warning icon and an email). It is not the size of the files on disk, and it is not measured here:
CI builds an unsigned simulator app, so there is no thinned, compressed variant to measure. The RYDU alone is 197,717,693
bytes on disk, before the unchanged Arkansas data or app resources. Read the real number in App Store Connect (Builds,
the build's App File Sizes table) on the first TestFlight upload. The uncompressed limit is 4 GB for iOS
(https://developer.apple.com/help/app-store-connect/reference/app-uploads/maximum-build-file-sizes/), far above this file.
If the download size is over 200 MB, measure a packaging alternative without weakening the identical-warning gate.

## Known limits

- `curve(id:)`: the store remembers where every curve of a block it has decoded lives, so a curve the app just saw (a map tap,
  a debrief row, a pass from this trip) is found with one cached block: p50 0.25 ms, p95 0.30 ms on Linux for the whole US,
  well under the 5 ms target. An id the store has not seen this session (for example the first lookup after a cold start)
  scans the blocks of the id's county: p50 about 180 ms (SQLite 0.05 to 1.7 ms, depending on its page cache). A precise id locator would remove that, but an
  estimate from the CT and NC exports puts it at about 0.75 bytes per curve (about 5 MB for the US), over the 1 MB budget, so it
  was not built. A per-block index range prunes almost nothing (about 90 of 4,600 blocks stay candidates in NC).
- `searchRoads` scans the name table: p50 88 ms (SQLite 23 ms).
- No on-device measurement exists. macOS CI prints the Delaware numbers (`RYDU-MEASURE` lines in the iOS job log).
- The engine's pass log and approach memory are per device and are not part of the file.
