# Grouped curve coverage in v2.0.0

[PR #48](https://github.com/aravhawk/RydAR/pull/48), merged as `0664715`, keeps the lower advisory of an earlier group in force while the slower member's approach track still exists. The candidate member must remain ahead and unreached, and speed × elapsed time since the cue plus the distance to the candidate must exceed the rounded distance the driver heard. Reaching a slower member is not the same as passing it.

## Clean replay

| Drive set | Drives | Extra standalone cues | Extra group cues | Cues/km, before → after |
|---|---:|---:|---:|---:|
| Pinned | 42 | 3 | 1 | 1.39269 → 1.40631 |
| Stress | 2,016 | 104 | 38 | 1.38839 → 1.39846 |
| Fixture GPX | 20 | 0 | 0 | 1.47271 → 1.47271 |
| Exported GPX | 42 | 2 | 1 | 1.02279 → 1.03298 |
| **Total** | **2,120** | **109** | **40** | **1.38131 → 1.39144** |

Compared with the engine before #39, no existing clean cue was removed, delayed, made faster, or reworded. North Carolina Blue Ridge fix 700 again says “Slow to 12 mph for the curve ahead.” for `37021-17-232284`; v3 had instead grouped it with the rearmed `37021-17-232286`. V4 drops 48 v3-only cues: on stress drives, 11 Hawaiʻi and 4 Oregon cues had slower blockers already reached but not passed, and 32 North Carolina cues had a slower member still tracked farther away. One North Carolina pinned cue had the same farther-away blocker. Hawaiʻi's busiest kilometre has 10 cues, down from 11 on v3; the busiest minute remains at 8.

On the constant-pace switchback routes, Oregon still warns **33.8 m** before entry. North Carolina's v3 follow-up (41.8 m lead) is suppressed because an earlier 8-mph member is still pending. Hawaiʻi, Montana and Kentucky do not get follow-ups at 10 m/s: effective speed is 21.25 mph, below their respective own-curve thresholds of 22.40, 24.87 and 22.96 mph. The faster Kentucky stress variant `p5` still warns **80.6 m** before entry, above its 34.7 m minimum lead.

## Simulator transcripts and fault limitation

Replaying the archived Haden, Old Wire and Oklahoma captures produces the same transcripts as the engine before #39. In Haden, v3 had issued 17 mph with 30.7 m left in the 10-mph member. In Oklahoma, it had issued 16 mph with 31.0 m left in the 15-mph member. V4 drops both follow-ups. Old Wire and the three checked-in fixture expectation files are unchanged. The simulator sidecars are generated from the checked-in manifest; only the North Carolina and Oregon national cue rows change.

V4 does not reconcile two independently anchored groups. In `mt-beartooth-forward` with 3 m GPS jitter (seed 23), the engine has an earlier 17-mph group member still tracked when it announces a new 20-mph group at fix 999. The 20-mph curves begin 59.2 and 133.6 m ahead; the still-tracked 17-mph member begins 208.8 m ahead, after both curves. The engine before #39 emitted the same two cues at fixes 998–999. V4 also issues one 18-mph repeat in a 60 m/s Hawaiʻi fault after the earlier 11-mph neighbor has completed; 18 mph is the later bend's own advisory. Neither observation is a claim that faulty GPS inputs are safe.
