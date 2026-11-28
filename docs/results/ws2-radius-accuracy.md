# WS2: radius accuracy and advisory-sign validation

Every number below is copied from `ws2-radius-accuracy.json` (and `ws2-guard-tuning.json`) by `tools/tests/render_ws2_report.py`; the command that produced each section is listed at the end. Three estimators are compared: `rmin` (shipped), `fit` (line-arc-line fit, unguarded) and `fit_guarded` (the fit passed through guards, section 3).

## 1. Synthetic sensitivity sweep (ground truth known)

Grid: radii [15, 25, 40, 60, 100, 150, 250, 400, 600] m, deflection [30, 60, 90, 150] deg, vertex spacing [5, 10, 20, 40] m, noise sigma [0.0, 0.5, 1.0, 2.0, 3.0] m (iid Gaussian on x and y, seeded), shapes ['arc', 'clothoid'] (clothoid = clothoid-arc-clothoid with 60 m or R/2 spirals), 10 trials per noisy cell, 80 m of tangent each side. 11808 trials, 8893 detected by the old detector (75.3%); all methods are scored on the same detected trials. The old method's detection threshold is raised to max(600 ft, 1.5 R) so wide curves still get an old-method estimate (favours the old method). The guard's 600 ft radius ceiling clips every true radius above 183 m, so over the whole grid the guarded numbers are penalised for curves the app never flags; the production-domain slices (R <= 183 m) are the ones that apply.

Bias is the mean signed relative error of the radius (negative = too small = too slow). Speed columns use the app formula (paved, tread unsure, spoken = floor of the low end, `Screening.swift` lines 28-55 and 220-226).

| Method | n | Bias % | MAE m | MAPE % | p95 abs % | Speed bias mph | Speed MAE mph | Speed p95 mph | Spoken exact % | Within 2 mph % | Spoken too low % |
|---|---|---|---|---|---|---|---|---|---|---|---|
| old: min Menger radius (shipped) | 8893 | -22.7 | 112.6 | 48.1 | 93.6 | -8.68 | 9.96 | 34.0 | 10 | 31 | 70 |
| new: arc-section circle fit | 8893 | +65.9 | 103.2 | 113.0 | 315.7 | -2.17 | 9.18 | 41.0 | 17 | 44 | 43 |
| new: line-arc-line fit (fit) | 8892 | +7.1 | 64.9 | 38.4 | 124.7 | -3.06 | 6.10 | 35.0 | 28 | 62 | 34 |
| new: guarded fit (fit_guarded) | 8892 | -3.4 | 96.5 | 43.0 | 121.7 | -5.88 | 7.99 | 29.0 | 21 | 46 | 47 |
| new: guarded, ratio cap 1.5 (conservative) | 8892 | -9.6 | 101.9 | 43.5 | 111.9 | -6.81 | 8.60 | 32.0 | 18 | 43 | 54 |

### Slices (rmin / fit / fit_guarded)

| Slice | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| R 50-200 m | 2648 | 35.3 / 19.5 / 15.9 | 68 / 84 / 66 | -33.4 / -0.8 / -5.1 | -4.96 / -0.74 / -0.98 | 5.15 / 2.53 / 2.17 |
| R < 50 m | 3153 | 43.9 / 58.3 / 54.2 | 165 / 238 / 225 | +26.4 / +44.5 / +48.4 | +1.16 / +1.84 / +2.30 | 2.29 / 2.72 / 2.62 |
| R > 200 m | 3092 | 63.4 / 34.3 / 54.8 | 90 / 98 / 88 | -63.4 / -24.2 / -54.8 | -21.90 / -10.05 / -18.44 | 21.90 / 12.60 / 18.44 |
| clothoid-arc-clothoid only | 4394 | 49.3 / 40.5 / 45.0 | 96 / 141 / 140 | -20.9 / +9.6 / -1.1 | -8.59 / -2.98 / -5.83 | 9.97 / 6.25 / 8.11 |
| noise 0 | 236 | 18.7 / 13.8 / 20.0 | 105 / 82 / 119 | +14.5 / +11.4 / +18.5 | +0.71 / +0.71 / +1.01 | 1.07 / 0.91 / 1.14 |
| noise 3 m | 1923 | 60.2 / 62.6 / 53.5 | 94 / 156 / 97 | -44.6 / +2.4 / -23.2 | -14.40 / -7.39 / -10.77 | 15.18 / 11.80 / 12.38 |
| production domain (R <= 600 ft = 183 m) | 5801 | 40.0 / 40.6 / 36.7 | 112 / 167 / 157 | -0.9 / +23.8 / +24.0 | -1.63 / +0.66 / +0.80 | 3.60 / 2.63 / 2.42 |
| production domain, realistic (R 40-183 m, noise<=1 m, spacing<=20 m) | 1850 | 21.9 / 9.6 / 10.0 | 47 / 44 / 45 | -13.8 / +4.6 / +6.0 | -1.96 / +0.55 / +0.67 | 2.72 / 1.06 / 1.09 |
| pure arc only | 4499 | 47.0 / 36.4 / 41.0 | 91 / 108 / 103 | -24.4 / +4.7 / -5.6 | -8.77 / -3.14 / -5.94 | 9.95 / 5.95 / 7.87 |
| realistic (noise<=1 m, spacing<=20 m, R 40-250 m) | 2302 | 25.1 / 9.1 / 13.1 | 54 / 41 / 43 | -18.6 / +3.4 / -0.2 | -3.20 / +0.43 / -0.42 | 3.81 / 1.16 / 1.84 |
| sparse GIS (spacing 40 m, noise<=1 m) | 711 | 54.9 / 61.7 / 60.5 | 106 / 171 / 177 | -9.7 / +22.2 / +21.1 | -6.50 / -3.77 / -4.09 | 8.63 / 7.82 / 7.96 |

### By true radius (m)

| True radius (m) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 100 | 828 | 35.7 / 18.6 / 13.8 | 67 / 79 / 63 | -35.1 / +1.1 / -6.5 | -5.36 / -0.79 / -1.25 | 5.41 / 2.18 / 1.94 |
| 15 | 1040 | 70.8 / 97.4 / 92.9 | 250 / 374 / 311 | +69.2 / +81.2 / +91.9 | +2.93 / +2.56 / +3.56 | 2.96 / 3.38 / 3.57 |
| 150 | 787 | 43.2 / 19.4 / 17.6 | 75 / 87 / 72 | -43.2 / -9.5 / -13.1 | -7.53 / -1.85 / -2.08 | 7.55 / 3.68 / 3.21 |
| 25 | 1054 | 36.1 / 51.4 / 48.4 | 140 / 198 / 183 | +21.2 / +40.7 / +43.8 | +1.15 / +1.90 / +2.25 | 2.04 / 2.61 / 2.49 |
| 250 | 904 | 53.9 / 24.0 / 36.5 | 82 / 95 / 79 | -53.9 / -16.0 / -36.5 | -13.09 / -4.40 / -8.01 | 13.09 / 6.30 / 8.01 |
| 40 | 1059 | 25.2 / 26.6 / 22.0 | 56 / 95 / 77 | -10.5 / +12.3 / +10.4 | -0.56 / +1.08 / +1.11 | 1.89 / 2.18 / 1.83 |
| 400 | 1056 | 63.9 / 35.6 / 57.3 | 89 / 98 / 88 | -63.9 / -27.0 / -57.3 | -21.24 / -10.60 / -18.15 | 21.24 / 12.55 / 18.15 |
| 60 | 1033 | 29.0 / 20.2 / 16.4 | 55 / 79 / 57 | -24.6 / +4.3 / +2.1 | -2.69 / +0.13 / +0.09 | 3.11 / 1.94 / 1.56 |
| 600 | 1132 | 70.6 / 41.4 / 67.0 | 93 / 99 / 91 | -70.6 / -28.3 / -67.0 | -29.56 / -14.05 / -27.03 | 29.56 / 17.69 / 27.03 |

### By noise sigma (m)

| Noise sigma (m) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 0.0 | 236 | 18.7 / 13.8 / 20.0 | 105 / 82 / 119 | +14.5 / +11.4 / +18.5 | +0.71 / +0.71 / +1.01 | 1.07 / 0.91 / 1.14 |
| 0.5 | 2331 | 37.0 / 17.5 / 32.3 | 95 / 87 / 120 | -7.0 / +9.4 / +4.5 | -4.38 / +0.17 / -2.97 | 5.91 / 1.81 / 5.07 |
| 1.0 | 2265 | 46.2 / 31.6 / 41.0 | 98 / 119 / 132 | -16.0 / +8.6 / +2.7 | -7.13 / -1.99 / -4.65 | 8.65 / 4.65 / 7.00 |
| 2.0 | 2138 | 54.8 / 49.4 / 49.9 | 91 / 138 / 130 | -31.2 / +6.9 / -2.9 | -10.90 / -4.26 / -6.75 | 12.05 / 7.76 / 9.02 |
| 3.0 | 1923 | 60.2 / 62.6 / 53.5 | 94 / 156 / 97 | -44.6 / +2.4 / -23.2 | -14.40 / -7.39 / -10.77 | 15.18 / 11.80 / 12.38 |

### By vertex spacing (m)

| Vertex spacing (m) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 10 | 2357 | 45.3 / 30.7 / 37.0 | 91 / 100 / 91 | -24.2 / +5.4 / -7.2 | -8.64 / -2.26 / -5.68 | 9.74 / 5.08 / 7.41 |
| 20 | 2627 | 49.0 / 34.0 / 42.4 | 121 / 109 / 128 | -15.5 / +7.9 / +0.2 | -7.57 / -1.86 / -5.03 | 9.20 / 4.72 / 7.24 |
| 40 | 1730 | 57.5 / 63.3 / 60.1 | 99 / 167 / 170 | -24.3 / +8.8 / +4.1 | -9.83 / -6.58 / -6.95 | 11.43 / 10.15 / 10.04 |
| 5 | 2179 | 42.8 / 32.2 / 36.7 | 92 / 100 / 94 | -28.3 / +6.7 / -9.5 | -9.16 / -2.59 / -6.29 | 9.95 / 5.65 / 7.87 |

### By deflection (deg)

| Deflection (deg) | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| 150 | 2729 | 40.6 / 18.3 / 24.4 | 85 / 92 / 79 | -39.2 / -6.8 / -20.0 | -9.47 / -3.44 / -6.33 | 9.58 / 4.78 / 6.75 |
| 30 | 1378 | 71.6 / 85.3 / 84.3 | 226 / 293 / 274 | +5.2 / +45.9 / +28.9 | -8.69 / -2.47 / -6.18 | 12.39 / 9.87 / 11.57 |
| 60 | 2270 | 49.4 / 46.0 / 50.1 | 100 / 157 / 142 | -13.8 / +8.1 / +4.7 | -7.79 / -3.24 / -5.28 | 9.59 / 6.64 / 8.14 |
| 90 | 2516 | 42.2 / 27.7 / 34.2 | 88 / 99 / 88 | -28.0 / +0.2 / -10.3 | -8.62 / -2.82 / -5.78 | 9.39 / 4.98 / 7.23 |

### By shape

| Shape | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |
|---|---|---|---|---|---|---|
| arc | 4499 | 47.0 / 36.4 / 41.0 | 91 / 108 / 103 | -24.4 / +4.7 / -5.6 | -8.77 / -3.14 / -5.94 | 9.95 / 5.95 / 7.87 |
| clothoid | 4394 | 49.3 / 40.5 / 45.0 | 96 / 141 / 140 | -20.9 / +9.6 / -1.1 | -8.59 / -2.98 / -5.83 | 9.97 / 6.25 / 8.11 |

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

`fit_guarded` takes the line-arc-line fit and the shipped rmin radius for the same stretch and returns the fit unless a guard trips. Guards: fall back to rmin when the fit is degenerate, when its RMS residual exceeds the limit, when it has too few vertices or too small a sweep, or when rmin is below a small-radius floor; otherwise clamp the radius to [ratio_lo, ratio_hi] times rmin (a cap on how far any curve's speed can move) and never exceed 600 ft (the builder's detection limit, at most about 34 mph spoken on paved road).

Thresholds were chosen by grid search (3600 combinations) on a separate seeded split (2437 detected trials; radii [20, 35, 50, 80, 120, 200, 300, 500], deflections [45, 75, 120], spacings [7, 15, 30], noise [0.0, 0.7, 1.5, 2.5]), none of whose values appear in the reported grid in section 1. Objective: mean absolute spoken-speed error. Chosen: max_radius_m = 182.88, max_rms_m = 3, min_points = 4, min_rmin_m = 0, min_sweep_deg = 0, ratio_hi = 3, ratio_lo = 1. On the tuning split itself the speed MAE is rmin 7.84, fit 3.99, fit_guarded 5.44 mph (those numbers are in-sample and are not the results). `fit_guarded_cons` is the same with ratio_hi = 1.5, evaluated alongside because the tuned ratio_hi is the loosest value in the search space.

Note that the tuned ratio_lo = 1.0 makes the guard one-sided: it can raise a spoken speed relative to rmin but never lower it. That follows from rmin being biased low on the synthetic sweep, and it is the less conservative direction, so it is a decision for a human, not a given.

## 4. Real data: curves in `ios/RydAR/curves.sqlite`

No ground truth exists for these curves, so this shows how much the estimators disagree with the shipped radius and how often the spoken speed changes, not which is right. The database stores only the detected stretch (below 600 ft), resampled every 5 m and rounded to about 1 m, so the fit sees no tangent lead-in here; building with `--radius-method fit_guarded` gives it 60 m of line each side.

### Unguarded fit, all curves

Curves in database: 168357. Evaluated: 168357. Fit usable: 165113 (failed or degenerate: 3244).

| Statistic | Value |
|---|---|
| radius ratio fit/old, p05 / p25 / median / p75 / p95 | 0.50 / 0.81 / 0.97 / 1.09 / 1.42 |
| fit radius larger than old | 42.6% |
| spoken speed changes | 122534 of 165113 (74.2%): 50006 raised, 72528 lowered |
| spoken speed change mph, mean / median / p05 / p95 / max raise / max drop | -0.31 / +0 / -4 / +3 / +146 / -22 |
| curves with fit radius more than 2.5x larger | 674 |

### Unguarded vs guarded, stratified sample

Sample: stratified by decile of shipped radius_ft, 2000 per decile, seed 7; 20000 curves drawn from 168357, 19998 with a usable result (the full 168k re-run was skipped to spare the shared 2 CPUs; the unguarded row here can be compared with the full run above to see the sample is representative). Speed columns are changes versus the shipped spoken speed.

| Estimator | n | radius ratio median (p05-p95) | ratio min / max | spoken speed changed | raised / lowered | mean change mph | max raise / max drop mph | changed by >=5 / >=10 mph | max spoken speed new vs old |
|---|---|---|---|---|---|---|---|---|---|
| fit (unguarded) | 19631 | 0.97 (0.50-1.41) | 0.01 / 39.55 | 73.9% (73.9% weighted) | 5954 / 8547 | -0.30 | +103 / -21 | 1323 / 128 | 133 vs 33 |
| fit_guarded | 19998 | 1.00 (1.00-1.40) | 1.00 / 3.00 | 29.7% (29.7% weighted) | 5945 / 0 | +0.62 | +14 / +0 | 430 / 22 | 34 vs 33 |
| fit_guarded_cons | 19998 | 1.00 (1.00-1.40) | 1.00 / 1.50 | 29.7% (29.7% weighted) | 5945 / 0 | +0.56 | +7 / +0 | 135 / 0 | 34 vs 33 |

Why the guard stepped in (fit_guarded, count of curves): clamped_lo 11241, fit 8210, fallback_degenerate 367, capped_max_radius 142, clamped_hi 29, fallback_residual 9.

## 5. Real posted advisory speeds (New Zealand, from Kaggle)

Ground truth: the NZTA Crash Analysis System, field `advisorySpeed` (km/h), the advisory posted where each crash happened, with the crash location. Dataset `maryamrahmani/crash-analysis-system-cas-data-new-zealand` on Kaggle, licence CC BY 4.0 (file `Crash_Analysis_System_(CAS)_data_may_2026.csv`, not committed). Geometry: OpenStreetMap (ODbL). 27705 open-road non-intersection crash rows carry an advisory speed; 19114 distinct sites after merging crashes within 150 m on the same road and advisory; 800 sampled (seed 11); 641 evaluated; dropped: no_curve_stretch_near_crash 133, no_osm_way 5, road_too_short 21. Per-site results are in `ws2-nz-cas-sites.csv`. Posted km/h was converted to mph; RydAR's speed is the app's spoken speed for each radius. The curve is the stretch (builder detector, 1700 ft threshold) nearest the crash point on the OSM road; the crash is somewhere along the curve, not at its apex.

### All evaluated sites

| Method | n | mean error mph | median error mph | MAE mph | p95 abs mph | within 5 mph % | within 10 mph % | RydAR below posted % | Pearson r | MAE reduction vs rmin, mph (95% CI) |
|---|---|---|---|---|---|---|---|---|---|---|
| rmin | 641 | -12.2 | -12.6 | 12.8 | 24.5 | 14 | 37 | 94 | 0.65 |  |
| fit | 641 | -8.5 | -9.6 | 11.0 | 23.4 | 21 | 48 | 86 | 0.54 | 1.80 (1.38 to 2.19) |
| fit_guarded | 641 | -10.3 | -10.7 | 11.2 | 22.5 | 18 | 46 | 91 | 0.66 | 1.65 (1.48 to 1.83) |
| fit_guarded_cons | 641 | -10.4 | -11.0 | 11.3 | 22.6 | 18 | 45 | 92 | 0.66 | 1.57 (1.42 to 1.72) |

### Production domain: shipped radius at most 600 ft

| Method | n | mean error mph | median error mph | MAE mph | p95 abs mph | within 5 mph % | within 10 mph % | RydAR below posted % | Pearson r | MAE reduction vs rmin, mph (95% CI) |
|---|---|---|---|---|---|---|---|---|---|---|
| rmin | 550 | -12.9 | -13.2 | 13.2 | 25.0 | 14 | 35 | 96 | 0.67 |  |
| fit | 550 | -9.6 | -10.2 | 11.4 | 24.6 | 19 | 45 | 89 | 0.52 | 1.78 (1.36 to 2.20) |
| fit_guarded | 550 | -10.7 | -11.0 | 11.3 | 23.7 | 18 | 45 | 93 | 0.66 | 1.93 (1.73 to 2.12) |
| fit_guarded_cons | 550 | -10.8 | -11.2 | 11.3 | 23.8 | 18 | 44 | 94 | 0.67 | 1.83 (1.67 to 2.00) |

Guard reasons on these sites: capped_max_radius 183, clamped_lo 38, fallback_degenerate 15, fallback_residual 43, fit 362 (capped_max_radius is common because many NZ highway curves are wider than 600 ft, outside what the app flags).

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

* Synthetic, production domain with realistic geometry (R 40-183 m, noise up to 1 m, spacing up to 20 m, n=1850): radius MAPE rmin 21.9%, fit 9.6%, fit_guarded 10.0%; spoken-speed bias -1.96 / +0.55 / +0.67 mph; speed MAE 2.72 / 1.06 / 1.09 mph. The shipped rmin is biased low (-13.8% radius).
* The guard costs little where the app operates: over the whole production domain speed MAE is rmin 3.60, fit 2.63, fit_guarded 2.42 mph. Over the full grid it looks worse than the unguarded fit only because of the 600 ft ceiling (section 1 note).
* The regimes where the fit is weak remain weak after guarding. R < 50 m: MAPE rmin 43.9%, fit 58.3%, guarded 54.2%. 40 m vertex spacing: 54.9% / 61.7% / 60.5%. 3 m noise: 60.2% / 62.6% / 53.5%. The tuned small-radius floor came out as zero: with the speed-MAE objective the search did not choose to fall back to rmin for small radii, even though MAPE is worse there.
* The plateau-only stage is not usable alone (MAPE 113.0%); it initialises the line-arc-line fit. RANSAC trimming made no difference in the outlier experiment, so no claim is made for it.
* On 20000 stratified real curves the unguarded fit changes 74% of spoken speeds with a largest raise of +103 mph; fit_guarded changes 30% (all in one direction: 5945 raised, 0 lowered), largest raise +14 mph, radius ratio never above 3.00, highest spoken speed 34 mph (shipped 33); the conservative variant's largest raise is +7 mph.
* Against real posted advisories (NZ, 641 sites) every method sits well below the sign: mean error rmin -12.2, fit -8.5, fit_guarded -10.3 mph. The fit methods are closer than rmin (MAE 12.8 to 11.0 / 11.2; paired reduction for fit_guarded 1.65 mph, 95% CI 1.48 to 1.83), but a large offset remains for every method. RydAR's formula (adverse superelevation e = -0.02, wet-pavement friction 0.15) is deliberately conservative relative to ball-bank advisory speeds, which probably explains much of it; this check cannot separate formula conservatism from radius error.
* The builder default is unchanged (rmin). `--radius-method fit_guarded` is available for evaluation; because the tuned guard only raises speeds, a human should decide whether that direction is acceptable before any shipped data uses it.
* No Arkansas field validation exists yet; the OSM Arkansas nodes match too few curves, and the NZ result is a different country, road authority and geometry source (OSM rather than state GIS).
* Kaggle datasets searched, and why only one was used: see `ws2-kaggle-search.md`.

## Reproduce

* nz_cas_validation: `python3 tools/advisory_validation/nz_cas_validation.py CAS.csv --sites 800 --seed 11 --write-results` (took 0 s)
* osm_validation: `python3 tools/tests/osm_validation_results.py  (equivalent to validate.py tools/advisory_validation/data/osm_arkansas_advisory.csv --max-dist {30,60,100} [--only-notes 'W1-[1-5]'])` (took 0 s)
* outliers: `python3 tools/tests/sensitivity_eval.py` (took 368 s)
* real_data: `python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite` (took 1783 s)
* real_data_stratified: `python3 tools/tests/real_data_compare.py ios/RydAR/curves.sqlite --stratified 20000 --seed 7` (took 424 s)
* sensitivity: `python3 tools/tests/sensitivity_eval.py` (took 368 s)
* guard_tuning: `python3 tools/tests/guard_tuning.py` (writes ws2-guard-tuning.json)

Environment: python3 with numpy, pytest, Pillow, pandas, pyproj, shapely, geopandas (builder import). Tests: `python3 -m pytest tools/tests -q`.
