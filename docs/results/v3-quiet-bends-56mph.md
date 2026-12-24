# Why v2 stays quiet on two bends at a constant 56 mph

Report only. Nothing in the engine was changed. These are Linux replays through the production `TripEngine` (2.0.1 build 9 logic, unchanged on this branch) against the shipped store composition. They are not road or simulator results.

## Answer

**Intended gating, not a coding bug.** Each gate does what its code and comments say. Together they leave a known kind of coverage gap: a bend hidden behind the bend before it, approached faster than about 51 to 54 mph, gets no cue of its own.

At these two sites the gap needs a speed that the preceding bend cannot physically carry: about 1 g of lateral acceleration or more. When the same routes are driven at the fastest speed the bends allow at 0.8 g or 0.5 g, both bends are cued.

| Bend | Road | Radius, advice | Before it | First confident match | Minimum warning distance at 25 m/s | Quiet from |
|---|---|---|---|---|---|---|
| `44003-19-6339` | Sand Pond Rd, RI | 282 ft, 18 mph | `6338` (178 ft, 14 mph), 54 m earlier | 73 m | 75 m | 23 m/s (51 mph) |
| `11001-18-1128` | Cook Dr SE, DC | 265 ft, 22 mph | `1127` (140 ft, 16 mph), 79 m earlier | 68 m | 75 m | 24 m/s (54 mph) |

## Mechanism

Three gates in `ios/RydAR/TripEngine.swift` (line numbers at `a9086bf`) combine.

1. **The bend is not seen until the car has turned toward it.** A bend gets a nonzero match confidence only if it is "on this road": its sideways offset from the car's heading is at most `max(20 m, 10% of distance)` (`score`, lines 892 to 896). Behind a bend that turns the road, the next bend sits off to the side of the current heading, so its confidence is 0. For `6339` it reads 0.00 at 435, 385, 286, 188, 118 and 95 m. It first reaches 0.9 at 73 m, once the car is through `6338`. `1128` first reaches 0.9 at 68 m.
2. **A bend closer than the minimum warning distance is silenced for the rest of the pass.** The minimum is `max(30 m, 3 s × speed)` (line 700). At 25 m/s that is 75 m. A due bend inside it goes into `silencedThisPass` and is never offered again (lines 702 to 714). The comment calls this deliberate: "Bends too close to give a useful warning … stay silent and are not offered again." So the first fix at which the bend is visible is already too late.
3. **The earlier grouped cue cannot cover it.** `stretch` only admits same-road bends with confidence ≥ 0.9 at the moment of the cue (line 815). When the Sand Pond group cue played at fix 2 ("Curves ahead for the next quarter mile, keep it under 11 mph", covering `6337` and `6338`), `6339` was 385 m away at confidence 0, so it was not a member. Cook's first cue (fix 2, `1127` only) is the same case.

The threshold speed follows from the geometry. The miss starts once `3 s × speed` exceeds the visible distance (about 70 m). Fixes are 23 to 25 m apart at these speeds, so where the first confident fix lands moves the exact threshold. That is why Cook is cued again at 27 m/s and missed at 30 m/s.

### What the driver hears instead

In both runs a cue does play shortly before the quiet bend, but it names a different curve:

- **Cook Dr SE, fix 19:** `1128` is 68 m ahead and silenced in the same fix. The loop moves on to `1129` (120 ft, 15 mph, just beyond `1128`) and speaks "Slow to 15 mph for the curve ahead." That is about 2.7 s before `1128`, at a number below `1128`'s own 22 mph.
- **Sand Pond Rd, fix 16:** `6339` is 48 m ahead and already silenced. The engine speaks "Slow to 17 mph for the curve ahead." for `44003-19-7730`, a bend 188 m out that the brief did not list on the route. That is about 2 s before `6339`, at a number below its 18 mph.

Neither cue gives the 3 s minimum lead for the quiet bend, so the recap's "miss" is correct by its own rule. The spoken numbers were still at or below the quiet bend's advice.

## Is it reachable on the road?

The constant-speed replay drives through every bend at 56 mph, ignoring each cue. The preceding bends cannot carry that speed:

| Preceding bend | Radius | Lateral acceleration at 23 m/s | at 24 m/s |
|---|---|---|---|
| `44003-19-6338` | 178 ft (54 m) | 0.99 g | 1.08 g |
| `11001-18-1127` | 140 ft (43 m) | 1.26 g | 1.37 g |

A new `--profile grip` replay drives each route at the fastest speed its bends allow at a set lateral limit. It cruises at 65 mph, brakes at 4 m/s² down to `sqrt(a_lat × R)` for each bend, and speeds up at 2 m/s² after it. It ignores every cue. At 0.8 g and at 0.5 g, both `6339` and `1128` are **cued**.

## The same pattern elsewhere (leads, not findings)

The same replay over 53 routes (the 40 drive-corpus roads plus the fixtures) shows that "visible too late" is the most common of the gates that stop a recap-forecast cue. It is not the only one. Each miss was classified by the first gate that blocked it (`ENGINE_DEBUG_JSON` instrumentation in a scratch copy of the engine, not committed):

| Gate that blocked the cue | Miss events at a constant 22, 36 and 56 mph (76 total) |
|---|---|
| First confident match already inside the minimum warning distance ("visible too late") | 31 |
| Eligible only 1 or 2 fixes before the minimum distance, while the 3-fix streak was still confirming | 25, plus 1 also blocked by junction ambiguity |
| Junction ambiguity (two confident bends on different roads within 30 m of each other) | 7, plus 2 mixed with the rows above and below |
| Above its trigger speed only inside the minimum distance (the stretch's tightest bend changed) | 9 |
| Another bend chosen on the same fix (one cue per fix) | 1, plus 1 also blocked by junction ambiguity |
| Confident, but never above its trigger inside its look-ahead | 1 |

With grip-limited speeds, 47 of 334 forecast cues on 53 routes had no cue at 0.8 g, and 46 at 0.5 g. Some of these are probably brief matching artifacts rather than engine behavior, for example a bend whose first confident match is at 2 to 3 m, which suggests a crossing street. I have not checked them one by one. The project's own coverage standard ([fault-gate-triage.md](fault-gate-triage.md): every clean-covered visit covered before entry, at or below its own advisory, with the minimum lead) would count the real ones as shortfalls. [fault-coverage-misses.md](fault-coverage-misses.md) already classifies one clean-drive case with this shape (`15003-4-505`: zero match confidence, then inside the minimum distance) as a **real defect**.

## Recommendation

- **No change in v3.** v3 must not alter live alerts. The Trip Recap already reports these cases as misses instead of hiding them.
- **Separate engine review (v2.x):** decide whether a same-road bend hidden behind the current one should be admitted to the stretch by road order instead of only by line of sight. The fault-coverage doc's note on `505` warns against weakening the heading checks to do it. Route-order evidence is what the radial matcher lacks. Any change must pass `tools/brief/parity.sh` and the drive-corpus gates, with every difference reported.
- **Triage the 47 grip-limited misses** with the `classify` steps below, to separate real engine gaps from brief matching artifacts.

## Reproduce

```bash
R=tools/replay/build/replay/release/replay
SHIP="--rydu ios/RydAR/us.rydu --arkansas-legacy ios/RydAR/curves.sqlite --arkansas-outline ios/RydAR/ArkansasCounties.json"
for v in 20 22 23 24 25 27 30; do
  $R recap $SHIP --profile constant --speed $v fixtures/system/ri-sand-pond-road.gpx fixtures/system/dc-cook-drive-southeast.gpx | grep -E '6339|1128'
done
$R recap $SHIP --profile grip --lateral-g 0.8 --cruise 65 fixtures/system/ri-sand-pond-road.gpx fixtures/system/dc-cook-drive-southeast.gpx
RECAP_VERBOSE=1 $R recap $SHIP --profile constant --speed 25 fixtures/system/ri-sand-pond-road.gpx
```

The per-gate trace came from a scratch copy of the replay package. The copy adds a print just before the speaking check in `TripMatcher.ingest`, logging each scored bend's distance, look-ahead, confidence, effective speed, the stretch's trigger speed, and its spoken and silenced flags, plus the streak, ambiguity and chosen bend. The print is not committed, because it would sit inside the alert path.
