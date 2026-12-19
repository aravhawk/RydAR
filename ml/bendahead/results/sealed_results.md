# BendAhead sealed evaluation

Frozen run `14b4dd0c800a`, fixed rule `radius_plus_length_w2.0`, where rule `constant`.

Reviewing the top 10% of sealed-city bends by model rank catches 11.9% of observed slowdowns, versus 11.6% for the best fixed rule (+0.3 percentage points, 95% bootstrap interval -1.2 to +1.8). The target was +10 points; it was not met.
The model does not separate from the fixed rule (interval includes 0). Ship the fixed ranking fallback (FALLBACK_SPEC.md).
Order did not help on the sealed cities: the order-free ablation catches 13.6% (model minus ablation -3.1 to -0.3 points). The Slowdown Horizon thesis is not supported by this test.

## Whether: catch of observed slowdowns at the top 10% of bends

| City | Bends | Passes | Slowdown passes | Model | Fixed rule | Ablation (no order) | Model - fixed, 95% CI (pp) | Model - ablation, 95% CI (pp) |
|---|---:|---:|---:|---:|---:|---:|---|---|
| pittsburgh | 5834 | 12362 | 3169 | 11.8% | 11.5% | 12.9% | -1.8 to +2.1 | -3.3 to +0.7 |
| washington-dc | 3130 | 6050 | 1605 | 11.8% | 12.1% | 14.6% | -2.6 to +2.4 | -4.7 to -0.5 |
| pooled (both sealed cities) | 8964 | 18412 | 4774 | 11.9% | 11.6% | 13.6% | -1.2 to +1.8 | -3.1 to -0.3 |

## Whether: pass-level ranking

| City | AUROC model | AUROC fixed | AUROC ablation | AP model | AP fixed | AP ablation | Brier model | Brier ablation |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| pittsburgh | 0.584 | 0.558 | 0.583 | 0.320 | 0.291 | 0.305 | 0.194 | 0.195 |
| washington-dc | 0.560 | 0.530 | 0.568 | 0.314 | 0.283 | 0.333 | 0.203 | 0.195 |
| pooled (both sealed cities) | 0.577 | 0.550 | 0.576 | 0.318 | 0.287 | 0.311 | 0.197 | 0.195 |

## Where: onset distance error on slowdown passes (meters before entry, lower is better)

| City | MAE model | MAE fixed | MAE ablation | Model - fixed, 95% CI | Model - ablation, 95% CI |
|---|---:|---:|---:|---|---|
| pittsburgh | 9.3 | 9.4 | 9.5 | -0.2 to -0.1 | -0.3 to -0.1 |
| washington-dc | 9.8 | 10.0 | 10.1 | -0.2 to -0.1 | -0.4 to -0.2 |
| pooled (both sealed cities) | 9.5 | 9.6 | 9.7 | -0.2 to -0.1 | -0.3 to -0.2 |

## Per-seed catch (model, ablation)

- pittsburgh: model 12.2, 12.6, 11.7; ablation 12.9, 13.1, 13.1
- washington-dc: model 12.4, 11.8, 12.4; ablation 14.5, 13.1, 14.6
- pooled (both sealed cities): model 12.2, 12.4, 11.9; ablation 13.4, 13.1, 13.3

The model ranks bends only. It does not set an advisory speed and does not suppress, delay, or silence a warning.
