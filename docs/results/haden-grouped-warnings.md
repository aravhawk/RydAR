# WS21: Haden Road warning coverage

**Keep the Haden safety item open.** In [simulator run 46480677057](https://github.com/aravhawk/rydar/actions/runs/46480677057), the engine requested “Curves ahead for the next 400 feet, keep it under 10 mph.” It did not request any spoken 17 mph line. Replaying the recorded inputs gives the same grouped message and marks both the 10 mph curve (`007-517-1496`) and the 17 mph curve (`007-517-1495`) warned. That is intentional grouping, not a dropped curve **inside the matcher**. But the message asks the driver to hold 10 mph for 400 feet, and the 17 mph curve starts about **429 feet** down the fixture and ends about **526 feet** down it. The message did not convey 17 mph, and its stricter instruction expires before that curve. The probe logs the request before audio playback, so it cannot establish what was audible in the simulator.

## Replay results

Base: `2f80d38`; Linux x86_64, Swift 6.2.4, bundled Arkansas SQLite store, adult, unsure tread, no camera or braking. The route is [fixtures/haden-rd.gpx](../../fixtures/haden-rd.gpx) (216 waypoints, approximately 10 m apart). The [WS18 reference](../../ios/RydARTests/GPXReferenceTests.swift) resamples at 15 m per second; the [live drive test](../../ios/RydARUITests/DriveReplayUITests.swift) plays the original waypoints while reporting 15 m/s. The Linux tool uses the real `TripEngine`; the WS18 reference directly drives `TripMatcher`.

All Linux GPX fix indices below are zero-based. Unless noted, the Linux cases use the WS18 daytime reference epoch. “10 group (500 ft)” is exactly “Curves ahead for the next 500 feet, keep it under 10 mph.” All ungrouped warnings use “Slow to N mph for the curve ahead.”

| Inputs, all reporting 15 m/s | Fixes | Every warning (fix: target mph) |
| --- | ---: | --- |
| WS18 reference artifact, 15 m steps, 1 Hz, daytime | 144 | 10: 10; 13: 17; 77: 13; 110: 12 |
| Linux, 15 m steps, 1 Hz, daytime | 144 | 10: 10; 13: 17; 77: 13; 110: 12 |
| Linux, 15 m steps, 1 Hz, default nighttime epoch | 144 | 10: 10; 12: 17; 75: 13; 108: 12 |
| Linux, original GPX waypoints, 1 Hz | 216 | 15: 10; 20: 17; 115: 13; 164: 12 |
| Linux, resampled 10 m steps, 1 Hz | 215 | 15: 10; 20: 17; 115: 13; 164: 12 |
| Linux, 10 m steps, course noise up to ±27°, seed 1 | 215 | 22: 10 group (500 ft, IDs 1496 and 1495); 117: 13; 167: 12 |
| Linux, 10 m steps, fix-time jitter up to ±0.25 s, seed 1 | 215 | 15: 10; 20: 17; 115: 13; 164: 12 |
| Linux, 10 m steps, both noise and jitter, seed 1 | 215 | 22: 10 group (500 ft, IDs 1496 and 1495); 117: 13; 167: 12 |

Course noise can reproduce the missing standalone number even without a GPS dropout. All four curve IDs still appeared across the warnings in each of 32 noise seeds. Seed 1 delayed the first cue seven fixes (175 → 105 m of lead for 1496), the 13 mph cue two fixes (177 → 157 m) and the 12 mph cue three fixes (177 → 147 m). All still had over 100 m of approach lead in this case. The sweep is a sensitivity check, not a statistical model of phone heading errors. Time jitter by itself changed no fix index. It perturbs capture and processing time together, keeping fixes fresh; it is not a GPS outage or callback backlog.

### What the live and reconstructed traces show

The live `curve` event is emitted before the probe increments its fix counter. The table uses the corresponding one-based `fix` event indices (one more than the raw live `curve.fix` values). Linux capture mode reports the existing one-based fix IDs.

| Source | Every warning (fix: target mph) |
| --- | --- |
| Final CI run 46480677057 | 27: 10 group (400 ft); 117: 13; 166: 12 |
| Reconstructed final run, daytime | 27: 10 group (400 ft, IDs 1496 and 1495); 117: 13; 166: 12 |
| Earlier CI run [46442273553](https://github.com/aravhawk/rydar/actions/runs/46442273553) | 22: 17; 23: 10 group (550 ft); 117: 13; 166: 12 |
| Reconstructed earlier run, daytime | 22: 17; 23: 10 group (550 ft, IDs 1496 and 1495); 117: 13; 166: 12 |
| Final capture made fresh at 1 Hz, same logged positions and course, daytime | 22: 17; 23: 10 group (550 ft, IDs 1496 and 1495); 117: 13; 166: 12 |

The final artifact displayed 17 mph for 1495 at fix 14, 250.1 m away. The next logged processing time jumped from 43.742 to 57.306 s; fixes 15–24 were processed in a burst and were all “Waiting for location.” There was a “GPS signal lost. Curve warnings are paused.” notice. Fixes 25–27 were ready again, and 27 generated the cue. Making the captured sequence fresh restored a standalone 17 and moved the grouped warning four waypoints (~40 m) earlier in the reconstruction. This isolates the observed gap/recovery as a lead-time factor without establishing why Core Location rejected those fixes: CI logs rounded position and course and an app-relative processing time, not Core Location timestamps, horizontal accuracy or the real audio. Reconstruction approximates a ready fix as age 0 and any rejected fix in this trace as age 4 s. It is not an exact reproduction of those missing fields.

## Why the group is marked warned before it is covered on the road

- [TripEngine.swift:505–512](../../ios/RydAR/TripEngine.swift#L505-L512) limits speech candidates to high-confidence matches and excludes same-road bends from junction ambiguity. [TripEngine.swift:822–835](../../ios/RydAR/TripEngine.swift#L822-L835) uses course both to reject lateral offsets and to calculate confidence, so heading can change group membership and delay first eligibility without changes in speed or timing. [TripEngine.swift:278–285](../../ios/RydAR/TripEngine.swift#L278-L285), [463–470](../../ios/RydAR/TripEngine.swift#L463-L470) and [776–794](../../ios/RydAR/TripEngine.swift#L776-L794) reject stale fixes and reset the required match streak across a long gap.
- [TripEngine.swift:660–686](../../ios/RydAR/TripEngine.swift#L660-L686) chooses an eligible bend, constructs its group, and marks **every** member spoken for the pass. [TripEngine.swift:748–765](../../ios/RydAR/TripEngine.swift#L748-L765) builds the same-road group using each curve's *nearest point* distance, not distance along the road to its exit. [Screening.swift:309–335](../../ios/RydAR/Screening.swift#L309-L335) uses only the group's minimum speed and its last member's nearest-point distance. [SpokenCopy.swift:70–80](../../ios/RydAR/SpokenCopy.swift#L70-L80) and [120–131](../../ios/RydAR/SpokenCopy.swift#L120-L131) round that distance for the voice cue. The result is not “10 then 17”; it is a single 10 mph instruction with a finite range.
- At reconstructed fix 27 the matcher measures 1496 at 75.0 m and 1495 at 120.5 m as the crow flies. On the GPX, projecting the stored 1495 geometry onto the route puts it at 130.7–160.4 m (429–526 ft). Even rounding upward from 120.5 m to 400 ft (121.9 m) falls ~9 m short of entry. [TripEngine.swift:1256–1261](../../ios/RydAR/TripEngine.swift#L1256-L1261) calls the test hook before asking the speech layer to play the line.

**Engine handoff:** The fix needs to preserve the current first-cue timing and minimum speed while giving a group instruction that holds through its last bend. A nearest-point distance plus arbitrary padding is not a coverage guarantee; the engine has nearby curve polylines but no driven path to the last bend's exit. Evaluate range-free wording tied to all bends (including intelligibility, localization and time to hear the speed) or a proven conservative route-length bound. Separately, use a real phone trace with GPS timestamps and audio acknowledgments to assess callback backlog and course-related lead loss. No warning logic or UI was changed.

## Fix (Opus 5.5 medium)

**Rule that produced the gap.** `CurveAlerts.spokenLine` (Screening.swift) spoke the range of the last group member's *nearest point* (`CurveApproach.distanceMeters`), and `SpokenCopy.distancePhrase` rounded it to the nearest 50 ft, quarter or half mile, so it could also round down (420 m was "quarter mile", 0.64 mi was "half mile"). `TripMatcher.ingest` (TripEngine.swift, the `chosen` block) then inserts every member into `spokenThisPass`, so no member speaks again. A bend whose far end lay past the spoken range was marked warned with nothing covering it.

**Change.** Each scored curve now carries `reach`, the straight-line distance to its farthest stored point (`Geo.farthestMeters`); `CurveApproach.reachMeters` passes it into the group. A grouped line speaks the largest reach in the group, and `distancePhrase(meters:atLeast: true)` rounds every step up (50 ft or 50 m steps, quarter mile only up to 0.25 mi, half mile only up to 0.5 mi, tenths rounded up). No speed, timing, eligibility, grouping membership, or single-curve line changed. Regression test: `ios/RydARTests/GroupedCoverageTests.swift` (also runs on Linux via a symlink in `tools/replay/Tests/PlatformTests`); it failed with 5 assertion errors before the fix and passes after.

**Haden, recorded final CI fixes, after the fix:** fix 27 "Curves ahead for the next **500 feet**, keep it under 10 mph." (was 400 ft), covering 1495's entry at 429 ft. The exit is at about 526 ft along the road, but its farthest point is only about 150 m in a straight line, so a straight-line range does not guarantee coverage through the end of a bend on a winding road. The engine has no driven path, so this residual stays for the real-device check.

**Acceptance, before (`8c36c89`) vs after, both stores, every spoken warning compared per curve** (`replay ... --warnings`, `tools/replay/classify_warning_changes.py BEFORE.jsonl AFTER.jsonl`):

| Gate | Runs identical | Runs differing | Removed | Later | Higher speed | Shorter range | Longer range, same fix and speed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| GPX fixtures × 5 speeds, both stores | 12 | 8 | 0 | 0 | 0 | 0 | 16 curve-warnings |
| Synthetic seed 1, 4,000 drives × 2 stores | 5,072 | 2,266 | 0 | 0 | 0 | 0 | 5,166 |
| Synthetic seed 2, 3 m jitter | 5,002 | 2,377 | 0 | 0 | 0 | 0 | 5,482 |

Every difference is the same warning at the same fix and the same speed with a longer stated range. Classification: for each curve warned before, find its first warning after; removed, later, higher speed or shorter range is a regression. The national RYDU gate was not rerun here; grouped lines there will change wording the same way, so the RYDU reference needs a rerun.

## Verification scope

All 45 Linux replay package tests passed. The 10 Arkansas GPX drives produced the same JSON as the uninstrumented integration binary, and all 10 had identical warnings between the bundled SQLite and compact stores. The 4,000 seeded Arkansas synthetic drives also reproduced the uninstrumented results (excluding elapsed runtime), including the pre-existing SQLite/compact differences. This is not the nationwide gate in [OFFLINE_US.md](../OFFLINE_US.md): the exact-radius national pack and corresponding SQLite export were not in this checkout.

## Reproduce

From the repository root with Swift 6.2, `jq`, and repository access for the two Actions artifacts:

```bash
W="$HOME/.capy/work/ws21"
mkdir -p "$W"
swift build --package-path tools/replay -c release --product replay --scratch-path "$W/build"
R="$W/build/release/replay"
trace() { "$R" trace --old ios/RydAR/curves.sqlite --epoch 1792000000 --scratch "$W/trace" "$@"; }
G=fixtures/haden-rd.gpx
trace --spacing 15 "$G"
trace --spacing 15 --epoch 1800000000 "$G"    # Default replay epoch, nighttime
trace --spacing original "$G"
trace --spacing 10 "$G"
trace --spacing 10 --course-noise 27 --seed 1 "$G"
trace --spacing 10 --time-jitter 0.25 --seed 1 "$G"
trace --spacing 10 --course-noise 27 --time-jitter 0.25 --seed 1 "$G"
for seed in {1..32}; do trace --spacing 10 --course-noise 27 --seed "$seed" "$G"; done
for run in 46480677057 46442273553; do
  gh run download "$run" -R aravhawk/rydar -n ui-drives -D "$W/$run"
  src="$W/$run/ws18/events/haden-rd-adult.jsonl"
  jq -c 'select(.type=="curve" or .type=="notice")' "$src"
  jq -c 'select(.type=="fix" and .fix>=2 and .fix<=216 and .lat!=null and .lon!=null)' \
    "$src" > "$W/$run-fixes.jsonl"
  trace --capture "$W/$run-fixes.jsonl"
done
jq -c '.t=.fix | .gps="GPS ready"' "$W/46480677057-fixes.jsonl" > "$W/fresh.jsonl"
trace --capture "$W/fresh.jsonl"
```

To reproduce the route-distance check, project each vertex of the stored last bend onto the nearest GPX segment, then subtract the group fix's station (the 26th GPX waypoint, zero-based index 25; the first logged moving fix has probe ID 2).

```python
import json, math, sqlite3, xml.etree.ElementTree as ET

def xy(lat, lon):
    return lon * 111320 * math.cos(math.radians(36.23)), lat * 111320

route = [xy(float(w.get("lat")), float(w.get("lon")))
         for w in ET.parse("fixtures/haden-rd.gpx").getroot() if w.tag.endswith("}wpt")]
stations = [0.0]
for a, b in zip(route, route[1:]):
    stations.append(stations[-1] + math.dist(a, b))

def station(p):
    candidates = []
    for i, (a, b) in enumerate(zip(route, route[1:])):
        dx, dy = b[0] - a[0], b[1] - a[1]
        t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / (dx*dx + dy*dy)))
        candidates.append((math.dist(p, (a[0] + t*dx, a[1] + t*dy)),
                           stations[i] + t * (stations[i+1] - stations[i])))
    return min(candidates)[1]

with sqlite3.connect("ios/RydAR/curves.sqlite") as db:
    row = db.execute("SELECT coordinates_json FROM curves WHERE id='007-517-1495'").fetchone()
along = [station(xy(lat, lon)) - stations[25] for lon, lat in json.loads(row[0])]
print(min(along), max(along))  # 130.73 m, 160.35 m
```
