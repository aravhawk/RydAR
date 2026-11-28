# WS2: radius accuracy and advisory-sign validation

Every number below is copied from `ws2-radius-accuracy.json` by `tools/tests/render_ws2_report.py`; the command that produced each section is listed at the end.

## 1. Synthetic sensitivity sweep (ground truth known)

Grid: radii [15, 25, 40, 60, 100, 150, 250, 400, 600] m, deflection [30, 60, 90, 150] deg, vertex spacing [5, 10, 20, 40] m, noise sigma [0.0, 0.5, 1.0, 2.0, 3.0] m (iid Gaussian on x and y, seeded), shapes ['arc', 'clothoid'] (clothoid = clothoid-arc-clothoid with 60 m or R/2 spirals), 10 trials per noisy cell, 80 m of tangent each side. 11808 trials, 8893 detected by the old detector (75.3%); all methods are scored on the same detected trials. The old method's detection threshold is raised to max(600 ft, 1.5 R) so wide curves still get an old-method estimate (favours the old method).

Bias is the mean signed relative error of the radius (negative = too small = too slow). Speed columns use the app formula (paved, tread unsure, spoken = floor of the low end, `Screening.swift` lines 28-55 and 220-226).

| Method | n | Bias % | MAE m | MAPE % | p95 abs % | Speed bias mph | Speed MAE mph | Speed p95 mph | Spoken exact % | Within 2 mph % | Spoken too low % |
|---|---|---|---|---|---|---|---|---|---|---|---|
| old: min Menger radius (shipped) | 8893 | -22.7 | 112.6 | 48.1 | 93.6 | -8.68 | 9.96 | 34.0 | 10 | 31 | 70 |
| new: arc-section circle fit | 8893 | +65.9 | 103.2 | 113.0 | 315.7 | -2.17 | 9.18 | 41.0 | 17 | 44 | 43 |
| new: line-arc-line fit (default) | 8892 | +7.1 | 64.9 | 38.4 | 124.7 | -3.06 | 6.10 | 35.0 | 28 | 62 | 34 |

### Slices

| Slice | n | rmin bias % | lal bias % | rmin MAPE % | lal MAPE % | rmin speed bias mph | lal speed bias mph | rmin speed MAE mph | lal speed MAE mph |
|---|---|---|---|---|---|---|---|---|---|
| R 50-200 m | 2648 | -33.4 | -0.8 | 35.3 | 19.5 | -4.96 | -0.74 | 5.15 | 2.53 |
| R < 50 m | 3153 | +26.4 | +44.5 | 43.9 | 58.3 | +1.16 | +1.84 | 2.29 | 2.72 |
| R > 200 m | 3092 | -63.4 | -24.2 | 63.4 | 34.3 | -21.90 | -10.05 | 21.90 | 12.60 |
| clothoid-arc-clothoid only | 4394 | -20.9 | +9.6 | 49.3 | 40.5 | -8.59 | -2.98 | 9.97 | 6.25 |
| noise 0 | 236 | +14.5 | +11.4 | 18.7 | 13.8 | +0.71 | +0.71 | 1.07 | 0.91 |
| noise 3 m | 1923 | -44.6 | +2.4 | 60.2 | 62.6 | -14.40 | -7.39 | 15.18 | 11.80 |
| pure arc only | 4499 | -24.4 | +4.7 | 47.0 | 36.4 | -8.77 | -3.14 | 9.95 | 5.95 |
| realistic (noise<=1 m, spacing<=20 m, R 40-250 m) | 2302 | -18.6 | +3.4 | 25.1 | 9.1 | -3.20 | +0.43 | 3.81 | 1.16 |
| sparse GIS (spacing 40 m, noise<=1 m) | 711 | -9.7 | +22.2 | 54.9 | 61.7 | -6.50 | -3.77 | 8.63 | 7.82 |

### By true radius (m)

| True radius (m) | n | rmin bias % | lal bias % | rmin MAPE % | lal MAPE % | rmin speed bias mph | lal speed bias mph | rmin speed MAE mph | lal speed MAE mph |
|---|---|---|---|---|---|---|---|---|---|
| 100 | 828 | -35.1 | +1.1 | 35.7 | 18.6 | -5.36 | -0.79 | 5.41 | 2.18 |
| 15 | 1040 | +69.2 | +81.2 | 70.8 | 97.4 | +2.93 | +2.56 | 2.96 | 3.38 |
| 150 | 787 | -43.2 | -9.5 | 43.2 | 19.4 | -7.53 | -1.85 | 7.55 | 3.68 |
| 25 | 1054 | +21.2 | +40.7 | 36.1 | 51.4 | +1.15 | +1.90 | 2.04 | 2.61 |
| 250 | 904 | -53.9 | -16.0 | 53.9 | 24.0 | -13.09 | -4.40 | 13.09 | 6.30 |
| 40 | 1059 | -10.5 | +12.3 | 25.2 | 26.6 | -0.56 | +1.08 | 1.89 | 2.18 |
| 400 | 1056 | -63.9 | -27.0 | 63.9 | 35.6 | -21.24 | -10.60 | 21.24 | 12.55 |
| 60 | 1033 | -24.6 | +4.3 | 29.0 | 20.2 | -2.69 | +0.13 | 3.11 | 1.94 |
| 600 | 1132 | -70.6 | -28.3 | 70.6 | 41.4 | -29.56 | -14.05 | 29.56 | 17.69 |

### By noise sigma (m)

| Noise sigma (m) | n | rmin bias % | lal bias % | rmin MAPE % | lal MAPE % | rmin speed bias mph | lal speed bias mph | rmin speed MAE mph | lal speed MAE mph |
|---|---|---|---|---|---|---|---|---|---|
| 0.0 | 236 | +14.5 | +11.4 | 18.7 | 13.8 | +0.71 | +0.71 | 1.07 | 0.91 |
| 0.5 | 2331 | -7.0 | +9.4 | 37.0 | 17.5 | -4.38 | +0.17 | 5.91 | 1.81 |
| 1.0 | 2265 | -16.0 | +8.6 | 46.2 | 31.6 | -7.13 | -1.99 | 8.65 | 4.65 |
| 2.0 | 2138 | -31.2 | +6.9 | 54.8 | 49.4 | -10.90 | -4.26 | 12.05 | 7.76 |
| 3.0 | 1923 | -44.6 | +2.4 | 60.2 | 62.6 | -14.40 | -7.39 | 15.18 | 11.80 |

### By vertex spacing (m)

| Vertex spacing (m) | n | rmin bias % | lal bias % | rmin MAPE % | lal MAPE % | rmin speed bias mph | lal speed bias mph | rmin speed MAE mph | lal speed MAE mph |
|---|---|---|---|---|---|---|---|---|---|
| 10 | 2357 | -24.2 | +5.4 | 45.3 | 30.7 | -8.64 | -2.26 | 9.74 | 5.08 |
| 20 | 2627 | -15.5 | +7.9 | 49.0 | 34.0 | -7.57 | -1.86 | 9.20 | 4.72 |
| 40 | 1730 | -24.3 | +8.8 | 57.5 | 63.3 | -9.83 | -6.58 | 11.43 | 10.15 |
| 5 | 2179 | -28.3 | +6.7 | 42.8 | 32.2 | -9.16 | -2.59 | 9.95 | 5.65 |

### By deflection (deg)

| Deflection (deg) | n | rmin bias % | lal bias % | rmin MAPE % | lal MAPE % | rmin speed bias mph | lal speed bias mph | rmin speed MAE mph | lal speed MAE mph |
|---|---|---|---|---|---|---|---|---|---|
| 150 | 2729 | -39.2 | -6.8 | 40.6 | 18.3 | -9.47 | -3.44 | 9.58 | 4.78 |
| 30 | 1378 | +5.2 | +45.9 | 71.6 | 85.3 | -8.69 | -2.47 | 12.39 | 9.87 |
| 60 | 2270 | -13.8 | +8.1 | 49.4 | 46.0 | -7.79 | -3.24 | 9.59 | 6.64 |
| 90 | 2516 | -28.0 | +0.2 | 42.2 | 27.7 | -8.62 | -2.82 | 9.39 | 4.98 |

### By shape

| Shape | n | rmin bias % | lal bias % | rmin MAPE % | lal MAPE % | rmin speed bias mph | lal speed bias mph | rmin speed MAE mph | lal speed MAE mph |
|---|---|---|---|---|---|---|---|---|---|
| arc | 4499 | -24.4 | +4.7 | 47.0 | 36.4 | -8.77 | -3.14 | 9.95 | 5.95 |
| clothoid | 4394 | -20.9 | +9.6 | 49.3 | 40.5 | -8.59 | -2.98 | 9.97 | 6.25 |

## 2. Outlier robustness

Arc of 90 deg, 10 m vertex spacing, 1 m noise, two vertices pushed 25 m sideways. MAPE of radius and mean speed error (mph).

| True R m | method | n | MAPE % | bias % | speed bias mph | speed MAE mph |
|---|---|---|---|---|---|---|
| 150 | lal | 27 | 28.4 | -13.6 | -3.26 | 5.41 |
| 150 | plateau | 27 | 76.4 | +5.7 | -3.74 | 11.89 |
| 150 | plateau+ransac | 27 | 76.4 | +5.7 | -3.74 | 11.89 |
| 150 | rmin | 27 | 63.2 | -63.2 | -12.89 | 12.89 |
| 300 | lal | 28 | 41.3 | -28.4 | -10.07 | 12.57 |
| 300 | plateau | 28 | 97.3 | +22.5 | -7.39 | 18.89 |
| 300 | plateau+ransac | 28 | 97.3 | +22.5 | -7.39 | 18.89 |
| 300 | rmin | 28 | 73.2 | -73.2 | -22.93 | 22.93 |
| 60 | lal | 19 | 39.2 | -35.1 | -4.68 | 5.11 |
| 60 | plateau | 19 | 205.5 | +127.8 | +3.00 | 13.63 |
| 60 | plateau+ransac | 19 | 205.5 | +127.8 | +3.00 | 13.63 |
| 60 | rmin | 19 | 67.2 | -67.2 | -8.42 | 8.42 |

## 3. Real data: every curve in `ios/RydAR/curves.sqlite`

No ground truth exists for these curves, so this shows how much the two methods disagree and how often the spoken speed changes, not which one is right. The database stores only the detected stretch (below 600 ft), resampled every 5 m and rounded to about 1 m, so the fit sees no tangent lead-in here; building with `--radius-method fit` gives it 60 m of line each side.

Curves in database: 168357. Evaluated: 168357. Fit usable: 165113 (failed or degenerate: 3244).

| Statistic | Value |
|---|---|
| radius ratio fit/old, p05 / p25 / median / p75 / p95 | 0.50 / 0.81 / 0.97 / 1.09 / 1.42 |
| radius difference (ft), median / mean / p05 / p95 | -4.8 / +0.2 / -80.8 / +93.2 |
| fit radius larger than old | 42.6% |
| fit at least 10% larger / at least 10% smaller | 23.8% / 37.7% |
| spoken speed changes | 122534 of 165113 (74.2%): 50006 raised, 72528 lowered |
| spoken speed change mph, mean / median / p05 / p95 / max raise / max drop | -0.31 / +0 / -4 / +3 / +146 / -22 |
| spoken speed changes by 5 mph or more | 11362 |
| median spoken speed old / new (mph) | 15 / 14 |

Radius ratio histogram (fit / old):

| ratio | curves |
|---|---|
| 0.0-0.7 | 23825 |
| 0.7-0.9 | 38497 |
| 0.9-1.0 | 32496 |
| 1.0-1.1 | 30971 |
| 1.1-1.3 | 25613 |
| 1.3-1.6 | 9282 |
| 1.6-2.5 | 3755 |
| 2.5-1000000000.0 | 674 |

| Surface | n | spoken speed changed % | median ratio |
|---|---|---|---|
| paved | 54379 | 77.2 | 0.98 |
| unpaved | 110734 | 72.7 | 0.96 |

## 4. Public posted advisory speeds (OpenStreetMap, Arkansas)

Source: OpenStreetMap contributors, ODbL. Nodes tagged `maxspeed:advisory`. Volunteer-mapped, not field-verified, mixed sign types (curve, ramp, intersection), distance-only matching, and the database only holds curves under 600 ft radius. The matched counts are small; read these as indicative, not as validation. Real validation awaits field photos (see `tools/advisory_validation/README.md`).

| Subset @ max distance | signs | matched | ambiguous | no curve | method | exact % | within 5 mph % | within 10 mph % | mean error mph | median error mph | mean abs error mph |
|---|---|---|---|---|---|---|---|---|---|---|---|
| all_osm_advisory_nodes @ 100 m | 137 | 27 | 4 | 106 | old (n=27) | 4 | 26 | 37 | -11.8 | -11.0 | 14.2 |
| all_osm_advisory_nodes @ 100 m | 137 | 27 | 4 | 106 | new (n=26) | 0 | 23 | 46 | -11.7 | -9.5 | 14.4 |
| all_osm_advisory_nodes @ 30 m | 137 | 9 | 0 | 128 | old (n=9) | 0 | 22 | 44 | -7.4 | -9.0 | 10.6 |
| all_osm_advisory_nodes @ 30 m | 137 | 9 | 0 | 128 | new (n=9) | 0 | 22 | 67 | -6.8 | -7.0 | 10.3 |
| all_osm_advisory_nodes @ 60 m | 137 | 15 | 1 | 121 | old (n=15) | 7 | 33 | 53 | -7.7 | -9.0 | 9.6 |
| all_osm_advisory_nodes @ 60 m | 137 | 15 | 1 | 121 | new (n=14) | 0 | 29 | 71 | -7.1 | -7.0 | 9.7 |
| curve_warning_signs_only (traffic_sign has W1-1..W1-5) @ 100 m | 34 | 5 | 0 | 29 | old (n=5) | 0 | 40 | 60 | +0.4 | +1.0 | 8.0 |
| curve_warning_signs_only (traffic_sign has W1-1..W1-5) @ 100 m | 34 | 5 | 0 | 29 | new (n=5) | 0 | 40 | 60 | +0.2 | +1.0 | 8.2 |
| curve_warning_signs_only (traffic_sign has W1-1..W1-5) @ 30 m | 34 | 2 | 0 | 32 | old (n=2) | 0 | 50 | 100 | -1.5 | -1.5 | 4.5 |
| curve_warning_signs_only (traffic_sign has W1-1..W1-5) @ 30 m | 34 | 2 | 0 | 32 | new (n=2) | 0 | 50 | 100 | -2.0 | -2.0 | 5.0 |
| curve_warning_signs_only (traffic_sign has W1-1..W1-5) @ 60 m | 34 | 2 | 0 | 32 | old (n=2) | 0 | 50 | 100 | -1.5 | -1.5 | 4.5 |
| curve_warning_signs_only (traffic_sign has W1-1..W1-5) @ 60 m | 34 | 2 | 0 | 32 | new (n=2) | 0 | 50 | 100 | -2.0 | -2.0 | 5.0 |

## Findings and limits

* In the realistic slice (noise up to 1 m, vertex spacing up to 20 m, radius 40-250 m) the line-arc-line fit cuts radius MAPE from 25.1% to 9.1% and moves the mean spoken-speed error from -3.20 mph to +0.43 mph. The shipped rmin is biased low (-18.6% radius), which is the too-slow bias the task suspected.
* It does not help everywhere. For R below 50 m the fit is worse than rmin (MAPE 58.3% vs 43.9%), for 40 m vertex spacing it is slightly worse (61.7% vs 54.9%), and at 3 m noise the two are about equal on MAPE (62.6% vs 60.2%) although the fit is much less biased (+2.4% vs -44.6%). These regimes are probably data-limited (vertices farther apart than the radius, noise comparable to the arc sagitta); this was not separately proven.
* The plateau-only stage (curvature profile, trapezoid segmentation, circle fit on the plateau) is not usable on its own: MAPE 113.0%, positive bias +65.9%. It is kept as the starting point for the line-arc-line fit. The RANSAC trimming option made no difference in the outlier experiment (rows identical), so no claim is made for it; Huber weighting and spike removal are what is active.
* The fit is still imperfect with gross outliers: in the outlier experiment it is better than rmin but not accurate (MAPE 28% at R 150 m vs 63%).
* The builder default is unchanged (rmin). Do not switch it on without a guard: on the 168357 database curves the fit changes 74% of spoken speeds (mean -0.31 mph, 72528 lowered, 50006 raised), 674 curves get a radius more than 2.5 times larger, and the largest single raise is +146 mph. Real-data disagreement has no ground truth, so it cannot say the fit is more right.
* No real field validation exists yet. The public OpenStreetMap advisory nodes match too few curves for any conclusion; the field-photo workflow in tools/advisory_validation/README.md is how to get one.

## Reproduce

* osm_validation: `python3 tools/tests/osm_validation_results.py  (equivalent to validate.py tools/advisory_validation/data/osm_arkansas_advisory.csv --max-dist {30,60,100} [--only-notes 'W1-[1-5]'])` (took 0 s)
* outliers: `python3 tools/tests/sensitivity_eval.py` (took 697 s)
* real_data: `python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite` (took 1783 s)
* sensitivity: `python3 tools/tests/sensitivity_eval.py` (took 697 s)

Environment: python3 with numpy, scipy not needed, pytest, Pillow, geopandas (builder import). Tests: `python3 -m pytest tools/tests -q`.
