# Drive corpus replay contract

This suite observes the production Swift engine on Linux. It does not substitute a warning policy,
modify warning code, or qualify the iPhone's real location, audio, or suspension behavior.

## Gates

1. Pass identical, noise-free fix arrivals to the pinned integration engine and the candidate,
   against both the conflated SQLite reference and the national RYDU. Use the same Arkansas
   fallback for both. Require identical per-fix focus, advisory, speech string, warning-member IDs,
   GPS/coverage state, notice events, and ordered completed passes. No timing tolerance or
   warning-count-only comparison. Measure numeric geometry separately from the warning-output gate.
2. Fault runs have bounded process wall time and resident memory and must exit normally. Check
   warning density in distance and time, compare reported warning speeds for common curve IDs,
   check past-curve evidence and grouped range coverage, and measure first valid warning after
   reacquisition. Missing clean warnings, missing pass evidence, and no post-gap opportunity are
   unobserved cases, not proof. Keep a reproducible failing drive for violations rather than
   changing the engine or updating the clean reference.
3. Test launch coverage independently from the national comparison. Use the actual Arkansas
   launch outline and bundled Arkansas store with multi-state and offline-US disabled. Verify
   that only Arkansas is covered; leaving and entering need the production boundary margin and
   confirmation time. National availability is not evidence of launch coverage.

The fault screens use any half-open 1 km or 60 s window, with limits of 12 and 30 curve utterances
respectively. A cue closer than about 83 m to the next (sustained for 1 km), or every 2 s for
a minute, is a useful overload screen; those limits are not empirically established safe audio
cadences. Coverage and GPS status notices are tracked separately from curve speech. The process
timeout is 600 s per shard and the Linux process peak-RSS ceiling is 1,536 MiB; neither is a
claim about phone performance.

The clean speed oracle compares the *spoken* limit for a curve visit, including when a clean
grouped warning becomes a standalone warning under fault. Missing speed comparators are counted.
Pass evidence uses a strict map-geometry alignment when available and engine-reported clean
completion otherwise. A pass warning on an ambiguous, parallel or repeated road may need manual
triage; missing evidence and measured violations are logged separately. PR #33's range check
uses the farthest stored vertex from the reported fix. We also compare with the projected
along-road exit where independent geometry is unambiguous; a radial pass does not imply an
along-road pass.

For dropouts, count callback recovery, accepted GPS recovery and the first warning not already
rejected by the fault screens. The missing-warning screen starts after three accepted fixes with
no gap over 5 s, and compares clean warning opportunities after that point. It cannot promise
that a drive has an eligible curve, or that a curve encountered during the outage can still be
warned about safely after reacquisition.

## Simulator handoff

```bash
python3 tools/replay/corpus_routes.py --gpx-only --out /tmp/rydar-corpus
```

Each GPX in `/tmp/rydar-corpus/gpx` has a same-stem `.warnings.json` sidecar. It records the
GPX hash, pinned engine revision, expected fix count, and clean curve speech for two store modes:
`launch` (the default Arkansas-only store) and `national` (RYDU with the same Arkansas fallback
as the national parity gate). Use the launch array unless your simulator explicitly mounts
the matching national data. Empty arrays are deliberate.

Play at **10 m/s** with a **1 s interval**, the existing simulator host defaults
(`/location/start?route=<absolute GPX path>&speed=10&interval=1`). Compare ordered cue text
and numeric advisory speeds, with the sidecar's `station_m` for alignment. `fix_index` and
`time_s` are zero-based **Linux replay** coordinates. Simulator interpolation, callback
delivery and speech scheduling can move those timings; don't use them as exact simulator
assertions without checking the fix stream. The GPX does not encode pace or faults. The richer
seeded stress trajectories in the results are separate from this constant-pace model.

Ubuntu CI verifies every launch sidecar against the candidate engine, keeps engine parity hard,
and uploads the bundled Arkansas fault report without failing the job on fault findings.

To regenerate the checked-in expectations from the pinned baseline build and the same national
artifacts used in the [results](../results/drive-corpus.md):

```bash
python3 tools/replay/corpus_routes.py --gpx-only --gpx-without-expectations --out "$W/gpx-reference"
python3 tools/replay/corpus_expected.py --gpx-dir "$W/gpx-reference/gpx" \
  --replay "$W/national/baseline-build/release/replay" \
  --engine-ref 0112d448acd492d1cf2f62b8f881a968da841eb0 \
  --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" \
  --out tools/replay/corpus_expected_warnings.json
```

Replay is neither an iOS simulator run nor a real drive. See the [results](../results/drive-corpus.md)
for measured outcomes and real-drive limitations.
