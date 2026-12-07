# Blue Ridge: extend coverage without delaying speech

**Recommendation:** prototype an in-place range extension on the existing
group cue, not a new utterance. An English “800 feet” variant cannot delay
any existing cue in the word-rate model below. The model does not prove that
for iOS voices in production. Do not ship any of these designs without
along-road evidence and an audio non-interference gate. This report changes
neither engine logic nor speech.

## Frozen behavior

In `nc-blue-ridge-forward`, the group at fix 478 says 550 feet at 8 mph.
Member `37021-17-232286` begins 219.6 m down the route, leaving 51.9 m
uncovered. At fix 499 the member is 46.6 m ahead and the older 12 mph
follow-up is suppressed while the 8 mph member is still pending. The
frozen cue at fix 500 is for a **different curve**, with 35.8 m to the
uncovered member. The half-mile group at fix 501 omits that member and
leaves only 24.8 m, below even the coverage oracle's 30 m floor before
audio delay. Do not restore the faster cue or merely relabel the later group.
The fix-level values below bin neither distance nor time; use the
[fault oracle](../../tools/replay/corpus_faults.py) for the full lead rule.
See [grouped coverage](grouped-coverage-fix.md) for why a slower pending
member must continue to constrain new cues.

## What the app actually does

`TripEngine` sends a tap and then passes the already formatted warning
to `SpeechPrompt` (subject to delivery style). Spoken notices share the same
synthesizer. Notices due on a curve callback are held, but this is not a
reservation against speech already queued. `SpeechPrompt` activates the
alert session on a serial background queue, resolves the voice, and dispatches
back to the main queue. It enqueues an `AVSpeechUtterance` at
`AVSpeechUtteranceDefaultSpeechRate`, with a 0.45 s foreground Taptic or
1.05 s vibration pre-delay and zero post-delay. There is no application
priority queue or duration check. `didFinish` restores idle mixing;
trip release stops immediately if speaking. Interruption handling can
trigger vibration/banner fallback, not selective resumption of an interrupted
warning. Nothing guarantees a fixed callback-to-submission or stop-to-start
latency. `SpokenCopy` has standalone and counted/uncounted grouped warnings,
in English and Spanish, but no dedicated continuation phrase. The proposed
phrases below are test inputs, not app strings.

```bash
git show aef914c:ios/RydAR/SpeechPrompt.swift
git show aef914c:ios/RydAR/CurveHaptic.swift
git show aef914c:ios/RydAR/WarningStyle.swift
git show aef914c:ios/RydAR/TripEngine.swift | sed -n '1310,1370p'
git show aef914c:ios/RydAR/SpokenCopy.swift
```

## Options

Scope the screen to the known pair and exact original phrase. The whole
clean corpus supplies the schedules and negative controls, not evidence for
a generalized detector. The continuation injection uses a retrospective
match proxy; the range variants apply on the original group even when the
proxy does not fire later. Changed-drive counts are for isolated timing edits
to each qualifying event, not output from candidate engines. In particular
they do not estimate effects of changing the engine's suppression distance.

| Option | Drives changed / delayed | Existing audible starts and Blue Ridge benefit | False-alarm risk and implementation surface |
| --- | ---: | --- | --- |
| A. Urgency / preemption | 10 / 0 ideal; 10 / 10 with handoff | Speed-first lets 8 mph block 12 mph; entry-first needs trustworthy route order and can still reorder existing warnings. Even strict legacy-first only preserves starts under ideal zero-time cancellation, and cuts the continuation before it finishes here. A modeled 0.10 s handoff delays both existing neighbors. | High: incomplete or reordered warnings; new scheduler, cancellation callbacks, audio-session behavior and ordering metadata from `TripEngine` to `SpeechPrompt`. |
| B. Fold into the next cue | 10 / 10 | Appending preserves the next cue's first sound but delays the half-mile cue by 2.43 s at 180 WPM; the 8 mph advice itself arrives later than the next cue's onset. Prefixing can delay the existing 12 mph instruction within the utterance; replacing it loses its distinct meaning. | Medium/high: conflates different curve advisories. Needs explicit copy and engine or scheduler changes (`SpokenCopy`, `TripEngine` or `SpeechPrompt`). |
| C. Shorter FIFO phrase | 10 / 10 | Even bare “8 mph” misses the gap in this parameter sweep, delaying both neighbors by 0.78 s foreground or 1.38 s vibration at 180 WPM. It says neither where nor for how long. A predicted free slot cannot guarantee safety against a newly arriving warning or notice. | High ambiguity; copy/trigger changes plus an admission mechanism if attempted (`SpokenCopy`, `TripEngine`, `SpeechPrompt`). |
| D. Extend the existing range to 750 feet | 10 / 0 | Smallest existing upward English distance bucket covering the projected entry; no new queue item. Equal expanded word count, so no later starts in this model, not a duration guarantee. “Seven” can take longer than “five,” and the limit comes after the distance. | Lower when the same route and member are confirmed; radial distance alone is not proof. Small copy/engine change plus route-range evidence (`Screening`, `SpokenCopy`, `TripEngine`). No speech scheduler change. |
| E. Prefer 800 feet when timing is the constraint | 10 / 0 | “Eight hundred” uses fewer modeled words than “five hundred fifty”; legacy submissions, pre-delay and first words stay identical. No modeled start moves later. One more distance bucket of conservative advice than D. | Same files as D; stronger range overstatement near exits/branches. Duration improvement is a model result, not a promise for Spanish, metric settings or every English voice. |

Counts were invariant across the full modeled sweep (150, 180 and 240 WPM
at each pre-delay). The full FIFO continuation control changed and delayed
the same ten drives, and added 1.78 s foreground or 2.38 s vibration to both
Blue Ridge neighbors at 180 WPM. The fixture and exported drives are
included in the denominator. These are modeled counterfactuals, not an
audio regression test or a zero-diff gate result for any proposed fix.

For E, increasing neither enqueue time, pre-delay nor voice duration is
sufficient: by induction the edited finish is no later and FIFO takes
`max` with the same next submission time. This proof depends on keeping
**every** later submission intact. In `Screening`, the formatted range is
returned along with the text; `TripEngine` stores it in `groupedCoverage`
and can suppress later warnings based on it. A prototype must decouple
spoken range from suppression state and leave warning dispatch and haptics
unchanged. The trigger must use confirmed along-road geometry and must
decline ambiguity, rather than special-case one curve ID or inflate all
distances. Verify unmodified advisories and all legacy warning emissions
across the replay corpus, including faults, then check both warning onset
and time to the actionable words across supported voice/locale combinations
and audio routes. If a hard real-device timing bound cannot be shown, do not
enable the rewrite for that configuration. There is no unconditional
production no-delay fix established here.

## Reproduce the timing screen

The harness uses FIFO and assumes submitted audio becomes ready at its replay time.
For each utterance, audible onset is `max(submission, previous finish) + pre-delay`;
finish is onset plus voice duration. The duration estimate is expanded English words
times `60 / WPM` plus an allowance for internal sentence/clause breaks. WPM is
a sensitivity parameter, not a conversion from Apple's default rate. `mph` is
expanded as “miles per hour”; a voice that spells it out consumes the same
word count in this approximation. This is neither a phone measurement nor an
upper or lower bound on a supported voice. The model excludes activation and
dispatch jitter, route changes, system interruptions, localization and
independently scheduled notices.

Use a release-mode `replay` CLI built from `aef914c` (not the app or a
simulator), the frozen Arkansas inputs and the
[national inputs and corpus recipe](drive-corpus.md#reproduction). The
following command uses the existing U2 and U4 batch artifacts: pinned,
seed-23 stress, fixture GPX and exported GPX respectively. The first two
sets come from `corpus_routes.py`; the latter two are GPX replay inputs.
Keep both copies of routes present in different cohorts; a case is a
cohort row, not a unique route ID.

```bash
W="$HOME/rydar-swarm-u11-design"
U="$HOME/rydar-swarm-u2"
V="$HOME/rydar-swarm-u4-u11"
mkdir -p "$W"
cat "$U/routes.jsonl" "$V/stress/routes.jsonl" "$V/fixture-gpx.jsonl" \
  "$V/export-gpx.jsonl" > "$W/clean.jsonl"
wc -l "$U/routes.jsonl" "$V/stress/routes.jsonl" \
  "$V/fixture-gpx.jsonl" "$V/export-gpx.jsonl"
SWIFT_DETERMINISTIC_HASHING=1 "$U/mac-build/out/Products/Release/replay" corpus \
  --input "$W/clean.jsonl" --out "$W/frozen.out.jsonl" --arm new \
  --scratch "$W/replay" --arkansas-legacy "$U/frozen/ios/RydAR/curves.sqlite" \
  --arkansas-outline "$U/frozen/ios/RydAR/ArkansasCounties.json" \
  --old "$U/reference.sqlite" --rydu "$U/us_exact.rydu"
sed -n '/^```python$/,/^```$/p' docs/results/blue-ridge-gap-design.md \
  | sed '1d;$d' > "$W/timing.py"
python3 "$W/timing.py" "$W/clean.jsonl" "$W/frozen.out.jsonl"
```

```python
import collections
import json
import re
import sys

A, B = "37021-17-232285", "37021-17-232286"
LOW = "Keep it under 8 mph."
SHORT = "8 mph."
FIRST = "Curves ahead for the next 550 feet, keep it under 8 mph."
NUMBERS = {
    "8": "eight", "12": "twelve", "550": "five hundred fifty",
    "750": "seven hundred fifty", "800": "eight hundred",
}


def duration(text, wpm):
    words = re.findall(r"[a-z]+|\d+", text.lower())
    count = sum(len(NUMBERS.get(w, "miles per hour" if w == "mph" else w).split())
                for w in words)
    return count * 60 / wpm + 0.10 * sum(text.rstrip(".!?").count(p) for p in ",.!?")


def timing(events, wpm, pre, priority=False, handoff=0):
    # Priority is idealized: continuation yields to ANY existing cue, not only
    # a lower advisory. It is dropped if the original queue is already busy;
    # if active when an original arrives, it is stopped and never resumed.
    finish = float("-inf")
    active_extra = False
    starts = {}
    for t, i, line in events:
        if priority and i == -1 and finish > t:
            continue
        if priority and i != -1 and active_extra and finish > t:
            finish = t + handoff
        start = max(t, finish) + pre
        finish = start + duration(line, wpm)
        active_extra = i == -1
        starts[i] = start
    return starts


def variants(events, group, t, nxt):
    if t is not None:
        yield "a ideal legacy priority", sorted(events + [(t, -1, LOW)]), True, 0
        yield "a priority + handoff", sorted(events + [(t, -1, LOW)]), True, 0.10
        yield "b append to next", [(ts, i, line + (" " + LOW if i == nxt else ""))
                                   for ts, i, line in events], False, 0
        yield "c short FIFO", sorted(events + [(t, -1, SHORT)]), False, 0
        yield "full FIFO control", sorted(events + [(t, -1, LOW)]), False, 0
    yield "d 750 ft", [(ts, i, line.replace("550", "750") if i == group else line)
                       for ts, i, line in events], False, 0
    yield "e 800 ft", [(ts, i, line.replace("550", "800") if i == group else line)
                       for ts, i, line in events], False, 0


stats = collections.defaultdict(collections.Counter)
total = groups = candidates = 0
with open(sys.argv[1]) as inputs, open(sys.argv[2]) as outputs:
    for raw, output in zip(inputs, outputs, strict=True):
        drive, trace = json.loads(raw), json.loads(output)
        assert drive["id"] == trace["id"]
        fixes = trace["fixes"]
        assert len(fixes) == len(drive["fixes"])
        events = [(f["t"], i, f["spoken"]) for i, f in enumerate(fixes) if f["spoken"]]
        total += 1
        counted_group = counted_candidate = False
        changed, delayed = set(), set()
        for j, (tg, group, line) in enumerate(events):
            if line != FIRST or {w["id"] for w in fixes[group]["warned"]} != {A, B}:
                continue
            counted_group = True
            origin = drive["fixes"][group]["s_m"]
            nxt = events[j + 1][1] if j + 1 < len(events) else None
            # Retrospective proxy, not a proposed runtime detector: the same
            # group, range consumed, silent good fix matching the same member,
            # before the next existing cue and within a 30-second window.
            k = next((i for i in range(group + 1, nxt or group + 1)
                      if fixes[i]["t"] - tg <= 30 and fixes[i]["gps_good"]
                      and fixes[i]["matched"] == B
                      and drive["fixes"][i]["s_m"] - origin >= 550 * 0.3048), None)
            counted_candidate |= k is not None
            t = fixes[k]["t"] if k is not None else None
            detail = k is not None and drive["id"] == "nc-blue-ridge-forward" and tg == 478
            if detail:
                entry = drive["curve_spans"][B][0]["entry_m"]
                print("Blue Ridge: group, candidate, next, following:",
                      tg, t, events[j + 1:j + 3])
                print("entry from group, gap, lead at candidate and next two:",
                      *(round(x, 1) for x in
                        (entry - origin, entry - origin - 550 * 0.3048,
                         *(entry - drive["fixes"][i]["s_m"]
                           for i in [k] + [e[1] for e in events[j + 1:j + 3]]))))
            for wpm in (150, 180, 240):
                for pre in (0.45, 1.05):
                    base = timing(events, wpm, pre)
                    for name, edited, priority, handoff in variants(events, group, t, nxt):
                        key = (name, wpm, pre)
                        starts = timing(edited, wpm, pre, priority, handoff)
                        lag = max(starts[i] - base[i] for i in base)
                        if any(i == -1 and i in starts or i in base and
                               text != fixes[i]["spoken"] for _, i, text in edited):
                            changed.add(key)
                        if lag > 1e-8:
                            delayed.add(key)
                        if detail and wpm == 180:
                            print(name, pre, [round(starts[i] - base[i], 2)
                                             for _, i, _ in events[j + 1:j + 3]])
        groups += counted_group
        candidates += counted_candidate
        for key in changed | delayed:
            stats[key]["changed"] += key in changed
            stats[key]["delayed"] += key in delayed
print("drives / matching group / candidate:", total, groups, candidates)
assert total == 2120
for key, counts in sorted(stats.items()):
    print(*key, counts["changed"], counts["delayed"])
```

## Scoped implementation and acceptance checks

The range rewrite is limited to the known westbound Blue Ridge approach,
the exact two-member group and the existing imperial, uncounted 550-ft
cue at 8 mph. The app has no general along-road route model to apply this
rewrite elsewhere. The location and heading guard anchors the edit to the
projected approach, and the existing group and fix validity checks still
run first. Metric or counted cues keep their previous wording. The curve
stretches, caps and rounded range stored in `groupedCoverage` are unchanged.

To compare the implementation, set `BASE` and `HEAD_REPLAY` to release
`replay` binaries from integration before the change and the candidate.
Build instructions are in the [replay README](../../tools/replay/README.md).
Use the combined clean input and national artifacts above. The audit rejects
any changed field except the scoped spoken range, checks entry against the
new range, and requires identical candidate fixes in both stores.

```bash
mkdir -p "$W/impl-audit"
run() {
  SWIFT_DETERMINISTIC_HASHING=1 "$1" corpus \
    --input "$W/clean.jsonl" --out "$W/impl-audit/$2.jsonl" --arm "$3" \
    --scratch "$W/impl-audit/$2" --arkansas-legacy ios/RydAR/curves.sqlite \
    --arkansas-outline ios/RydAR/ArkansasCounties.json \
    --old "$U/reference.sqlite" --rydu "$U/us_exact.rydu"
}
run "$BASE" baseline new
run "$HEAD_REPLAY" candidate-rydu new
run "$HEAD_REPLAY" candidate-sqlite old
python3 tools/replay/corpus_blue_ridge_range.py "$W/clean.jsonl" \
  "$W/impl-audit/"{baseline,candidate-rydu,candidate-sqlite}.jsonl
python3 -m pytest -q tools/tests/test_blue_ridge_range_replay.py
```

The audit rewrote ten of the 2,120 drives and found no other changed
per-fix fields. The projected entry was 218.76–220.07 m down the road
from the rewritten cue, inside 800 ft and outside 550 ft. The
[Arkansas CI gate](../../tools/ci/drive_corpus.sh) separately checks the
unchanged launch fixtures and the blocking fault allowlist.

Check the archived Haden, Old Wire and Oklahoma inputs against both
engines. Use the shipped Arkansas store for the Arkansas captures and
the national reference for Oklahoma; using only the national reference
can make the Arkansas comparisons vacuous.

```bash
mkdir -p "$W/capture-audit"
for capture in haden-rd-adult old-wire-approach-adult ok-north-shartel-avenue-adult; do
  out="$W/capture-audit/$capture"
  jq -c 'select(.type == "fix" and .lat != null and .lon != null)' \
    "$V/captures/$capture.jsonl" > "$out.jsonl"
  db=ios/RydAR/curves.sqlite
  case "$capture" in ok-*) db="$U/reference.sqlite";; esac
  SWIFT_DETERMINISTIC_HASHING=1 "$BASE" trace --capture "$out.jsonl" \
    --old "$db" --scratch "$out-base" --out "$out-base.json"
  SWIFT_DETERMINISTIC_HASHING=1 "$HEAD_REPLAY" trace --capture "$out.jsonl" \
    --old "$db" --scratch "$out-head" --out "$out-head.json"
  cmp "$out-base.json" "$out-head.json"
  jq -e '.warnings | length > 0' "$out-head.json"
done
```

The macOS duration probe uses the app's voice picker, copy formatter and
default utterance rate; `write` renders PCM buffers without playback.
It measures the voice-duration component, excluding the app's unchanged
pre-delay, and does not measure iPhone onsets. It includes the earlier
grouped speed edits as separate controls. It does not access the
synthesizer's playback output.

```bash
S=tools/replay/measure_grouped_speech.swift
{
  printf 'import AVFoundation\nimport Foundation\n'
  sed -n '/^enum SpeechVoicePicker/,$p' ios/RydAR/SpeechPrompt.swift
} > "$W/SpeechVoicePicker.swift"
{
  printf 'import Foundation\n'
  sed -n '/^func safeInt/,/^let feetPerMeter/p' ios/RydAR/Screening.swift
} > "$W/Units.swift"
swiftc -j 1 "$S" "$W/SpeechVoicePicker.swift" "$W/Units.swift" \
  ios/RydAR/SpokenCopy.swift -o "$W/measure-grouped-speech"
"$W/measure-grouped-speech" > "$W/voice-timings.tsv"
```
