# Overlapping grouped advisories

A new grouped warning can keep the lower advisory of a previously warned, same-road group. The
earlier member must still score ahead, have an approach track that has never entered the bend, and
have recorded group coverage that overlaps the new anchor. Overlap uses accepted-fix odometer
travel plus radial distance to the new anchor, compared with the old cue's rounded spoken range.
This is a conservative speed cap, not an inference about along-road order: on Beartooth the pending
slower member is beyond both bends in the second group.

The cap applies only when formatting an already-selected grouped cue. It changes neither the
emission fix nor the number of utterances, members, range, or rearming state. No new request enters
the speech queue.

## Replay the speed-only change

Build the frozen and candidate replay binaries as `$BASE` and `$HEAD` using the
[replay build instructions](../../tools/replay/README.md). Use the pinned national artifacts
`$SQLITE` and `$RYDU`, the pinned input `$ROUTES`, and the stress input `$STRESS` generated per
the [corpus reproduction](drive-corpus.md#reproduction). The audit requires an exact match for
all per-fix fields except a strictly lower mph number in the same utterance. It also requires
exact candidate SQLite/RYDU parity and checks the busiest sliding Hawaiʻi windows.

```bash
W="$(mktemp -d)"
audit() {
  python3 tools/replay/corpus_speed_caps.py --baseline "$BASE" --candidate "$HEAD" \
    --sqlite "$SQLITE" --rydu "$RYDU" "$@"
}
audit --drives "$ROUTES" --work "$W/pinned"
audit --drives "$STRESS" --work "$W/stress"
audit --drives "$ROUTES" --faults --work "$W/faults"
RYDAR_REPLAY_BASELINE="$BASE" RYDAR_REPLAY_CANDIDATE="$HEAD" \
  RYDAR_REPLAY_ROUTES="$ROUTES" RYDAR_REPLAY_SQLITE="$SQLITE" \
  python3 -m pytest -q tools/tests/test_grouped_advisory_replay.py
```

For the fixture/exported GPX inputs:

```bash
python3 tools/replay/corpus_routes.py --gpx-only --out "$W/export"
PYTHONPATH=tools/replay python3 - "$W" <<'PY'
from pathlib import Path
import sys
from corpus_replay import write_rows
from corpus_smoke import make_drive

w = Path(sys.argv[1])
write_rows(w / "fixtures.jsonl", (
    make_drive(gpx, reverse, speed) for gpx in sorted(Path("fixtures").glob("*.gpx"))
    for reverse in (False, True) for speed in (6, 10, 15, 20, 25)
))
write_rows(w / "export.jsonl", (
    make_drive(gpx, False, 10) | {"id": gpx.stem}
    for gpx in sorted((w / "export/gpx").glob("*.gpx"))
))
PY
audit --drives "$W/fixtures.jsonl" --work "$W/fixture-audit"
audit --drives "$W/export.jsonl" --work "$W/export-audit"
```

## Blue Ridge continuation remains parked

On the frozen Blue Ridge clean replay, fix 478's 8 mph group ends 51.9 m before the projected entry
of `37021-17-232286`. Fix 499 is a candidate for an 8 mph continuation (not a restored 12 mph cue),
but the frozen engine already has distinct warnings at fixes 500 and 501. An extra utterance at
499 goes into the same `AVSpeechSynthesizer` queue one second and two seconds ahead of those
existing warnings and could delay their audio. Callback timestamps cannot rule that out. A
continuation needs a speech-priority design that preserves existing audible timing.

To reproduce, use the frozen `aef914c` replay binary `$BASE`, the pinned `$ROUTES` JSONL and
national `$SQLITE` from [the drive corpus](drive-corpus.md#reproduction):

```bash
W="$(mktemp -d)"
jq -c 'select(.id == "nc-blue-ridge-forward")' "$ROUTES" > "$W/input.jsonl"
printf '%s\n' '{"rings":[[-179.9,-89,179.9,-89,179.9,89,-179.9,89,-179.9,-89]]}' > "$W/world.json"
SWIFT_DETERMINISTIC_HASHING=1 "$BASE" corpus --input "$W/input.jsonl" --out "$W/out.jsonl" \
  --arm launch --scratch "$W/scratch" --arkansas-legacy "$SQLITE" --arkansas-outline "$W/world.json"
jq '.fixes | to_entries[] | select(.key == 478 or (.key >= 499 and .key <= 501)) |
    [.key, .value.t, .value.spoken]' "$W/out.jsonl"
PYTHONPATH=tools/replay python3 - "$W" <<'PY'
from pathlib import Path
import sys
from corpus_faults import findings
from corpus_replay import read_rows

work = Path(sys.argv[1])
drive = next(read_rows(work / "input.jsonl"))
run = next(read_rows(work / "out.jsonl"))
for case in findings(drive, run, drive, run)["violations"]:
    if case.get("curve") == "37021-17-232286":
        print(case)
PY
git grep -n -e 'synthesizer.speak(utterance)' -e 'speech.speakWarning(line)' aef914c -- ios/RydAR
```
