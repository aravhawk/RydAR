# RydAR pilot study protocol: curve warnings on versus muted

Build gate: study mode is compiled out of every normal build (`StudyBuild.isAvailable` is false unless the Swift flag `STUDY_ENABLED` is passed). Settings has no Research section, no study session can start, and nothing can mute a warning in Debug, Release, TestFlight, or the App Store build. A study build is made on purpose, after ethics approval, with `xcodebuild ... OTHER_SWIFT_FLAGS='-DSTUDY_ENABLED'`. `node tools/check-launch-state.mjs` fails CI if a project setting turns the flag on.

Status: draft for review by a school or institutional ethics reviewer (IRB or equivalent). No participant should be enrolled until it is approved. Nothing in this document is a finding. The numbers in the power section come from simulation under stated assumptions, not from data.

## 1. Question

Do RydAR's spoken curve warnings change how fast drivers enter curves?

- **Primary hypothesis (H1).** On passes where a warning was triggered, entry speed minus the advisory speed is lower when warnings are on than when they are muted.
- **Secondary (H2).** Speed lost between the warning point and the curve entry (warning speed minus entry speed) is larger with warnings on.
- **Exploratory.** Slowest speed inside the curve minus advisory; effect by surface, radius, or driver.

This is a pilot. Its job is to test the logging and analysis end to end, measure the real variance, and give a first effect estimate with an honest interval. It is not confirmatory.

## 2. Design

A within-driver randomized crossover, randomized by trip.

- Each participant drives their normal trips with RydAR in adult driver mode and Study mode on.
- Each trip is assigned to **warnings on** or **warnings muted**. The unit of randomization is the trip.
- Assignment is in blocks of two. The first trip of a block is a seeded coin flip, and the second is its opposite, so each driver ends up close to 50/50 even with few trips. The coin is SplitMix64 on a random 64-bit seed. The seed is stored with the trip and exported, so every flip can be replayed (ios/RydAR/StudyModel.swift, tools/study/assignment.py; both check the same test vectors).
- A manual setting (always on, always muted) exists for debugging and for participants who cannot be randomized. Those trips are flagged `assignment_method = manual` and are left out of randomization inference.
- A pass is one completed approach to one curve, as the app already detects it for the pass log. The unit of analysis is the pass. Passes are compared within the same curve and the same driver.

Why this design: curves differ far more from each other than warnings could change speed, and drivers differ too. Randomizing trips within a driver and comparing within a curve removes both sources of noise without needing a large sample.

## 3. Participants

- Adults (18 or older) who drive on Arkansas roads covered by the curve file and have an iPhone with RydAR.
- Not eligible: anyone under 18 (the app never mutes or logs teen driver mode trips), professional or commercial driving during study trips, anyone who does not want to drive without warnings some of the time.
- Recruitment, number of sites, and any incentive are for the reviewer. An incentive must never depend on speed, number of curves, or distance driven.

## 4. Intervention and control

| | warnings on | warnings muted |
|---|---|---|
| spoken warning | plays as it does today | does not play |
| vibration (haptic) | plays | does not play |
| on-screen curve notice | shows | hidden |
| curve countdown and map | unchanged | unchanged |
| curve matching, warning decision, pass log, timing memory | unchanged | unchanged (the decision is still made, just not played) |

In a muted trip the app still decides when it would have warned and logs that point. This is the **counterfactual warning point**. It makes muted passes comparable with warned passes: both arms record the speed and distance at the moment the warning would fire or fired.

The matcher is not changed by study mode. tools/study/linux-swift/trace_diff.sh compares 3,215 simulated fixes through the matcher before and after this change and finds identical output.

## 5. What is measured

One row per curve pass (CSV columns in ios/RydAR/StudyModel.swift, StudyCSV):

| column | meaning |
|---|---|
| pass_id, trip_id | random ids. trip_id is new for each trip and is not the pass log's id. |
| curve_id | curve in the Arkansas curve file |
| condition | on or muted |
| assignment_method, assignment_seed | randomized or manual; the coin seed for randomized trips |
| driver_mode | always adult in this pilot |
| hour_utc | start of the UTC hour of the pass (the only time stored) |
| warning_triggered | 1 if the engine decided to warn on this curve, played or muted |
| entry_speed_mph | GPS speed where the car first comes within 25 m of the curve's line while heading toward it. Linear interpolation, by distance, between the last fix beyond 25 m and the first inside it (fallback: the first fix inside, when no fix within 5 s precedes it). |
| min_speed_mph | slowest GPS speed from that entry until the car is 25 m past the curve |
| warning_speed_mph, warning_distance_m | GPS speed and distance to the curve's line at the fix where the warning was triggered |
| warning_gps_accuracy_m, entry_gps_accuracy_m | horizontal accuracy at those fixes |
| advisory_mph | the advisory speed for that curve (the app's low screening speed, rounded down) |
| radius_ft, surface | curve radius and paved or unpaved |

Speeds are the phone's raw GPS speed in mph, not the engine's effective speed. GPS arrives about once per second, so at 45 mph the car moves about 20 m between fixes; interpolation reduces the quantization but does not remove GPS error.

Derived in analysis: entry speed minus advisory, warning speed minus entry speed, slowest speed minus advisory.

Only passes the existing detection completes are logged. A pass with no usable entry fix is exported with blank speeds and dropped from the analysis that needs them.

## 6. Analysis plan

tools/study/analyze_study.py, one CSV per driver (the file is the driver; the app stores no driver id).

- **Primary estimate.** Slope of entry-minus-advisory on condition, with curve fixed effects and driver fixed effects, on passes where warning_triggered = 1. Effect = on minus muted. Curves seen under only one condition drop out.
- **Why warned passes.** Whether a warning triggers depends on speed and distance at the warning point, which is before the driver can react to it. That is the same in both arms, so comparing warned passes keeps the arms exchangeable. The balance table in the report checks it. Passes where nothing triggered cannot show a warning effect; the all-passes row is the diluted intent-to-treat effect and is reported beside the primary.
- **Intervals.** The primary interval is the driver-clustered cluster-robust (CR1) t interval, because drivers respond differently and are the independent units. Also reported: the trip-clustered CR1 interval (too narrow when drivers differ, see section 7), a cluster bootstrap (drivers by default, trips optionally); a permutation p-value that reshuffles whole randomized trips within each driver. With fewer than about 20 drivers, the driver-clustered intervals are rough and the report says so.
- **Effect size.** Within-curve effect divided by the residual standard deviation, plus unadjusted Cohen's d.
- **Sensitivity.** Paired-curve estimate (mean of per-curve differences), unadjusted difference, and an optional GPS-accuracy cutoff (--max-gps-accuracy).
- **One primary outcome.** Everything else is exploratory and labeled as such.
- **Not modeled.** Driver-by-warning heterogeneity beyond what the driver-clustered interval captures, and carryover between trips.

## 7. Sample size and power

All values below are produced by python3 tools/study/power_analysis.py and python3 tools/study/validate_analysis.py. They come from simulated data (tools/study/synth_study.py) whose variance components are **assumptions**: driver spread 4 mph, curve spread 3 mph, trip spread 1.5 mph, noise 3 mph, driver-specific effect spread 1.5 mph, 6 curves per trip, a warning triggered on about 84% of passes. Replace them with estimates from the first five drivers and rerun.

Power to detect an effect of the given size on entry-minus-advisory for warned passes (95% driver-clustered interval excludes zero on the correct side). 200 simulated studies per cell. 'Closed form' is a normal-shift approximation, Var = 4 sigma^2 DEFF / N + sd_tau^2 / G, with sigma = 3.90 mph and intra-trip correlation 0.066 measured on a large simulated draw.

| effect (mph) | drivers | trips each | expected warned passes | simulated power | closed form | mean 95% interval width (mph) |
|---|---|---|---|---|---|---|
| 1 | 5 | 10 | 249 | 14% | 5% | 4.61 |
| 1 | 5 | 20 | 499 | 19% | 7% | 3.91 |
| 1 | 10 | 10 | 499 | 28% | 26% | 2.75 |
| 1 | 10 | 20 | 997 | 38% | 33% | 2.42 |
| 1 | 20 | 10 | 997 | 55% | 58% | 1.88 |
| 1 | 20 | 20 | 1994 | 61% | 69% | 1.63 |
| 1 | 30 | 10 | 1496 | 74% | 78% | 1.52 |
| 1 | 30 | 20 | 2992 | 84% | 87% | 1.33 |
| 2 | 5 | 10 | 249 | 39% | 32% | 4.61 |
| 2 | 5 | 20 | 499 | 51% | 42% | 3.91 |
| 2 | 10 | 10 | 499 | 83% | 84% | 2.75 |
| 2 | 10 | 20 | 997 | 87% | 92% | 2.42 |
| 2 | 20 | 10 | 997 | 99% | 99% | 1.88 |
| 2 | 20 | 20 | 1994 | 100% | 100% | 1.63 |
| 2 | 30 | 10 | 1496 | 100% | 100% | 1.52 |
| 2 | 30 | 20 | 2992 | 100% | 100% | 1.33 |
| 3 | 5 | 10 | 249 | 75% | 75% | 4.61 |
| 3 | 5 | 20 | 499 | 78% | 86% | 3.91 |
| 3 | 10 | 10 | 499 | 98% | 100% | 2.75 |
| 3 | 10 | 20 | 997 | 100% | 100% | 2.42 |
| 3 | 20 | 10 | 997 | 100% | 100% | 1.88 |
| 3 | 20 | 20 | 1994 | 100% | 100% | 1.63 |
| 3 | 30 | 10 | 1496 | 100% | 100% | 1.52 |
| 3 | 30 | 20 | 2992 | 100% | 100% | 1.33 |

Reading it: the number of drivers matters far more than the number of trips each, because drivers respond differently (assumed spread 1.5 mph) and each driver counts once for the interval. In this model 10 drivers detect a 2 mph effect with about 87% power at 20 trips each, and 20 drivers detect it with about 99% power at 10 trips each. A 1 mph effect needs about 30 drivers for about 84%. Recommended pilot target: 10 to 20 drivers with 10 to 20 trips each, enough to measure the real variance and to detect an effect of about 2 mph or more.

**Validation of the analysis (synthetic, not a result).** 200 synthetic studies of 12 drivers at each of two injected effects. For the primary outcome the within-curve estimate has bias -0.016 mph (RMSE 0.463); 95% interval coverage of the injected effect is 97% for the driver-clustered CR1 interval, 91% for the driver bootstrap, and only 74% for the trip-clustered CR1 interval, which is why the primary interval is clustered by driver. At zero effect the driver-clustered interval excludes zero in 3% of studies. These are properties of the code under the synthetic model, not of any real data. Full numbers: docs/results/ws6-analysis-validation.json.

## 8. Safety

- **No one is told to drive faster.** RydAR never says, shows, or implies that driving at or above the advisory speed is fine. Suggested speeds are advisory and are not targets. The consent screen and the study instructions say to follow the posted limit and drive for conditions.
- **Warnings are best-effort, never a replacement for attention.** On a muted trip the driver is without a prompt they may be used to. The consent screen says so, and the participant can switch study mode off in Settings at any time. The effect applies from the next trip, never in the middle of one.
- Study mode covers adult driver mode only. Teen driver mode trips always keep their warnings and are never logged.
- Nothing in the protocol asks a participant to look at the phone, change routes, seek out curves, or drive at a set speed.
- **Stop rule.** Pause enrollment and review if any participant reports a crash, near miss, or road-safety concern they link to muted warnings, or if the reviewer asks.
- No incentive depends on speed.

## 9. Consent and privacy

- **Consent.** Plain-language screen (ios/RydAR/StudyScreen.swift, StudyConsentText) shown before study mode can be turned on: what is saved, that it stays on the phone, how to export and delete, that muted trips exist, and who can join. Participants must confirm they are 18 or older, or that a parent or guardian agrees. Raising StudyRules.consentVersion asks everyone again.
- **Off by default.** Study mode is separate from Share anonymous curve data, and neither switch changes the other.
- **Stays on the phone.** Study rows are in their own SQLite file (study.sqlite), excluded from iCloud and device backups, never uploaded. Curve ids and hours show where and when someone drove, which is why the only copy that leaves is the CSV a participant chooses to share.
- **Minimized.** No name, route, GPS trail, exact time, or camera image. Time is rounded to the UTC hour. Trip ids are random and are not the pass log's trip ids.
- **Export and delete.** Settings has Export study data (share sheet, CSV) and Delete study data. Reset all data also deletes study data and withdraws consent.
- **After export.** The participant decides whether to send the file. Researchers store files without any link to a name; a participant code in the file name is enough. Retention and sharing rules are for the reviewer.
- **Minors.** A parent or guardian must agree for anyone under 18. Because the pilot does not mute or log teen driver mode, teen trips contribute no data either way.

## 10. Threats to validity

- **Awareness.** Participants know the study exists and may drive differently on every study trip. Muted trips may also cause compensating caution. Both arms feel it, so the comparison is still fair, but the absolute level is not representative.
- **Carryover.** Warnings on one trip may change habits on the next. Blocks of two limit imbalance; they do not remove carryover.
- **Personalization.** RydAR moves its warning point earlier for drivers who brake late. That memory keeps learning during muted trips, and the warning point drifts over time. The counterfactual warning distance is logged and the balance table compares it across arms.
- **Measurement.** GPS speed at about 1 Hz, curve-matching coverage, and entry defined at 25 m from the curve's line are approximations.
- **Small clusters.** Few drivers means few independent units. Report the driver count next to every interval.
- **Selection.** Drivers who volunteer for a speed-related study may differ from the public.

## 11. Reproduce

    pip install -r tools/study/requirements.txt
    python3 tools/study/analyze_study.py driver_*.csv --out study_report --label "PILOT, N=..."
    python3 -m pytest tools/study -q
    tools/study/linux-swift/run_tests.sh      # Swift study tests on Linux; Xcode tests still need the Mac
