# Fault-gate triage (WS23-D)

Triage of the red FAULT gate in [drive-corpus.md](drive-corpus.md) (WS23-A, PR #36). These are Linux replays through
the production Swift engine at `conrad/integration` `ef06795`. They are not road results.

## Summary

See [grouped curve coverage in v2.0.0](grouped-coverage-fix.md) for the shipped fix and its replay results.

1. **One real safety defect, and it is present on clean drives.** On winding roads a grouped cue's spoken range can end
   before a member curve begins along the road. That member is then never warned on its own. 15 of 83 measurable clean
   group members start beyond the spoken range, and 7 of those never get another cue.
2. **No cue is faster than its curve's own formula speed.** 0 of 129 "higher spoken limit" flags exceed the member's
   own advisory, and all 3,071 standalone cues equal the formula speed. The "higher" screen compares against the clean
   *group minimum*, so its definition is wrong.
3. **Most along-route range flags (748) and repeat flags (682) are the clean behaviour repeated in each fault run.**
   They are not caused by the faults. Each fault run re-counts the clean drive's own range shortfalls and its re-cues on
   switchbacks.
4. **"Warnings after a pass" (944) also occur on clean drives.** They come from switchbacks: a curve already driven sits
   inside the straight-line "ahead" cone again. The result is an extra cue, never a higher one or a missing one. That is
   a precision problem rather than a safety one, though it also corrupts the dropout screen's oracle.
5. **Two smaller real robustness issues.** 8 m jitter can silence a short-lead curve for the pass, because a 10 m
   approach slack is smaller than the noise. Sparse fixes (one every 50 m, or 0.5 Hz) can skip curves. The engine fix
   for item 1 is being prepared on `conrad/fix-grouped-coverage` (WS23-E). It adds cues on clean drives, so it needs
   Arav's approval.

## Method

- **Clean range question.** All 51 clean grouped cues in `tools/replay/corpus_expected_warnings.json` (national and
  launch modes), against the WS23-A `routes-pinned` curve spans. Spoken range is parsed from the cue. Along-road entry
  and exit are `entry_m - station_m` and `exit_m - station_m`.
- **Fault classes.** All 19 faults (seed 23, WS23-A transforms and `stable_seed`) were replayed through the candidate
  engine for these drives:
  - `hi-tantalus-forward`, `ky-red-river-gorge-forward`, `mt-beartooth-forward`, `or-pacific-coast-forward` and
    `co-lookout-mountain-forward`, each against its WS10b per-state record (`records/XX.sqlite`) with a world
    outline, and with spans regenerated against that record;
  - the four Arkansas drives against the bundled `ios/RydAR/curves.sqlite`.

  That is 171 fault runs. The WS23-A `findings()` checker was applied unchanged, then each flag was sub-classified.
  "Own advisory" is `floor(sqrt(15·R·(f−0.02)))`, the Screening.swift formula. All 3,071 standalone cues match it.
- **Coverage.** A clean-warned curve visit is covered in a fault run when some cue names it at a true station before
  its entry, at a speed at or below its own advisory.
- Local counts are per single store, so WS23-A's national counts (both stores, 42 drives) are roughly 2× and wider.
  The proportions are what carry over.

## Table

| Class (WS23-A count) | Local repro | Verdict | Evidence | Fix or corrected property | Severity / likelihood |
| --- | --- | --- | --- | --- | --- |
| Grouped range along route (748 of 2,864; radial 0) | Clean: 9 entry-uncovered and 9 exit-only. Faults: 167 entry and 153 exit (≈ the clean defect × 19 faults) | **(1) Real defect, clean drives** | See [the clean along-route result](#the-clean-along-route-result) | Engine: re-open a member's own cue once the driver has travelled past the spoken range. Gate: keep the along-route check, but require that the range covers each member's **entry**. Report exit coverage separately. | High on switchback roads (HI, MT, KY, OR, NC). Frequent there: 15 of 83 clean members. |
| Higher spoken limit (334 of 17,070) | 125 fault flags and 4 clean, **0 above own advisory** | **(3) Misdefined** | Clean grouped cue at the group minimum (10 mph), then the fault drive speaks the member's own 17 mph (`haden-fault-replay.jsonl`). `CurveAlerts.spokenLine` uses `min` over members (Screening.swift:331). `speed_above_member_advisory` never fires because the replay output carries no `advisory_mph`. | Property: every cue speed ≤ min(own advisory of each member). Add `advisory_mph` per warned member to the replay output. Plus the coverage property below. All 334 drop out. | None found |
| Warning after a pass (944) | Clean: 23. Faults: 406, of which 391 are ≥100 m past the exit | **(2) Extra cue, present clean** (precision) | Example: HI clean cue "Slow to 11 mph" for `HI-4-5866-481` 372 m after its exit, while the engine sees it 132 m ahead. Straight-line cone ahead (`ahead`, TripEngine.swift:839) plus `confidence ≥ 0.9` cannot tell "ahead on the road" from "ahead across the switchback". | Gate: compare with the clean run's own after-pass set and flag only fault-only cases. Optional engine: ignore a curve whose track was physically reached (`minDistance ≤ onCurveMeters`) in this trip. That would remove clean cues, so it needs approval. | Low (extra cue). Common on switchbacks. |
| Repeat on a single passage (682) | Clean 15 per drive set. Faults 8 to 24 per fault; jitter 3/8/15 m adds +9/+6/0, teleport +5, very_high_speed +3 | **(2) Noise and (3) baseline** | The same 15 repeats appear in faults that don't move the position at all (stale, crawl, heading), so they come from the clean drive: a group cue, then the member re-cued standalone after its track "passes" on a switchback (TripEngine.swift:611). | Gate: count only repeats in excess of the clean run's repeats for the same (curve, visit). With the WS23-E fix, also allow one re-cue after the group range has expired. Bound jitter excess at ≤1 per curve visit. ≈95% drop out. | Low |
| Missed post-dropout opportunity (8) | 3 | **(3) Mostly misdefined** | HI `HI-4-5867-485` (30 s and 180 s dropouts): the only clean post-gap "opportunity" is a group cue at 5,018 m, which is **988 m after the curve's exit** (a spurious after-pass member). MT `MT-12-43517-113209` has no span and is unverified. | Gate: an opportunity counts only if the clean cue's station is before that member's entry (route spans), or if it is pass-checked by clean completion. | None found locally |
| Hawaii 13 cues/km vs 12 (stress p5, `gps_jitter_15m`) | Pinned HI clean already peaks at 12 per km. Locally all faults stayed ≤12. | **(2) Noise on a dense road** | 57 curves in 10.9 km. The screen is an unvalidated overload heuristic (contract). | Keep the screen. Report clean peak and fault excess; flag excess >1 over clean. Re-measure after WS23-E (adds cues). | Low |
| *Not screened by WS23-A:* silent skip with accepted fixes | 186 uncovered visits. Outage 40 and accuracy-rejected 3 (expected). `background_distance_filtered` 103, `low_frequency_0_5hz` 8, `gps_jitter_15m` 20, `gps_jitter_8m` 4, `low_speed_crawl` 2, stale or duplicate 2 | **(1) conditional** for 8 m jitter and sparse fixes. **(2)** for 15 m jitter (reported hacc 5 m is a 3× lie) and crawl (driver below advisory). | 8 m: MT `113175`/`113193` (clean lead 54 m) and OR `448230`/`448241` (104 m and 37 m). Likely mechanism, not traced fix by fix: the receding check `distance <= minDistance + approachSlackMeters` (10 m, TripEngine.swift:676-681) puts the curve in `silencedThisPass` on one noisy fix. Course is not perturbed by the fault. Sparse: the 3-fix streak with a 5 s continuity gap (`requiredFixes`, `matchGapSeconds`) cannot complete at 50 m spacing. Production uses `kCLDistanceFilterNone` (TripEngine.swift:1451), so likelihood is low. | Engine (proposal): silence as receding only after 2 consecutive receding fixes, or slack = max(10, hacc). For sparse fixes, allow streak continuity by distance (≤60 m) as well as time. Clean fixes recede monotonically, so expect clean zero-diff. Verify before shipping. Gate: add the coverage property (every clean-covered visit must be covered before entry at ≤ own advisory, unless the fault removed or rejected all fixes in its warning window). | Medium for 8 m urban-canyon jitter on short-lead curves. Low for sparse. |
| *Later cue* (lead shrinks ≥50 m) | 87 (bdf 22, 0.5 Hz 22, jitter 8/15 m 14 each) | **(2)** | None below the minimum warning distance (30 m or 3 s). | Coverage property with the lead floor at the minimum warning distance. | Low |

## The clean along-route result

**Yes: without any fault, the grouped range can fail to cover a member's start.** Comparing the 51 clean grouped cues
with the pinned route spans, 83 members have spans. 15 start beyond the spoken range and 25 end beyond it.

| Drive, cue station | Spoken | Member | Along-road entry | Re-cued later? |
| --- | --- | --- | ---: | --- |
| `hi-tantalus-forward` 6,140 m | half mile (805 m), under 8 | `15003-4-502` | 969 m | **no** |
| `hi-tantalus-forward` 6,630 m | 950 ft (290 m), under 8 | `15003-4-500` | 326 m | **no** |
| `mt-beartooth-forward` 13,630 m | quarter mile (402 m), under 20 | `30009-12-113181` | 629 m | **no** |
| `or-pacific-coast-forward` 16,260 m | 950 ft (290 m), under 11 | `41041-10-448234` | 335 m | **no** |
| `ky-red-river-gorge-forward` 5,110 m | quarter mile (402 m), under 13 | `21197-17-97011` | 442 m | **no** |
| `nc-blue-ridge-forward` 6,820 m | 600 ft (183 m), under 8 | `37021-17-232286` | 214 m | **no** |
| `or-pacific-coast-forward` 14,260 m | quarter mile, under 11 | `41041-10-448221` | 407 m | **no** |
| `hi-tantalus-forward` 830 m | half mile, under 7 | `15003-4-482` | 2,685 m | yes (3,390 m) |

The worst case groups a curve 2.7 km away along the road. The Haden fixture (`007-517-1495`) is an exit-only shortfall:
its entry at 180 m is inside 650 ft. Local per-state replays reproduce this independently (HI 6, KY 1, OR 1 entry
shortfalls on clean drives).

**How it happens:**

- **Range.** The spoken range is the straight-line distance to each member's farthest stored vertex (`Geo.farthestMeters`,
  TripEngine.swift:64, stored as `reach` at :900). `spokenLine` takes the maximum (Screening.swift:332), and
  `distancePhrase(atLeast: true)` rounds it up (SpokenCopy.swift:72).
- **Membership.** Members are chosen and ordered by straight-line distance, with a 400 m straight-line gap
  (Screening.swift:316-326). Candidates are filtered to `ahead` and to the same road (TripEngine.swift:762-776).
- **Silencing.** Every member goes into `spokenThisPass` (TripEngine.swift:691), which blocks its own cue (:672). It is
  released only when the track counts as passed (:611) or leaves the 450 m search area (:624). The release happens on
  Tantalus at 830 m, by luck, but not in the seven rows marked "no".

**Consequence.** The driver hears "for the next half mile, keep it under 8". At half a mile the stretch is literally over,
and curve 502 begins 164 m later with no cue. The group speed itself is safe (it is the group minimum). The defect is
the release point and the silence that follows.

**Conservative fix (proposal; WS23-E is implementing it for review, not merged).** Keep a trip odometer over accepted
fixes. When a grouped cue is spoken, remember the odometer reading and the spoken end for each member. Once the driver
has travelled past that end and a member is still ahead and was never physically reached
(`minDistance > onCurveMeters`), clear its `spokenThisPass` entry so the normal standalone rules decide whether and when
it speaks. This never removes, delays, rewords or lowers an existing cue, and never raises a speed. On clean drives it
only **adds** standalone cues on winding roads: the seven "no" rows above, plus any member released before its pass.
Noise inflates the odometer, which only makes the re-cue earlier. An alternative is to exclude a member whose nearest
point is farther than the previous member's reach plus 400 m, but that changes group text and needs more approval.

## Corrected gate properties

- **Speed:** every spoken cue's speed ≤ min over warned members of each member's own advisory. Emit `advisory_mph` per
  warned member from `tools/replay/Sources/Replay/Corpus.swift`. Drop the "vs clean visit" comparison, or keep it as
  information only.
- **Coverage (new, replaces "missing post-dropout" as the main omission check):** for every clean (curve, visit)
  covered by a cue before its route entry, the fault run must also cover it before entry, at ≤ own advisory and with
  lead ≥ the minimum warning distance. It is excused only if every fix in the clean cue's window was removed or
  rejected (outage, stale, or accuracy).
- **Grouped range:** the spoken range ≥ along-route distance to each member's **entry**. This is a hard check and
  applies to clean drives too. Report exit coverage as information.
- **After-pass and repeats:** flag only what goes beyond the clean run on the same drive. Absolute counts stay in the
  report.
- **Density:** report clean peak and fault excess per window, and flag an excess above 1 cue.

With these definitions the numbers that drop out are the "higher" flags (all of them, as false positives), most repeats
and after-pass flags, and the HI dropout misses. What remains is the clean range-entry defect, the 8 m jitter silencing,
and sparse-fix skips. These stay red until fixed or accepted by Arav.

## Reproduce

```bash
python3 tools/replay/corpus_routes.py --reference "$REC/HI.sqlite" --arkansas ios/RydAR/curves.sqlite \
  --out "$W/routes-HI" --only hi-tantalus
python3 tools/replay/corpus_replay.py --replay "$R" --launch-only --arkansas "$REC/HI.sqlite" \
  --outline "$W/world.json" --drives "$W/routes-HI/routes.jsonl" --seed 23 --work "$W/out-HI" \
  --out "$W/res-HI.json" --report-only
```

`world.json` is `{"rings":[[-179.9,-89,179.9,-89,179.9,89,-179.9,89,-179.9,-89]]}`. `$REC` is the WS10b
`national/records` directory. The analysis scripts (`analyze.py`, `clean_range.py`) were scratch and are not checked
in. Their logic is described above.

## Arkansas fixture CI policy

`bash tools/ci/drive_corpus.sh WORK_DIR` runs the launch-policy replay in the existing Ubuntu CI job.
Pinned clean zero-diff, launch coverage, replay resource limits, and the launch warning contract remain independent gates.
The rules above describe the historical stress report; the blocking launch gate uses these rules:

- **Named coverage:** a GPS-accepted warning must name the curve (individually or as a group member), speak at or
  below its own advisory, and precede its projected entry by at least `max(30 m, 3 s × reported speed)`.
  Only clean visits that meet this same rule are compared. The existing unavailable-GPS and below-threshold crawl
  rules still apply. Other misses block unless explicitly listed. First qualifying cue shifts from clean, in seconds
  and metres, are informational. An unrelated cue never covers a curve, even if it spoke a lower speed.
- **Advisory and pending groups:** a cue above any named member's own advisory blocks. A later cue that names
  a previously grouped visit cannot exceed the advisory of another member of that group while the other visit's
  exit is still ahead or at the current route station. Pending status uses projected exits or clean completion
  evidence when available. Spoken range ending before a group member's entry remains independently checked.
- **After-pass and spam:** after-pass cues block unless allowlisted by exact fix and visit. Repeat counts and
  density excess over clean are informational. More than eight curve utterances in any half-open 60-second window
  or twelve in any half-open kilometre blocks on either arm; a group counts as one utterance.

The [allowlist](../../tools/ci/drive-corpus-fault-allowlist.json) keys each exception by drive ID, arm, fault,
property, curve ID, visit, fix, and excess. Each entry points to the documented limitation. It grants one
occurrence per row; a violation on a different curve or visit, or an extra occurrence, still fails. Advisory,
pending-group speed, and spam violations are not eligible for exceptions. The current 8 m Haden jitter case
needs no exception: its named cues for `007-517-1492` and `007-517-1495` still have sufficient lead.

The exact after-pass exception is Haden forward at the 22 m/s fixture pace: under `heading_flips`,
`007-517-1491` is warned at fix 88 after its projected exit, consistent with the switchback mechanism above.
Sparse-fix exceptions are the individually listed misses under the 50 m distance filter or 0.5 Hz sampling.
The outage exceptions are the listed Haden reverse 22 m/s misses after `dropout_30s` or `tunnel`;
callback recovery need not immediately restore a useful approach history.
