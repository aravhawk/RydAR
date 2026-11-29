# Moving the app from curves.sqlite to curves.rydc

## State after this PR

* `ios/RydAR/curves.rydc` (4.07 MB, built with `--tol 1.0`) ships next to the old `curves.sqlite`. The app target uses a file-system-synchronized group, so Xcode bundles the new file with no project edit.
* `CompactCurveStore` is used only when `UserDefaults` key `rydar.compactCurves` is true. The default is off, so shipping behavior is unchanged. Everything that opened `SQLiteCurveStore.openBundled()` for the road file now calls `BundledCurveStore.open()`, which returns the SQLite store unless the flag is on and the compact file opens.
* Turn it on in a debug build with the launch argument `-rydar.compactCurves YES`, or `defaults write <bundle id> rydar.compactCurves -bool YES` in the simulator.

## What does not change

* Curve ids. They are rebuilt byte-for-byte as `<prefix>-<a>-<b>` from stored integers, so `trip_passes.curve_id`, `curve_memory` and uploaded passes keep pointing at the same roads.
* `passlog.sqlite`. The compact reader never touches it.
* Spoken advisories. Radius is stored to 0.01 ft, and the builder only picks a stored value that leaves every advisory (all surface and tire combinations), radius band, and radius label unchanged. The build reports 0 curves where that was impossible.

## What does change (all measured in docs/results/ws1-compact-format.md)

* The 15,048 rows that `canWarn` rejects (quality flags, closed loops, radius under 50 ft, private roads, ramps) are not in the file. The app never scores, draws, or searches them, but `curve(id:)` now returns nil for them, and `counties().count` counts only warnable curves.
* Lines are rebuilt from arcs, within the build tolerance of the stored line (mean Hausdorff under half the tolerance).
* `Curve.qualityFlags`, `roadClass`, `roadDesign` come back empty and `closedLoop` false. `deflectionDegrees` is the rounded value the map prints. Nothing in the app reads them otherwise.
* When two queries tie, results can come back in a different order, and a viewport query that hits its `limit` can pick a different subset.

## Steps to finish the migration

1. On the Mac: `xcodebuild test` for the whole suite plus `CompactCurveStoreTests`, then run `testNearbyLookupLatency` and `testSQLiteNearbyLookupLatencyForComparison` on a device and record the numbers.
2. Drive the simulator fixtures (`fixtures/run-gpx.sh`, `run-showcase.sh`) with the flag on. Expected lines are in fixtures/README.md. The Linux replay gives the same lines.
3. Field test with the flag on for a release cycle.
4. Flip the default. Next release, delete `curves.sqlite`, `SQLiteCurveStore`'s road queries, and `SimulatorFixtureTests`' direct SQLite read. Keep `SQLiteConnection` and `PassLog`.

## Rebuilding

`python3 tools/compact/build_from_sqlite.py ios/RydAR/curves.sqlite ios/RydAR/curves.rydc --tol 1.0` (about 9 minutes on 4 cores). The format version is in the file header; the Swift reader refuses any version it does not know.
