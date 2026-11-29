# RydAR pilot study: warnings on versus muted

> **SYNTHETIC DATA: analysis validation only, not study results**

Inputs: driver_00.csv, driver_01.csv, driver_02.csv, driver_03.csv, driver_04.csv, driver_05.csv, driver_06.csv, driver_07.csv, driver_08.csv, driver_09.csv, driver_10.csv, driver_11.csv. 1728 passes, 12 drivers, 288 trips, 60 curves. Passes with warnings on: 864; muted: 864; passes where a warning was triggered (played or muted): 1436.

Effect = mean(warnings on) minus mean(muted), in mph. Intervals are 95%. Bootstrap: 1000 draws, clusters = driver; seed 1.

| outcome | n on / muted | within-curve effect | CR1 CI (trip) | CR1 CI (driver) | bootstrap CI | paired-curve effect (curves) | unadjusted | effect size | perm. p |
|---|---|---|---|---|---|---|---|---|---|
| entry_over_advisory_all | 864 / 864 | -2.80 | [-3.21, -2.38] (288 trips) | [-3.52, -2.07] (12 drivers) | [-3.40, -2.23] | -2.88 (60) | -2.69 [-3.29, -2.08] | -0.74 sd | 0.001 |
| entry_over_advisory_warned | 713 / 723 | -3.41 | [-3.83, -2.98] (285 trips) | [-4.06, -2.76] (12 drivers) | [-3.94, -2.84] | -3.53 (60) | -3.26 [-3.78, -2.67] | -0.93 sd | 0.001 |
| warning_to_entry_reduction | 713 / 723 | 3.16 | [2.82, 3.50] (285 trips) | [2.31, 4.02] (12 drivers) | [2.31, 3.80] | 3.23 (60) | 3.23 [2.48, 3.83] | 1.06 sd | 0.001 |
| min_over_advisory_warned | 713 / 723 | -3.32 | [-3.76, -2.87] (285 trips) | [-4.03, -2.60] (12 drivers) | [-3.92, -2.72] | -3.48 (60) | -3.21 [-3.76, -2.58] | -0.87 sd | 0.001 |

Outcome definitions:

- **entry_over_advisory_all**: entry speed minus advisory (mph), all passes with an entry speed (intent to treat).
- **entry_over_advisory_warned**: entry speed minus advisory (mph), passes where a warning was triggered (played or muted).
- **warning_to_entry_reduction**: speed at warning point minus entry speed (mph); larger is more slowing.
- **min_over_advisory_warned**: slowest speed in the curve minus advisory (mph), warned passes.

Reading the table: the primary comparison is the within-curve effect on the warned passes. A warning is triggered by speed at the warning point, which is before the driver can react, so comparing warned passes across arms keeps the arms comparable. The all-passes row is the intent-to-treat effect and is diluted by passes where nothing was triggered. Effect size is the within-curve effect divided by the residual standard deviation of the within-curve model; the unadjusted Cohen's d is in the JSON.

Drivers are the independent units, because drivers respond differently. With fewer than about 20 drivers the driver-clustered intervals are still the right ones but are rough. Trip-clustered intervals treat each driver's response as fixed and are too narrow when drivers differ (docs/results/ws6-analysis-validation.json shows how much).

## Randomization check (warned passes, pre-treatment quantities)

| quantity | on | muted |
|---|---|---|
| warning_speed_mph (n 713 / 723) | 36.52 | 37.01 |
| warning_distance_m (n 713 / 723) | 131.17 | 127.17 |
| advisory_mph (n 713 / 723) | 29.47 | 29.93 |
| radius_ft (n 713 / 723) | 241.16 | 242.99 |
| warning_trigger_rate | 0.825 | 0.837 |

## Figures

![fig_entry_by_condition.png](fig_entry_by_condition.png)
![fig_paired_curves.png](fig_paired_curves.png)
![fig_bootstrap.png](fig_bootstrap.png)
