# Fault coverage misses on the frozen v2 engine (U2)

These are synthetic real-road **replays**, not road or simulator results. The historical cohort is the
42 pinned drives in [PR #42](https://github.com/aravhawk/RydAR/pull/42), not the 2,016-drive stress run or
the Arkansas fixture smoke run. See [fault-gate triage](fault-gate-triage.md) for the earlier oracle and
[grouped curve coverage](grouped-coverage-fix.md) for the engine changes after PR #42.

The original 40 findings collapse to 20 distinct cases across identical SQLite and RYDU
outputs. All reproduce on `aef914c`: one real defect, 11 documented limitations, three outages
without a timely opportunity, and five test artifacts. The frozen clean run also surfaces a
[new Blue Ridge range flag](#additional-frozen-clean-finding).

## How to read the cases

Report rows are per store. SQLite and RYDU are listed together when their observations agree. A visit's
lead is projected route entry minus the true station at the callback, not the engine's straight-line
distance to the stored geometry. The coverage oracle uses a minimum lead of `max(30 m, 3 × speed m/s)`.
Its “legal chance” field means three GPS-accepted, sufficiently early fixes with at most five seconds
between them. It does **not** prove a heading-confident match, confirmed streak, or usable lead in
engine geometry. See `findings()` in [`corpus_faults.py`](../../tools/replay/corpus_faults.py).

## Clean Tantalus range findings

All rows are `hi-tantalus-forward`, clean, visit 0, and represent both national stores. Fix indexes are
zero-based. A qualifying group can cover a visit even when the gate's supplemental standalone-only
range check still counts a shortfall. A group qualifies here only if its spoken range reaches the
projected entry, its advisory is at or below the member's own advisory, and its lead meets the minimum.

| Curve | Expected range from flagged cue | Frozen engine | Root cause and classification |
| --- | ---: | --- | --- |
| `15003-4-1368` | 444.0 m | Fix 66: 600 ft at 23 mph. Fix 100: 700 ft at 23 mph, with 79.6 m lead. | **Test artifact.** The second group reaches the entry with sufficient lead at the curve's own advisory; the standalone-only rule rejects it. The first group's radial range still falls short along the road. |
| `15003-4-490` | 1,352.9 m | Fix 363: half mile at 9 mph. Fix 461: half mile at 11 mph, with 248.2 m lead. | **Test artifact.** The second group reaches the entry in time and stays below the member's 12 mph advisory; the standalone-only rule rejects it. |
| `15003-4-505` | 1,092.8 m | Fix 567: half mile at 8 mph; no later member cue. Fix 683 warns for `15003-4-496`, not `505`. | **Real defect.** The group reaches the curve radially but expires 288.1 m before route entry. At fixes 671–678 the approach to `505` has zero match confidence; at 679–680 it is confident but below its own trigger. The next above-trigger chance is already within the minimum warning distance. |
| `15003-4-500` | 281.5 m | Fix 599: 750 ft at 8 mph. Fix 551 already said half mile at 8 mph with 788.5 m lead; fix 649 says 11 mph after exit. | **Test artifact as a coverage miss.** The earlier, equally restrictive range already reached the entry. The later short group is a range-precision issue; the standalone after exit does not count. |

For `505`, simply rearming the member earlier will not help: it was already rearmed by the local
approach, and the heading, trigger speed and minimum lead never lined up there. A follow-up unit could
test an **additional range-continuation cue** when a confirmed route still has an uncovered grouped
member ahead, and keep that cue at or below any lower pending advisory. It would need route-order
evidence that the current radial matcher lacks; do not weaken heading checks or emit on the far side of
a switchback to make this replay pass. A verified design would add timely coverage for `505` without
moving or changing the existing 8 mph cue.

## Other fault coverage findings

Expected distance is the PR #42 clean cue's route lead. An outage without opportunity means the
injected gap or rejected fixes leave no qualifying three-fix GPS window. A documented limitation
means the engine received accepted fixes but another intended guard prevented a warning, as
described in [fault-gate triage](fault-gate-triage.md). A test artifact is a contradiction in
the replay input or coverage oracle, not merely a synthetic fault.

| Drive | Fault | Curve | Expected cue lead | Frozen engine | Root cause and classification |
| --- | --- | --- | ---: | --- | --- |
| `ak-rainbow-valley-forward` | `accuracy_degradation` | `02020-6-21447` | 146.5 m | No member cue; at t=266 s, 7 mph for `21446` only. | **Documented limitation.** Accuracy rejection misses the clean group. Once GPS returns, `21447` has no heading-confident match before the minimum lead despite accepted fixes; the first over-trigger confident fix has 8.0 m lead (t=280 s). |
| `ak-rainbow-valley-forward` | `stationary_heading_noise` | `02020-6-21431` | 32.5 m | At t=56 s, 8 mph for `21433`; the first cue for `21431` is 176.6 m after entry. | **Test artifact.** The transform reports zero speed with random heading at the clean cue while truth keeps moving; normal input returns at just 26.4 m lead, below the 30 m floor. |
| `ak-rainbow-valley-forward` | `tunnel` | `02020-6-21447` | 146.5 m | No member cue. | **Documented limitation.** Ten timely GPS-accepted fixes after the gap did not produce a confident, timely match for the curve. At t=280 s the first over-trigger confident fix has only 8.0 m lead. |
| `ar-haden-reverse` | `duplicate_fixes` | `007-517-1492` | 114.4 m | No member cue; selected at t=74–75 s but still warming up. | **Outage with no opportunity.** The injector replaces genuine callbacks with an aging position. Only two timely accepted fixes remain, at 51.5 and 41.1 m lead; the third has 30.6 m lead, below 31.4 m. |
| `az-oak-creek-forward` | `tunnel` | `04005-12-523206` | 122.2 m | No member cue; selected at t=290–291 s; silenced at t=292 s. | **Documented limitation.** Seven timely GPS-accepted fixes include several with unsuitable heading. The first two confident candidates have 58.0 and 47.9 m lead; the third falls 0.5 m short of the replay minimum with a newly confirmed streak. |
| `ct-merritt-forward` | `duplicate_fixes` | `09190-18-37157` | 95.1 m | No member cue; considered at t=210 s, then too close. | **Outage with no opportunity.** Only one fresh timely fix remains (48.0 m lead at t=210 s). At t=211 s the lead is already 33.7 m against a 44.7 m minimum. |
| `hi-tantalus-forward` | `dropout_30s` | `15003-4-485` | 130.2 m | First member cue at t=471 s, 1,036.6 m past entry; not timely. | **Documented limitation.** At t=375 s the engine sees the bend as receding relative to its earlier radial minimum. The subsequent close approach does not become confident until just 12.4 m before entry. The post-pass group is the separate switchback precision problem. |
| `hi-tantalus-forward` | `dropout_180s` | `15003-4-485` | 130.2 m | First member cue at t=471 s, 1,036.6 m past entry; not timely. | **Documented limitation.** The bend is outside its own look-ahead at t=375 s. The subsequent close approach does not become confident until just 12.4 m before entry. The post-pass group is not a recovery opportunity. |
| `hi-tantalus-forward` | `low_speed_crawl` | `15003-4-488` | 366.6 m | No member cue; t=439 s is the first near-side, over-trigger match after the injected crawl. | **Documented limitation.** The crawl suppresses the early cue. The first subsequent above-trigger match sees only 23.9 m radial distance versus a 36.1 m minimum, despite being 112.4 m along the route from entry. Subsequent approach fixes are under trigger or fail heading. |
| `mn-duluth-forward` | `heading_flips` | `27137-15-92787` | 88.1 m | No member cue. The engine selects it at t=37–38 s but is not confirmed; it silences the bend at t=39 s. | **Documented limitation.** Reversed headings break confirmation in the warning window. The first two recovered fixes have 58.8 and 43.9 m lead; the third has 28.9 m against a 46.9 m minimum. |
| `nh-kancamagus-forward` | `dropout_5s` | `33009-19-917` | 115.5 m | No member cue; selects it on the first recovered fix, t=59 s, with 85.1 m lead and a match streak of one. | **Documented limitation.** The callback gap breaks confirmation. When the streak is ready, effective speed is below the 30.5 mph trigger (29.4 mph at t=61 s). |
| `nm-sandia-crest-forward` | `dropout_30s` | `35001-13-286302` | 190.6 m | No member cue; selects it at t=285–286 s, with 71.7 and 58.3 m lead and a streak of one and two. | **Documented limitation.** The early candidate is outside look-ahead after the gap, then has low confidence. On the third confirmed fix, radial distance is 44.0 m versus a 44.2 m minimum. |
| `nv-red-rock-forward` | `accuracy_degradation` | `32003-11-417270` | 47.8 m | No member cue; selects it at t=96 s with a two-fix streak. | **Outage with no opportunity.** Rejected fixes break confirmation. Only one GPS-accepted, timely fix remains in the clean cue window. At t=97 s only 32.2 m lead remains against a 49.0 m minimum. |
| `nv-red-rock-forward` | `gps_jitter_3m` | `32003-11-417270` | 47.8 m | No member cue; at t=96 s the speed trigger and streak pass, but estimated distance is 43.0 m against a 44.8 m minimum. | **Documented limitation.** The jitter consumes a narrow minimum-lead margin. The along-route lead is still 47.8 m, but the engine cannot observe it directly. |
| `tn-smokies-forward` | `stationary_heading_noise` | `47155-17-88191` | 96.2 m | No member cue; effective speed is zero during the clean warning window. Normal fixes return at t=244 s with 18.0 m lead. | **Test artifact.** The fault injects zero speed and random heading while the truth route advances. It removes the above-trigger approach window without simulating a stop. |
| `wy-yellowstone-forward` | `heading_flips` | `56029-12-91786` | 90.5 m | No member cue; heading eligibility recovers at t=14 s with only 8.0 m lead. | **Documented limitation.** Reversed headings suppress the timely candidates. On normal headings the curve is too close, and speed is already below the 19.5 mph trigger. |

A separate recovery experiment can test an additive two-fix path for `az-oak-creek-forward` and
`nm-sandia-crest-forward`: require both fresh fixes to select the same on-road, approaching
candidate and satisfy the normal speed, ambiguity and minimum-distance guards. Preserve the existing
three-fix path and its suppression state. The replay gives candidate leads of 47.9 m and 58.3 m
respectively for this experiment; it does **not** establish that two matches distinguish the correct
road around junctions or switchbacks. A two-fix rule would not restore the one-fix New Hampshire
opportunity. Do not lower the warning-distance floor or excuse the cases in the gate to make them pass.

## Additional frozen clean finding

Outside the 40 original rows, both frozen stores flag `37021-17-232286` on `nc-blue-ridge-forward`.
Fix 478 says 550 ft at 8 mph, but the projected entry is 219.6 m away, 51.9 m beyond the cue range.
The PR #42 engine then says 12 mph for `232286` at fix 499 (46.6 m lead); the frozen engine does not.
At fix 499 the frozen trace has an approaching, above-trigger, confirmed match for `232286`,
but the group still holds the slower `232285` pending. The change avoids raising the earlier 8 mph
advisory; it leaves a **real range shortfall** for `232286`. Do not restore the faster cue.
**U11 is parked.** Even if replay shows an additive 8 mph continuation at fix 499, the speech queue
has no priority for existing warnings, so the added utterance could delay an existing audible
warning. See `reports/RYDA-9.md` in the Captain's Drive for the reproducer.
Reproduce with the single-case command below on both refs (`D=nc-blue-ridge-forward`, `F=clean`,
`C=37021-17-232286`).

## Reproduce

Use the [pinned corpus input and national artifacts](drive-corpus.md#reproduction), not a
locally regenerated stress sample. `routes.jsonl` has SHA-256
`e1240374a67862efa8dd754d1af78612750dec437c99d5c1da0e2e17931ae7ba`.
The local Mac replay compared both stores at every fix of 42 clean drives and all 798 PR #42
fault variants, then 42 clean drives and the 16 targeted variants on `aef914c`. There were
zero per-fix store differences in each run; the diagnostic probe also matched the uninstrumented
per-fix replay signature on the traced cases. The commands below run the full fault matrix for
both versions; filter the frozen report to the original keys when counting this cohort.
Run each engine as its own exact-replay reference; the two versions have intentional engine differences
and should not be compared as a zero-diff pair. On a Mac SDK that already defines `SQLite3`, remove the
duplicate `SQLite3` system target and its dependency entries from the scratch replay package manifest,
and set `platforms: [.macOS(.v13)]`. No change to `ios/` is needed for these runs.

```bash
W="$HOME/rydar-swarm-u2"
for ref in 702775d aef914c; do
  git worktree add --detach "$W/$ref" "$ref"
  # On macOS apply the package-manifest adjustments above before building.
  (
    cd "$W/$ref"
    swift build --package-path tools/replay --scratch-path "$W/$ref-build" -c release -j 2 --product replay
    R="$W/$ref-build/release/replay"
    python3 tools/replay/corpus_replay.py --replay "$R" --baseline "$R" \
      --drives "$W/routes.jsonl" --sqlite "$W/reference.sqlite" --rydu "$W/us_exact.rydu" \
      --seed 23 --jobs 1 --batch-size 4 --work "$W/$ref-output" --out "$W/$ref.json" --report-only
  )
done
python3 - "$W/702775d.json" "$W/aef914c.json" <<'PY'
import collections
import json
import sys

excluded = {"gps_jitter_8m", "gps_jitter_15m", "low_frequency_0_5hz", "background_distance_filtered"}
history = set()
for path in sys.argv[1:]:
    with open(path) as f:
        report = json.load(f)
    counts = collections.Counter()
    cohort = set()
    print(path, "zero diff:", report["zero_diff"], report["zero_diff_changed_fixes"])
    for d in report["drive_results"]:
        for arm, check in d["clean"].items():
            for case in check["violations"]:
                if case["kind"] == "group_route_range_short":
                    counts["clean range"] += 1
                    key = (d["id"], "clean", arm, case["curve"], case["visit"])
                    cohort.add(key)
                    print(key, case)
        for check in d["faults"]:
            for case in check["violations"]:
                if case["kind"] != "missing_curve_visit_coverage":
                    continue
                counts[check["name"]] += 1
                if check["name"] not in excluded:
                    key = (d["id"], check["name"], check["arm"], case["curve"], case["visit"])
                    cohort.add(key)
                    print(key, case)
    print(counts, "other:", sum(n for k, n in counts.items() if k not in excluded | {"clean range"}))
    if history:
        print("original findings reproduced:", len(cohort & history))
        print("new findings:", sorted(cohort - history))
    else:
        history = cohort
PY
```

To inspect the guard values behind a silent fix, the comparison point is immediately before
`if let chosen, streak >= DriveRules.requiredFixes` in
[`TripEngine.swift`](../../ios/RydAR/TripEngine.swift). The following adds only a temporary probe
to the detached replay worktree. Build under a different scratch path, rerun the one-case command
with `U2_CURVE="$C"` and the probe binary, and compare the two cases' `fixes` arrays (ignore
process timings and RSS). The printed columns are callback time, radial distance, look-ahead,
confidence, ahead, effective mph, speed trigger, minimum warning distance, closest track distance,
match streak, junction ambiguity, chosen anchor, already spoken, silenced, and chosen members.

```bash
python3 - "$W/aef914c/ios/RydAR/TripEngine.swift" <<'PY'
from pathlib import Path
import sys

p = Path(sys.argv[1])
s = p.read_text()
anchor = "        if let chosen, streak >= DriveRules.requiredFixes, !ambiguous, gate.allowsSound {"
assert s.count(anchor) == 1
p.write_text(s.replace(anchor, """        if let id = ProcessInfo.processInfo.environment["U2_CURVE"],
           let item = scored.first(where: { $0.curve.id == id }) {
            let group = stretch(around: item, in: scored)
            let threshold = tightestCurve(of: group, in: scored)?.warnAbove ?? item.warnAbove
            print("U2", moment.timeIntervalSince1970 - 1_800_000_000,
                  item.distance, item.lookAhead, item.confidence, item.ahead, item.effective,
                  threshold, minimumWarning, tracks[id]?.minDistance ?? -1, streak,
                  ambiguous, chosen?.curve.curve.id ?? "-", spokenThisPass.contains(id),
                  silencedThisPass.contains(id), chosen?.stretch.map(\\.id) ?? [])
        }
""" + anchor))
PY
swift build --package-path "$W/aef914c/tools/replay" --scratch-path "$W/probe-build" \
  -c release -j 2 --product replay
```

To show the complete transcript for a table row (including cues after entry), run this
from the `aef914c` worktree. Set `D`, `F`, and `C` to the row's drive, fault, and curve:

```bash
D=hi-tantalus-forward F=clean C=15003-4-505
mkdir -p "$W/one"
PYTHONPATH=tools/replay python3 - "$W" "$D" "$F" <<'PY'
import sys
from pathlib import Path
from corpus_faults import transform
from corpus_replay import read_rows, stable_seed, write_rows

w = Path(sys.argv[1])
drive_id, fault = sys.argv[2:]
drive = next(d for d in read_rows(w / "routes.jsonl") if d["id"] == drive_id)
faulted = drive if fault == "clean" else transform(drive, fault, stable_seed(23, drive_id, fault))
write_rows(w / "one/input.jsonl", [drive, faulted])
PY
SWIFT_DETERMINISTIC_HASHING=1 "$W/aef914c-build/release/replay" corpus \
  --arm new --old "$W/reference.sqlite" --rydu "$W/us_exact.rydu" \
  --arkansas-legacy "$PWD/ios/RydAR/curves.sqlite" \
  --arkansas-outline "$PWD/ios/RydAR/ArkansasCounties.json" \
  --input "$W/one/input.jsonl" --out "$W/one/output.jsonl" --scratch "$W/one/scratch"
PYTHONPATH=tools/replay python3 - "$W" "$C" <<'PY'
import sys
from pathlib import Path
from corpus_faults import _minimum_lead, _speech, findings
from corpus_replay import read_rows

folder = Path(sys.argv[1]) / "one"
curve = sys.argv[2]
clean, run = read_rows(folder / "input.jsonl")
base, observed = read_rows(folder / "output.jsonl")
clean_check = findings(clean, base, clean, base)
fault_check = findings(clean, base, run, observed)
for check in (clean_check, fault_check):
    print([case for case in check["violations"] + check["coverage_excuses"]
           if case.get("curve") == curve])
for label, drive, output in (("clean", clean, base), ("case", run, observed)):
    spans = clean["curve_spans"][curve]
    print(label, spans)
    for i, (fix, row) in enumerate(zip(drive["fixes"], output["fixes"], strict=True)):
        if any(member["id"] == curve for member in row["warned"]):
            s = fix["s_m"]
            print(i, s, [round(span["entry_m"] - s, 3) for span in spans],
                  _minimum_lead(fix), _speech(row["spoken"]), row["spoken"], row["warned"])
PY
```
