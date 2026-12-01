# Drive corpus replay contract

This suite observes the production Swift engine on Linux. It does not substitute a warning policy,
modify warning code, or qualify the iPhone's real location, audio, or suspension behavior.

## Gates

1. Pass identical, noise-free fix arrivals to the pinned integration engine and the candidate,
   against both the conflated SQLite reference and the national RYDU. Use the same Arkansas
   fallback for both. Require identical per-fix focus, advisory, speech string, warning-member IDs,
   GPS/coverage state, notice events, and ordered completed passes. No timing tolerance or
   warning-count-only comparison. Measure numeric geometry separately from the warning-output gate.
2. Fault runs have bounded process wall time and resident memory and must exit normally. Evaluate
   the properties below against a clean run of the same route and store. Check grouped range,
   advisory speed and absolute density on clean drives too. Keep a reproducer for each kind of
   violation rather than changing the clean reference to hide it.
3. Test launch coverage independently from the national comparison. Use the actual Arkansas
   launch outline and bundled Arkansas store with multi-state and offline-US disabled. Verify
   that only Arkansas is covered; leaving and entering need the production boundary margin and
   confirmation time. National availability is not evidence of launch coverage.

### Fault properties

- **Advisory speed:** The spoken limit must not exceed the lowest own advisory of the warned
  members. Replay emits each member's advisory and unrounded trigger threshold for the dry,
  standard-car setup with no camera or personalization. A higher speed than the clean cue is
  informational: a fault can turn a group warning at 10 mph into a valid standalone at 17 mph.
- **Grouped range:** If the spoken range ends before a member's projected entry, the member
  needs a later standalone cue at or below its own advisory with the same minimum lead as a
  coverage cue. Excuse the shortfall only when accepted fixes show that the effective speed
  stayed at or below the member's warning threshold from the range end to entry. Shortfalls to
  the along-route exit or to the farthest stored vertex are informational.
- **After-pass and repeats:** Count the excess over the clean run for each curve visit, using
  projected spans or clean engine completions when no spans are available. Allow one extra cue
  per curve visit for any fault, whether it repeats an earlier cue or comes after the pass.
  A cue over the advisory or beyond the density budget still violates those independent checks.
  Absolute and extra counts, and cases without pass evidence, remain visible in the report.
- **Density:** A fault violates the screen when its peak exceeds the clean peak by more than
  one cue in either half-open window, 1 km or 60 s. Clean peaks must not exceed 12/km or 30/min.
  These are overload screens, not empirically established safe audio cadences. GPS and coverage
  status notices don't count as curve cues.
- **Coverage:** Each curve visit that received a clean cue before its projected entry needs an
  accepted pre-entry cue in the fault run. Its spoken speed must be at or below the member's
  own advisory and its lead must be at least 30 m or three seconds of reported travel speed,
  whichever is greater. An outage or GPS-rejection fault excuses a miss only if it leaves no
  sequence of three accepted fixes, at most five seconds apart, from the first clean cue's
  station through the latest station that still gives enough warning lead at the reported
  speed. This includes eligible fixes after GPS returns. Sparse sampling with accepted fixes
  is still checked. A miss is also excused when no fix at all was accepted before entry, or when the fault is
  `low_speed_crawl` and every accepted fix in that window reports a speed at or below the
  member's warning threshold. A visit without a projected entry isn't a coverage observation.

The JSON separates `clean_violations` from `fault_violations`; either makes its `pass` false.
Dropout recovery is informational: track when callbacks and accepted GPS return, the first
warning not rejected by the checks, and clean cue opportunities after three accepted fixes
with no gap over 5 s. Count an opportunity only if the clean cue station is before the
member's projected entry. The process timeout is 600 s per shard and the Linux peak-RSS
ceiling is 1,536 MiB; neither is a claim about phone performance.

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

Ubuntu CI verifies every launch sidecar against the candidate engine and keeps engine parity
hard. The smoke replay projects spans independently from the checked-in GPX routes and bundled
SQLite geometry. CI uploads the Arkansas report without failing on property findings while
they remain unresolved. Removing `--report-only` will make clean and fault findings fail the
job; it does not change the property definitions.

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
