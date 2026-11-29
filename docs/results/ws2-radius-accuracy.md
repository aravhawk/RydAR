# WS2: radius accuracy and advisory-sign validation

Every number below is copied from `ws2-radius-accuracy.json` (and `ws2-guard-tuning.json`) by `tools/tests/render_ws2_report.py`; the command that produced each section is listed at the end. Three estimators are compared: `rmin` (shipped), `fit` (line-arc-line fit, unguarded) and `fit_guarded` (the fit passed through the production guard, section 3).

## 1. Synthetic sensitivity sweep (ground truth known)

Grid: radii [15, 25, 40, 60, 100, 150, 250, 400, 600] m, deflection [30, 60, 90, 150] deg, vertex spacing [5, 10, 20, 40] m, noise sigma [0.0, 0.5, 1.0, 2.0, 3.0] m (iid Gaussian on x and y, seeded), shapes ['arc', 'clothoid'] (clothoid = clothoid-arc-clothoid with 60 m or R/2 spirals), 10 trials per noisy cell, 80 m of tangent each side. 11808 trials, 8893 detected by the old detector (75.3%); all methods are scored on the same detected trials. The old method's detection threshold is raised to max(600 ft, 1.5 R) so wide curves still get an old-method estimate (favours the old method). The guard's 600 ft radius ceiling clips every true radius above 183 m, so over the whole grid the guarded numbers are penalised for curves the app never flags; the production-domain slices (R <= 183 m) are the ones that apply.

Bias is the mean signed relative error of the radius (negative = too small = too slow). Speed columns use the app formula (paved, tread unsure, spoken = floor of the low end, `Screening.swift` lines 28-55 and 220-226).

| Method | n | Bias % | MAE m | MAPE % | p95 abs % | Speed bias mph | Speed MAE mph | Speed p95 mph | Spoken exact % | Within 2 mph % | Spoken too low % |
|---|---|---|---|---|---|---|---|---|---|---|---|
| old: min Menger radius (shipped) | 8893 | -22.7 | 112.6 | 48.1 | 93.6 | -8.68 | 9.96 | 34.0 | 10 | 31 | 70 |
| new: arc-section circle fit | 8893 | +65.9 | 103.2 | 113.0 | 315.7 | -2.17 | 9.18 | 41.0 | 17 | 44 | 43 |
| new: line-arc-line fit (fit) | 8892 | +7.1 | 64.9 | 38.4 | 124.7 | -3.06 | 6.10 | 35.0 | 28 | 62 | 34 |
| new: guarded, production rules (fit_guarded) | 8892 | -16.2 | 105.5 | 44.7 | 94.5 | -7.61 | 9.13 | 34.0 | 16 | 40 | 60 |
| new: guarded, tuned thresholds only | 8892 | -3.4 | 96.5 | 43.0 | 121.7 | -5.88 | 7.99 | 29.0 | 21 | 46 | 47 |

### Slices (rmin / fit / fit_guarded)

| Slice | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| R 50-200 m | 2648 | 35.3 / 19.5 / 25.1 | 68 / 84 / 69 | -33.4 / -0.8 / -18.4 | -4.96 / -0.74 / -2.71 | 5.15 / 2.53 / 3.51 |
| R < 50 m | 3153 | 43.9 / 58.3 / 46.1 | 165 / 238 / 175 | +26.4 / +44.5 / +28.6 | +1.16 / +1.84 / +1.24 | 2.29 / 2.72 / 2.37 |
| R > 200 m | 3092 | 63.4 / 34.3 / 60.1 | 90 / 98 / 90 | -63.4 / -24.2 / -60.1 | -21.90 / -10.05 / -20.84 | 21.90 / 12.60 / 20.84 |
| clothoid-arc-clothoid only | 4394 | 49.3 / 40.5 / 46.2 | 96 / 141 / 98 | -20.9 / +9.6 / -14.5 | -8.59 / -2.98 / -7.54 | 9.97 / 6.25 / 9.19 |
| noise 0 | 236 | 18.7 / 13.8 / 19.2 | 105 / 82 / 105 | +14.5 / +11.4 / +15.1 | +0.71 / +0.71 / +0.78 | 1.07 / 0.91 / 1.14 |
| noise 3 m | 1923 | 60.2 / 62.6 / 58.5 | 94 / 156 / 94 | -44.6 / +2.4 / -41.0 | -14.40 / -7.39 / -13.69 | 15.18 / 11.80 / 14.59 |
| production domain (R <= 600 ft = 183 m) | 5801 | 40.0 / 40.6 / 36.5 | 112 / 167 / 118 | -0.9 / +23.8 / +7.2 | -1.63 / +0.66 / -0.57 | 3.60 / 2.63 / 2.89 |
| production domain, realistic (R 40-183 m, noise<=1 m, spacing<=20 m) | 1850 | 21.9 / 9.6 / 12.4 | 47 / 44 / 45 | -13.8 / +4.6 / +1.3 | -1.96 / +0.55 / +0.22 | 2.72 / 1.06 / 1.24 |
| pure arc only | 4499 | 47.0 / 36.4 / 43.3 | 91 / 108 / 92 | -24.4 / +4.7 / -17.9 | -8.77 / -3.14 / -7.68 | 9.95 / 5.95 / 9.07 |
| realistic (noise<=1 m, spacing<=20 m, R 40-250 m) | 2302 | 25.1 / 9.1 / 15.4 | 54 / 41 / 48 | -18.6 / +3.4 / -4.4 | -3.20 / +0.43 / -0.89 | 3.81 / 1.16 / 2.06 |
| sparse GIS (spacing 40 m, noise<=1 m) | 711 | 54.9 / 61.7 / 53.5 | 106 / 171 / 107 | -9.7 / +22.2 / -7.4 | -6.50 / -3.77 / -6.01 | 8.63 / 7.82 / 8.20 |

### By true radius (m)

| True radius (m) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 100 | 828 | 35.7 / 18.6 / 20.9 | 67 / 79 / 68 | -35.1 / +1.1 / -15.0 | -5.36 / -0.79 / -2.57 | 5.41 / 2.18 / 3.13 |
| 15 | 1040 | 70.8 / 97.4 / 73.2 | 250 / 374 / 253 | +69.2 / +81.2 / +71.6 | +2.93 / +2.56 / +2.98 | 2.96 / 3.38 / 3.01 |
| 150 | 787 | 43.2 / 19.4 / 23.1 | 75 / 87 / 75 | -43.2 / -9.5 / -19.5 | -7.53 / -1.85 / -3.40 | 7.55 / 3.68 / 4.36 |
| 25 | 1054 | 36.1 / 51.4 / 38.9 | 140 / 198 / 151 | +21.2 / +40.7 / +23.9 | +1.15 / +1.90 / +1.24 | 2.04 / 2.61 / 2.13 |
| 250 | 904 | 53.9 / 24.0 / 44.9 | 82 / 95 / 82 | -53.9 / -16.0 / -44.9 | -13.09 / -4.40 / -10.58 | 13.09 / 6.30 / 10.58 |
| 40 | 1059 | 25.2 / 26.6 / 26.8 | 56 / 95 / 59 | -10.5 / +12.3 / -8.9 | -0.56 / +1.08 / -0.48 | 1.89 / 2.18 / 1.98 |
| 400 | 1056 | 63.9 / 35.6 / 62.3 | 89 / 98 / 89 | -63.9 / -27.0 / -62.3 | -21.24 / -10.60 / -20.52 | 21.24 / 12.55 / 20.52 |
| 60 | 1033 | 29.0 / 20.2 / 29.9 | 55 / 79 / 58 | -24.6 / +4.3 / -20.2 | -2.69 / +0.13 / -2.31 | 3.11 / 1.94 / 3.17 |
| 600 | 1132 | 70.6 / 41.4 / 70.3 | 93 / 99 / 93 | -70.6 / -28.3 / -70.3 | -29.56 / -14.05 / -29.33 | 29.56 / 17.69 / 29.33 |

### By noise sigma (m)

| Noise sigma (m) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 0.0 | 236 | 18.7 / 13.8 / 19.2 | 105 / 82 / 105 | +14.5 / +11.4 / +15.1 | +0.71 / +0.71 / +0.78 | 1.07 / 0.91 / 1.14 |
| 0.5 | 2331 | 37.0 / 17.5 / 32.3 | 95 / 87 / 95 | -7.0 / +9.4 / -0.3 | -4.38 / +0.17 / -3.32 | 5.91 / 1.81 / 5.11 |
| 1.0 | 2265 | 46.2 / 31.6 / 41.4 | 98 / 119 / 105 | -16.0 / +8.6 / -6.9 | -7.13 / -1.99 / -5.65 | 8.65 / 4.65 / 7.51 |
| 2.0 | 2138 | 54.8 / 49.4 / 52.4 | 91 / 138 / 91 | -31.2 / +6.9 / -24.6 | -10.90 / -4.26 / -9.85 | 12.05 / 7.76 / 11.19 |
| 3.0 | 1923 | 60.2 / 62.6 / 58.5 | 94 / 156 / 94 | -44.6 / +2.4 / -41.0 | -14.40 / -7.39 / -13.69 | 15.18 / 11.80 / 14.59 |

### By vertex spacing (m)

| Vertex spacing (m) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 10 | 2357 | 45.3 / 30.7 / 41.7 | 91 / 100 / 91 | -24.2 / +5.4 / -17.2 | -8.64 / -2.26 / -7.57 | 9.74 / 5.08 / 8.95 |
| 20 | 2627 | 49.0 / 34.0 / 45.3 | 121 / 109 / 125 | -15.5 / +7.9 / -8.3 | -7.57 / -1.86 / -6.42 | 9.20 / 4.72 / 8.32 |
| 40 | 1730 | 57.5 / 63.3 / 55.1 | 99 / 167 / 99 | -24.3 / +8.8 / -19.7 | -9.83 / -6.58 / -8.81 | 11.43 / 10.15 / 10.54 |
| 5 | 2179 | 42.8 / 32.2 / 39.0 | 92 / 100 / 93 | -28.3 / +6.7 / -21.9 | -9.16 / -2.59 / -8.15 | 9.95 / 5.65 / 9.18 |

### By deflection (deg)

| Deflection (deg) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 150 | 2729 | 40.6 / 18.3 / 34.8 | 85 / 92 / 85 | -39.2 / -6.8 / -33.1 | -9.47 / -3.44 / -8.31 | 9.58 / 4.78 / 8.47 |
| 30 | 1378 | 71.6 / 85.3 / 76.5 | 226 / 293 / 246 | +5.2 / +45.9 / +15.0 | -8.69 / -2.47 / -7.70 | 12.39 / 9.87 / 12.26 |
| 60 | 2270 | 49.4 / 46.0 / 45.7 | 100 / 157 / 100 | -13.8 / +8.1 / -7.9 | -7.79 / -3.24 / -6.75 | 9.59 / 6.64 / 8.79 |
| 90 | 2516 | 42.2 / 27.7 / 37.3 | 88 / 99 / 88 | -28.0 / +0.2 / -22.6 | -8.62 / -2.82 / -7.59 | 9.39 / 4.98 / 8.43 |

### By shape

| Shape | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| arc | 4499 | 47.0 / 36.4 / 43.3 | 91 / 108 / 92 | -24.4 / +4.7 / -17.9 | -8.77 / -3.14 / -7.68 | 9.95 / 5.95 / 9.07 |
| clothoid | 4394 | 49.3 / 40.5 / 46.2 | 96 / 141 / 98 | -20.9 / +9.6 / -14.5 | -8.59 / -2.98 / -7.54 | 9.97 / 6.25 / 9.19 |

## 2. Outlier robustness (unguarded fit)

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

## 3. The guarded estimator

`fit_guarded` takes the line-arc-line fit and the shipped rmin radius for the same stretch and returns the fit unless a guard trips. Production rules (added by decision, direction explained): (a) if the shipped rmin radius or the fitted radius is under 50 m, keep rmin, because in the sweep the fit is worse than rmin below 50 m; (b) if the fit is more than 2.5 times rmin, treat it as an outlier jump and keep rmin rather than clamping. Both fall back to the lower-radius, lower-speed side, so the rules can only cancel a raise, never add one. Tuned rules: fall back to rmin when the fit is degenerate, its RMS residual is too high, or it has too few vertices; clamp the radius to [ratio_lo, ratio_hi] times rmin; never exceed 600 ft (the builder's detection limit, at most about 34 mph spoken on paved road).

The tuned thresholds were chosen by grid search (3600 combinations) on a separate seeded split (2437 detected trials; radii [20, 35, 50, 80, 120, 200, 300, 500], deflections [45, 75, 120], spacings [7, 15, 30], noise [0.0, 0.7, 1.5, 2.5]), none of whose values appear in the reported grid in section 1. Objective: mean absolute spoken-speed error. Chosen: max_radius_m = 182.88, max_rms_m = 3, min_fit_radius_m = 0, min_points = 4, min_rmin_m = 0, min_sweep_deg = 0, outlier_ratio = inf, ratio_hi = 3, ratio_lo = 1. On the tuning split itself the speed MAE is rmin 7.84, fit 3.99, tuned guard 5.44 mph (in-sample, not the results). `fit_guarded` is the tuned thresholds plus the two production rules (ratio_hi lowered to 2.5, small-radius floor 50 m); `fit_guarded_tuned` is the tuned thresholds alone, evaluated alongside. The 50 m and 2.5x values were set by decision, not tuned.

The tuned ratio_lo = 1.0 makes the guard one-sided: relative to the shipped rmin it can raise a spoken speed but never lower it. That follows from rmin being biased low on the synthetic sweep. Raising speeds is the less conservative direction, so it is a decision for a human, not a given.

## 4. Real data: curves in `ios/RydAR/curves.sqlite`

No ground truth exists for these curves, so this shows how much the estimators disagree with the shipped radius and how often the spoken speed changes, not which is right. The database stores only the detected stretch (below 600 ft), resampled every 5 m and rounded to about 1 m, so the fit sees no tangent lead-in here; building with `--radius-method fit_guarded` gives it 60 m of line each side.

### Unguarded vs guarded, all curves

All 168357 curves, 168345 with a usable result. Speed columns are changes versus the shipped spoken speed.

| Estimator | n | radius ratio median (p05-p95) | ratio min / max | spoken speed changed | raised / lowered | mean change mph | max raise / max drop mph | changed by >=5 / >=10 mph | max spoken speed new vs old |
|---|---|---|---|---|---|---|---|---|---|
| fit (unguarded) | 165111 | 0.97 (0.50-1.42) | 0.01 / 159.22 | 74.2% (74.2% weighted) | 50004 / 72528 | -0.31 | +113 / -22 | 11360 / 1159 | 138 vs 34 |
| fit_guarded (production) | 168345 | 1.00 (1.00-1.29) | 1.00 / 2.50 | 20.5% (20.5% weighted) | 34499 / 0 | +0.43 | +12 / +0 | 2274 / 28 | 34 vs 34 |
| fit_guarded_tuned | 168345 | 1.00 (1.00-1.40) | 1.00 / 3.00 | 29.7% (29.7% weighted) | 49934 / 0 | +0.62 | +14 / +0 | 3792 / 124 | 34 vs 34 |

Why the production guard stepped in (count of curves): fallback_small_radius 78623, fit 44037, clamped_lo 30933, fallback_small_fit_radius 10276, fallback_degenerate 3234, capped_max_radius 1042, fallback_outlier_jump 197, fallback_residual 3.

### Unguarded vs guarded, stratified sample

Sample: stratified by decile of shipped radius_ft, 2000 per decile, seed 7; 20000 curves drawn from 168357, 19998 with a usable result (the full-database run above covers every curve; the sample is a cross-check, and its unguarded row can be compared with the full run). Speed columns are changes versus the shipped spoken speed.

| Estimator | n | radius ratio median (p05-p95) | ratio min / max | spoken speed changed | raised / lowered | mean change mph | max raise / max drop mph | changed by >=5 / >=10 mph | max spoken speed new vs old |
|---|---|---|---|---|---|---|---|---|---|
| fit (unguarded) | 19631 | 0.97 (0.50-1.41) | 0.01 / 39.55 | 73.9% (73.9% weighted) | 5954 / 8547 | -0.30 | +103 / -21 | 1323 / 128 | 133 vs 33 |
| fit_guarded (production) | 19998 | 1.00 (1.00-1.29) | 1.00 / 2.48 | 20.6% (20.6% weighted) | 4110 / 0 | +0.43 | +10 / +0 | 259 / 4 | 34 vs 33 |
| fit_guarded_tuned | 19998 | 1.00 (1.00-1.40) | 1.00 / 3.00 | 29.7% (29.7% weighted) | 5945 / 0 | +0.62 | +14 / +0 | 430 / 22 | 34 vs 33 |

Why the guard stepped in (fit_guarded, count of curves): fallback_small_radius 9373, fit 5287, clamped_lo 3632, fallback_small_fit_radius 1191, fallback_degenerate 367, capped_max_radius 119, fallback_outlier_jump 29.

## 5. Real posted advisory speeds (New Zealand, from Kaggle)

Ground truth: the NZTA Crash Analysis System, field `advisorySpeed` (km/h), the advisory posted where each crash happened, with the crash location. Dataset `maryamrahmani/crash-analysis-system-cas-data-new-zealand` on Kaggle, licence CC BY 4.0 (file `Crash_Analysis_System_(CAS)_data_may_2026.csv`, not committed). Geometry: OpenStreetMap (ODbL). 27705 open-road non-intersection crash rows carry an advisory speed; 19114 distinct sites after merging crashes within 150 m on the same road and advisory; 800 sampled (seed 11); 641 evaluated; dropped: no_curve_stretch_near_crash 133, no_osm_way 5, road_too_short 21. Per-site results are in `ws2-nz-cas-sites.csv`. Posted km/h was converted to mph; RydAR's speed is the app's spoken speed for each radius. The curve is the stretch (builder detector, 1700 ft threshold) nearest the crash point on the OSM road; the crash is somewhere along the curve, not at its apex.

### All evaluated sites

| Method | n | mean error mph | median error mph | MAE mph | p95 abs mph | within 5 mph % | within 10 mph % | RydAR below posted % | Pearson r | MAE reduction vs rmin, mph (95% CI) |
|---|---|---|---|---|---|---|---|---|---|---|
| rmin | 641 | -12.2 | -12.6 | 12.8 | 24.5 | 14 | 37 | 94 | 0.65 |  |
| fit | 641 | -8.5 | -9.6 | 11.0 | 23.4 | 21 | 48 | 86 | 0.54 | 1.80 (1.38 to 2.19) |
| fit_guarded | 641 | -10.5 | -11.0 | 11.3 | 22.5 | 18 | 45 | 92 | 0.67 | 1.52 (1.36 to 1.68) |
| fit_guarded_tuned | 641 | -10.3 | -10.7 | 11.2 | 22.5 | 18 | 46 | 91 | 0.66 | 1.65 (1.49 to 1.83) |

### Production domain: shipped radius at most 600 ft

| Method | n | mean error mph | median error mph | MAE mph | p95 abs mph | within 5 mph % | within 10 mph % | RydAR below posted % | Pearson r | MAE reduction vs rmin, mph (95% CI) |
|---|---|---|---|---|---|---|---|---|---|---|
| rmin | 550 | -12.9 | -13.2 | 13.2 | 25.0 | 14 | 35 | 96 | 0.67 |  |
| fit | 550 | -9.6 | -10.2 | 11.4 | 24.6 | 19 | 45 | 89 | 0.52 | 1.78 (1.36 to 2.20) |
| fit_guarded | 550 | -10.9 | -11.2 | 11.4 | 23.7 | 18 | 44 | 94 | 0.68 | 1.77 (1.59 to 1.95) |
| fit_guarded_tuned | 550 | -10.7 | -11.0 | 11.3 | 23.7 | 18 | 45 | 93 | 0.66 | 1.93 (1.75 to 2.12) |

Guard reasons on these sites: capped_max_radius 173, clamped_lo 12, fallback_degenerate 15, fallback_outlier_jump 18, fallback_residual 4, fallback_small_fit_radius 11, fallback_small_radius 93, fit 315 (capped_max_radius is common because many NZ highway curves are wider than 600 ft, outside what the app flags).

## 6. Public posted advisory speeds (OpenStreetMap, Arkansas)

Source: OpenStreetMap contributors, ODbL. Nodes tagged `maxspeed:advisory`. Volunteer-mapped, not field-verified, mixed sign types (curve, ramp, intersection), distance-only matching, and the database only holds curves under 600 ft radius. The matched counts are small; read these as indicative, not as validation. Real Arkansas validation awaits field photos (see `tools/advisory_validation/README.md`).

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

* Synthetic, production domain with realistic geometry (R 40-183 m, noise up to 1 m, spacing up to 20 m, n=1850): radius MAPE rmin 21.9%, fit 9.6%, fit_guarded 12.4%; spoken-speed bias -1.96 / +0.55 / +0.22 mph; speed MAE 2.72 / 1.06 / 1.24 mph. The shipped rmin is biased low (-13.8% radius).
* The guard costs little where the app operates: over the whole production domain speed MAE is rmin 3.60, fit 2.63, fit_guarded 2.89 mph. Over the full grid it looks worse than the unguarded fit only because of the 600 ft ceiling (section 1 note).
* The regimes where the fit is weak remain weak after guarding. R < 50 m: MAPE rmin 43.9%, fit 58.3%, guarded 46.1%. 40 m vertex spacing: 54.9% / 61.7% / 53.5%. 3 m noise: 60.2% / 62.6% / 58.5%. The tuned small-radius floor came out as zero: with the speed-MAE objective the search did not choose to fall back to rmin for small radii, even though MAPE is worse there.
* The plateau-only stage is not usable alone (MAPE 113.0%); it initialises the line-arc-line fit. RANSAC trimming made no difference in the outlier experiment, so no claim is made for it.
* On 20000 stratified real curves the unguarded fit changes 74% of spoken speeds with a largest raise of +103 mph; fit_guarded changes 21% (all in one direction: 4110 raised, 0 lowered), largest raise +10 mph, radius ratio never above 2.48, highest spoken speed 34 mph (shipped 33); the tuned-only variant's largest raise is +14 mph.
* On the full database (168357 curves, 168345 usable) the unguarded fit changes 74% of spoken speeds (raised 50004, lowered 72528, largest raise +113 mph, highest spoken speed 138 mph against 34 shipped). fit_guarded changes 34499 (20.5%): 34499 raised, 0 lowered, largest raise +12 mph, 2274 by 5 mph or more, radius ratio to rmin at most 2.499, highest spoken speed 34 mph (shipped 34). The tuned-only variant changes 29.7% with a largest raise of +14 mph.
* Against real posted advisories (NZ, 641 sites) every method sits well below the sign: mean error rmin -12.2, fit -8.5, fit_guarded -10.5 mph. The fit methods are closer than rmin (MAE 12.8 to 11.0 / 11.3; paired reduction for fit_guarded 1.52 mph, 95% CI 1.36 to 1.68), but a large offset remains for every method. RydAR's formula (adverse superelevation e = -0.02, wet-pavement friction 0.15) is deliberately conservative relative to ball-bank advisory speeds, which probably explains much of it; this check cannot separate formula conservatism from radius error.
* The builder default is unchanged (rmin). `--radius-method fit_guarded` is available for evaluation; because the guard only raises speeds, a human should decide whether that direction is acceptable before any shipped data uses it.
* No Arkansas field validation exists yet; the OSM Arkansas nodes match too few curves, and the NZ result is a different country, road authority and geometry source (OSM rather than state GIS).
* Kaggle datasets searched, and why only one was used: see `ws2-kaggle-search.md`.

## Reproduce

* nz_cas_validation: `python3 tools/advisory_validation/nz_cas_validation.py CAS.csv --sites 800 --seed 11 --write-results` (took 0 s)
* osm_validation: `python3 tools/tests/osm_validation_results.py  (equivalent to validate.py tools/advisory_validation/data/osm_arkansas_advisory.csv --max-dist {30,60,100} [--only-notes 'W1-[1-5]'])` (took 0 s)
* outliers: `python3 tools/tests/sensitivity_eval.py` (took 423 s)
* real_data_full: `python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite --full` (took 2111 s)
* real_data_stratified: `python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite --stratified 20000 --seed 7` (took 467 s)
* sensitivity: `python3 tools/tests/sensitivity_eval.py` (took 423 s)
* guard_tuning: `python3 tools/tests/guard_tuning.py` (writes ws2-guard-tuning.json)

Environment: python3 with numpy, pytest, Pillow, pandas, pyproj, shapely, geopandas (builder import). Tests: `python3 -m pytest tools/tests -q`.
