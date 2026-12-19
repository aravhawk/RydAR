# BendAhead fixed ranking fallback

**This is what ships.** The sealed Argoverse 2 evaluation (README.md, `results/sealed_results.md`) found that the model does not beat the fixed rule: 11.9% versus 11.6% of slowdowns caught at the top 10% of bends, an interval of -1.2 to +1.8 points. The order-removed ablation also beat the model. It needs no trained weights, so it carries no dataset license terms.

**Frozen rule:** `radius_plus_length_w2.0`, score = -ln(minimum radius m) + 2 ln(bend length m), on BendAhead's own bend detection (`geometry.detect_bends`, ±10 m curvature window). It was picked on the four train cities (`results/frozen.json`). Implemented in Swift as `FixedBendRanker` (`swift/Sources/BendAheadKit/FixedBendRanker.swift`), with parity against Python checked by `bendahead-bench`. Input on the phone is the road sequence from `road_sequences.py`.

Measured on the sealed cities, the fallback is 1.6 points above random ordering. It is a weak ranker. Use it to order review queues, not as evidence about any single bend.

## What it does

It orders bends for review or prioritization. It does not set, raise, or lower an advisory speed, and it does not suppress, delay, or silence a warning. The warning engine in `ios/RydAR/Screening.swift` is unchanged by it.

## Score

1. Detect bends on the travel-order centerline with `bendahead/geometry.py` (`detect_bends`: same-sign runs with radius at most 150 m, at least 15 degrees of turn, minimum radius at most 100 m).
2. Score each bend with the rule recorded in `frozen.json` under `fixed_rule.name`. `train.py` picked it on the four train cities only, from this family (`bendahead/baselines.py`):

| Rule | Score (higher ranks first) |
|---|---|
| `min_radius` | -ln(minimum radius m) |
| `physics_advisory` | -(RydAR low-end screening speed, V = sqrt(15 R_ft (e + f)), e = -0.02, f = 0.15) |
| `deflection` | ln(turn degrees) |
| `mean_radius` | -ln(mean radius m) |
| `turn_per_length` | turn degrees / bend length m |
| `radius_plus_deflection_w{w}` | -ln(min radius) + w ln(turn degrees), w in 0.25, 0.5, 1, 2 |
| `radius_plus_length_w{w}` | -ln(min radius) + w ln(bend length m), w in 0.25, 0.5, 1, 2 |

3. A bend seen on several passes takes the mean score. Sort descending; break ties by the sha256 of the bend key, so the order never depends on input order.

`min_radius` and `physics_advisory` give the same order, because the screening speed rises with radius. Both stay in the family so the report can name the physics rule directly.

## Where

For the onset distance, the fallback uses `frozen.json` `where_rule.spec`: either the train-city median onset distance or a physics braking distance `(v_ref^2 - v_adv^2) / (2a)` clipped to 0..60 m, with `v_ref` and `a` chosen on train cities. It is reported, not used to move a warning.
