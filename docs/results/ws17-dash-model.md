# WS17: dash-mode road-surface model

Model note: Claude Sonnet 5.5 did the work from the start and again from 2026-11-30 03:45 UTC; GPT 6.1 Terra worked between 00:21 and 03:45 UTC (the cleared-branch fallback fix, the credits text, and waiting on Kaggle). Everything below was measured by the committed scripts on Kaggle T4 runs (seed 17, one run per variant) and on the local machine; each number is copied from the run outputs listed at the end. **No labeled Arkansas data exists, so none of this is an Arkansas accuracy.** Rows marked SYNTHETIC are camera effects from `ml/augment.py`, not recorded weather.

> **RSCD is CC BY-NC (the authors' site thu-rsxd.com, "only open to academic research").** Author permission to ship an RSCD-trained model was requested on 2026-11-29; no reply yet. Every variant that includes RSCD in training, pretraining, or distillation is flagged "CC BY-NC, needs author permission for shipping" below. Arav decides which variant ships; this file does not settle the license question.

## Verdict

- **Best overall (pre-set score, RSCD included): `b_repvit_m09`**, RepViT-M0.9 trained on RSCD plus the five cleared datasets (4.82 M parameters, 9.5 MB Core ML package). It scores 0.925 / 0.709 / 0.798 (material / friction / unevenness) on the 12 RSCD test sequences and 0.986 to 0.999 material accuracy on the RTK, RTK-Q and Loudoun sets (0.722 on Seasons). It is wired as `RoadSurfaceV2.mlpackage` on the main path. The mixed models span 0.839 to 0.861 in score (0.866 for the 20 M teacher that cannot ship), so this is a near tie: `b_mnv3_large` (0.859) is 3.7x faster on the CPU proxy and converts with a smaller error, and is the drop-in alternative if the RepViT latency on a phone is a problem.
- **Best cleared-only: `s2_student_kd_cleared`**, MobileNetV4-Conv-Small trained only on RTK, RTK-Q, Seasons, Loudoun gravel and weather-adverse data, with soft labels from a cleared EfficientNetV2-S teacher (5.5 MB). It scores 0.780 / 0.535 / 0.475 on the RSCD sequences and 0.987 / 0.999 / 0.869 / 0.717 / 0.993 / 0.923 on the six cleared test columns. It is wired as `ios/DashModels/RoadSurfaceCleared.mlpackage` and goes live on the backup branch.
- **Gap (score, three equal parts: RSCD sequences, RSCD test days, cleared sets):** 0.161 (0.861 against 0.700). It is entirely on RSCD-style data: +0.214 on the RSCD sequences and +0.264 on RSCD test days, and +0.006 on the cleared sets. The cleared data has no real water, snow or ice, so a cleared-only model has **zero recall for water and snow/ice** (Table 4) and a weak unevenness head (a quality proxy was its only teacher). The RSCD-including model finds water in 0.93 of the sequence patches and snow/ice in 0.89 of the test-day images (per frame, before the app gate).
- **Against the shipped model** (`RoadSurface.mlpackage`, exact-normalization numbers; the as-deployed row is in the tables): every new model is far better on data the shipped model did not train on (RTK held-out blocks 0.689 to 0.99+, RTK-Q 0.80 to 1.00, Loudoun gravel 0.49 to 0.99, weather-adverse wet/dry 0.50 to 0.92; unpaved recall on RTK 0.06 to 1.00). On the RSCD sequences the gain is small and inside the intervals on all three heads (0.881 / 0.720 / 0.716 to 0.925 / 0.709 / 0.798); it is largest for unevenness (+0.08). The shipped model's own RSCD test-day number is not shown: it trained on a random 90 percent of RSCD folders, so those days are not held out for it.

What the comparison says about the four variants (a-d):

- (a) Cleared-only data works for what it can see (material: 0.97 to 1.00 on RTK, RTK-Q and Loudoun, 0.65 to 0.72 on Seasons) and fails on what it cannot: friction and the RSCD-style unevenness. Strong augmentation (c1) helps RSCD-sequence material, light augmentation (c2) helps the cleared sets; neither fixes friction.
- (b) RSCD only (r1) is among the best models on RSCD test days (0.922 / 0.816 / 0.827) but collapses on other roads: RTK-Q material 0.806, Loudoun 0.441, weather-adverse wet/dry 0.231, at or below the shipped model.
- (c) Mixing RSCD with the cleared sets keeps the RSCD accuracy of r1 within about 0.03 and lifts every cleared set to the cleared-only level or better. Pretraining on RSCD and fine-tuning on the mix (m2) is no better than training on the mix at once (m1): 0.850 against 0.843 in score, inside the noise.
- (d) Distillation helps the cleared-only student (s2 against c1: score 0.700 against 0.623; the student beats its own teacher t2 at 0.689 possibly because the teacher's soft labels carry friction and unevenness information the sparse cleared labels do not) and does not help the mixed one (s1 0.841 against m1 0.843; the EfficientNetV2-S teacher t1 reaches 0.866 and is not small enough for the phone).

## Tables

### Selection

Eligible: at most 10 M parameters, so the EfficientNetV2-S teachers (20.5 M) are comparisons, not candidates. Score is the mean of three numbers, fixed before reading the table: RSCD test sequences, RSCD held-out test days, and the cleared test sets (listed under the tables).

- **Best overall:** `b_repvit_m09` (mixed data, RepViT-M0.9 backbone, 12 epochs), score 0.861. Trained with RSCD: CC BY-NC, needs author permission for shipping.
- **Best cleared-only:** `s2_student_kd_cleared` (student distilled from t2; RSCD-free), score 0.700. No RSCD in training, pretraining, or distillation.
- **Gap:** 0.161 in score; RSCD sequences +0.214, RSCD days +0.264, cleared sets +0.006.

### Table 1: RSCD held-out data (material / friction / unevenness)

RSCD is the home dataset of every RSCD-trained variant, so these columns favor them. The 12 test sequences are official RSCD test data (June-July 2022, never trained on); the test days are 9 held-out capture days. 95% CIs resample whole sequences or days.

| Variant | Data | License status | Seq material | Seq friction | Seq uneven | Days material | Days friction | Days uneven |
|---|---|---|---|---|---|---|---|---|
| shipped | RSCD only (trained by WS5) | CC BY-NC, needs author permission for shipping | 0.856 [0.77, 0.94] | 0.703 [0.64, 0.76] | 0.676 [0.57, 0.78] | n/a | n/a | n/a |
| shipped-exactnorm | RSCD only (trained by WS5) | CC BY-NC, needs author permission for shipping | 0.881 [0.81, 0.95] | 0.720 [0.66, 0.78] | 0.716 [0.63, 0.80] | n/a | n/a | n/a |
| c1_cleared_only | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.714 [0.63, 0.81] | 0.511 [0.35, 0.69] | 0.251 [0.17, 0.34] | 0.691 [0.57, 0.80] | 0.427 [0.25, 0.74] | 0.367 [0.19, 0.46] |
| c2_cleared_light_aug | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.652 [0.52, 0.79] | 0.446 [0.27, 0.64] | 0.391 [0.26, 0.52] | 0.744 [0.68, 0.85] | 0.409 [0.23, 0.74] | 0.415 [0.29, 0.55] |
| m1_mixed | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.882 [0.82, 0.94] | 0.696 [0.63, 0.77] | 0.788 [0.71, 0.87] | 0.905 [0.87, 0.96] | 0.793 [0.71, 0.85] | 0.796 [0.77, 0.84] |
| m2_rscd_pretrain_finetune | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.887 [0.82, 0.95] | 0.705 [0.65, 0.77] | 0.787 [0.71, 0.87] | 0.912 [0.87, 0.96] | 0.813 [0.75, 0.88] | 0.826 [0.80, 0.86] |
| r1_rscd_only | RSCD only | CC BY-NC, needs author permission for shipping | 0.897 [0.84, 0.95] | 0.700 [0.65, 0.76] | 0.781 [0.71, 0.86] | 0.922 [0.90, 0.97] | 0.816 [0.73, 0.89] | 0.827 [0.80, 0.86] |
| b_convnext_atto | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.885 [0.82, 0.94] | 0.719 [0.64, 0.79] | 0.793 [0.72, 0.88] | 0.921 [0.90, 0.96] | 0.832 [0.76, 0.89] | 0.800 [0.77, 0.85] |
| b_edgenext_xxs | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.871 [0.80, 0.94] | 0.736 [0.66, 0.81] | 0.800 [0.73, 0.88] | 0.910 [0.89, 0.96] | 0.819 [0.74, 0.87] | 0.803 [0.78, 0.84] |
| s2_student_kd_cleared | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.780 [0.66, 0.89] | 0.535 [0.41, 0.66] | 0.475 [0.33, 0.61] | 0.797 [0.75, 0.90] | 0.491 [0.39, 0.67] | 0.473 [0.35, 0.58] |
| t2_teacher_cleared | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.787 [0.66, 0.90] | 0.513 [0.34, 0.69] | 0.403 [0.30, 0.51] | 0.831 [0.79, 0.90] | 0.506 [0.37, 0.74] | 0.417 [0.34, 0.48] |
| b_effnet_lite0 | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.914 [0.88, 0.95] | 0.716 [0.63, 0.80] | 0.794 [0.72, 0.88] | 0.921 [0.90, 0.96] | 0.817 [0.74, 0.88] | 0.780 [0.74, 0.86] |
| b_mnv3_large | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.911 [0.85, 0.96] | 0.732 [0.66, 0.80] | 0.793 [0.72, 0.88] | 0.921 [0.90, 0.96] | 0.832 [0.77, 0.90] | 0.796 [0.76, 0.85] |
| b_mnv4_medium | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.872 [0.80, 0.94] | 0.688 [0.60, 0.77] | 0.781 [0.70, 0.86] | 0.910 [0.88, 0.96] | 0.818 [0.74, 0.87] | 0.765 [0.72, 0.84] |
| b_repvit_m09 | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.925 [0.89, 0.96] | 0.709 [0.62, 0.79] | 0.798 [0.73, 0.87] | 0.919 [0.89, 0.97] | 0.829 [0.76, 0.90] | 0.807 [0.79, 0.86] |
| s1_student_kd_mixed | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.883 [0.81, 0.95] | 0.716 [0.66, 0.79] | 0.778 [0.69, 0.87] | 0.910 [0.88, 0.96] | 0.806 [0.72, 0.87] | 0.798 [0.77, 0.84] |
| t1_teacher_mixed | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.906 [0.84, 0.96] | 0.764 [0.71, 0.82] | 0.813 [0.75, 0.89] | 0.920 [0.89, 0.97] | 0.847 [0.80, 0.92] | 0.815 [0.79, 0.85] |
| c3_cleared_convnext | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.750 [0.65, 0.85] | 0.521 [0.35, 0.69] | 0.217 [0.12, 0.33] | 0.786 [0.70, 0.87] | 0.504 [0.37, 0.73] | 0.353 [0.16, 0.45] |
| c4_cleared_edgenext | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.793 [0.65, 0.91] | 0.504 [0.33, 0.70] | 0.376 [0.28, 0.46] | 0.785 [0.70, 0.93] | 0.441 [0.28, 0.73] | 0.463 [0.33, 0.54] |
| s3_student_convnext_kd_cleared | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.820 [0.69, 0.93] | 0.521 [0.36, 0.67] | 0.373 [0.26, 0.48] | 0.820 [0.76, 0.92] | 0.503 [0.39, 0.71] | 0.418 [0.31, 0.53] |

### Table 2: cleared test sets (never trained on; split by block or sequence)

RTK-Q unevenness is a quality-class proxy (good, regular, bad), not ride roughness. Weather-adverse friction is dry versus wet only (67 frames, 7 sequences), so its CI is wide.

| Variant | RTK held-out material | RTK-Q material | RTK-Q uneven (proxy) | Seasons material | Loudoun material | Weather-adverse dry/wet |
|---|---|---|---|---|---|---|
| shipped | 0.689 [0.18, 1.00] | 0.807 [0.75, 0.92] | 0.490 [0.39, 0.70] | 0.632 [0.58, 0.77] | 0.503 [0.24, 0.82] | 0.558 [0.25, 0.87] |
| shipped-exactnorm | 0.689 [0.18, 1.00] | 0.801 [0.74, 0.92] | 0.482 [0.39, 0.67] | 0.659 [0.61, 0.80] | 0.493 [0.22, 0.82] | 0.500 [0.23, 0.77] |
| c1_cleared_only | 0.987 [0.92, 1.00] | 0.977 [0.95, 1.00] | 0.866 [0.81, 0.93] | 0.653 [0.43, 0.74] | 0.983 [0.97, 1.00] | 0.827 [0.71, 0.96] |
| c2_cleared_light_aug | 0.974 [0.92, 1.00] | 0.988 [0.98, 1.00] | 0.865 [0.80, 0.93] | 0.707 [0.66, 0.81] | 0.976 [0.95, 1.00] | 0.923 [0.88, 0.98] |
| m1_mixed | 0.993 [0.94, 1.00] | 0.998 [1.00, 1.00] | 0.891 [0.86, 0.93] | 0.629 [0.48, 0.91] | 0.997 [0.99, 1.00] | 0.942 [0.85, 1.00] |
| m2_rscd_pretrain_finetune | 0.993 [0.94, 1.00] | 0.997 [0.99, 1.00] | 0.887 [0.85, 0.94] | 0.686 [0.58, 0.90] | 1.000 [1.00, 1.00] | 0.885 [0.75, 0.98] |
| r1_rscd_only | 0.735 [0.31, 0.98] | 0.806 [0.75, 0.92] | 0.532 [0.41, 0.74] | 0.615 [0.47, 0.93] | 0.441 [0.13, 0.82] | 0.231 [0.07, 0.43] |
| b_convnext_atto | 1.000 [1.00, 1.00] | 1.000 [1.00, 1.00] | 0.894 [0.85, 0.94] | 0.661 [0.53, 0.92] | 0.990 [0.98, 1.00] | 0.904 [0.77, 1.00] |
| b_edgenext_xxs | 0.993 [0.94, 1.00] | 0.997 [0.99, 1.00] | 0.884 [0.84, 0.93] | 0.635 [0.48, 0.93] | 1.000 [1.00, 1.00] | 0.923 [0.84, 0.98] |
| s2_student_kd_cleared | 0.987 [0.92, 1.00] | 0.999 [1.00, 1.00] | 0.869 [0.79, 0.94] | 0.717 [0.65, 0.86] | 0.993 [0.98, 1.00] | 0.923 [0.81, 1.00] |
| t2_teacher_cleared | 0.993 [0.94, 1.00] | 1.000 [1.00, 1.00] | 0.881 [0.82, 0.94] | 0.703 [0.60, 0.91] | 0.997 [0.99, 1.00] | 0.904 [0.80, 0.98] |
| b_effnet_lite0 | 0.993 [0.94, 1.00] | 0.998 [0.99, 1.00] | 0.897 [0.86, 0.94] | 0.664 [0.54, 0.91] | 1.000 [1.00, 1.00] | 0.885 [0.75, 0.98] |
| b_mnv3_large | 0.993 [0.94, 1.00] | 1.000 [1.00, 1.00] | 0.909 [0.85, 0.96] | 0.674 [0.55, 0.92] | 1.000 [1.00, 1.00] | 0.923 [0.78, 1.00] |
| b_mnv4_medium | 0.993 [0.94, 1.00] | 0.999 [1.00, 1.00] | 0.885 [0.85, 0.93] | 0.672 [0.55, 0.90] | 1.000 [1.00, 1.00] | 0.885 [0.78, 0.98] |
| b_repvit_m09 | 0.993 [0.94, 1.00] | 0.999 [1.00, 1.00] | 0.902 [0.87, 0.94] | 0.722 [0.64, 0.90] | 0.986 [0.97, 1.00] | 0.923 [0.84, 0.98] |
| s1_student_kd_mixed | 1.000 [1.00, 1.00] | 1.000 [1.00, 1.00] | 0.889 [0.85, 0.93] | 0.645 [0.50, 0.93] | 0.997 [0.99, 1.00] | 0.827 [0.64, 0.98] |
| t1_teacher_mixed | 1.000 [1.00, 1.00] | 0.999 [1.00, 1.00] | 0.887 [0.84, 0.94] | 0.649 [0.51, 0.91] | 1.000 [1.00, 1.00] | 0.923 [0.78, 1.00] |
| c3_cleared_convnext | 0.980 [0.94, 1.00] | 0.995 [0.99, 1.00] | 0.876 [0.81, 0.94] | 0.691 [0.60, 0.88] | 0.983 [0.96, 1.00] | 0.788 [0.67, 0.90] |
| c4_cleared_edgenext | 1.000 [1.00, 1.00] | 0.998 [0.99, 1.00] | 0.888 [0.82, 0.95] | 0.676 [0.56, 0.91] | 0.979 [0.96, 1.00] | 0.923 [0.84, 0.98] |
| s3_student_convnext_kd_cleared | 0.987 [0.92, 1.00] | 0.999 [1.00, 1.00] | 0.903 [0.85, 0.95] | 0.632 [0.49, 0.91] | 0.990 [0.98, 1.00] | 0.942 [0.85, 1.00] |

### Table 3: the one table

| Variant | Data | License status | RSCD seq (mat/fric/uneven) | Cleared sets (mean of 6) | Score | Worst SYNTHETIC condition (mat/fric/uneven, RSCD seq) | Params M | Core ML MB | CPU ms (1 thread) |
|---|---|---|---|---|---|---|---|---|---|
| shipped | RSCD only (trained by WS5) | CC BY-NC, needs author permission for shipping | 0.856 / 0.703 / 0.676 | 0.613 | n/a | n/a | 2.82 | 5.68 | 14.1 |
| shipped-exactnorm | RSCD only (trained by WS5) | CC BY-NC, needs author permission for shipping | 0.881 / 0.720 / 0.716 | 0.604 | n/a | n/a | 2.82 | 5.68 | 14.1 |
| c1_cleared_only | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.714 / 0.511 / 0.251 | 0.882 | 0.623 | 0.67 / 0.49 / 0.20 | 2.82 | 5.68 | 14.1 |
| c2_cleared_light_aug | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.652 / 0.446 / 0.391 | 0.905 | 0.641 | 0.43 / 0.40 / 0.22 | 2.82 | 5.68 | 14.1 |
| m1_mixed | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.882 / 0.696 / 0.788 | 0.908 | 0.843 | 0.85 / 0.64 / 0.77 | 2.82 | 5.68 | 14.1 |
| m2_rscd_pretrain_finetune | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.887 / 0.705 / 0.787 | 0.908 | 0.850 | 0.86 / 0.61 / 0.78 | 2.82 | 5.68 | 14.1 |
| r1_rscd_only | RSCD only | CC BY-NC, needs author permission for shipping | 0.897 / 0.700 / 0.781 | 0.560 | 0.736 | 0.87 / 0.62 / 0.76 | 2.82 | 5.68 | 14.1 |
| b_convnext_atto | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.885 / 0.719 / 0.793 | 0.908 | 0.853 | 0.87 / 0.65 / 0.78 | 3.46 | 6.98 | 27.4 |
| b_edgenext_xxs | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.871 / 0.736 / 0.800 | 0.905 | 0.851 | 0.85 / 0.64 / 0.78 | 1.2 | 2.62 | 17.0 |
| s2_student_kd_cleared | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.780 / 0.535 / 0.475 | 0.915 | 0.700 | 0.77 / 0.53 / 0.48 | 2.82 | 5.68 | 14.1 |
| t2_teacher_cleared | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.787 / 0.513 / 0.403 | 0.913 | 0.689 | 0.78 / 0.49 / 0.38 | 20.51 | 40.93 | 115.7 |
| b_effnet_lite0 | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.914 / 0.716 / 0.794 | 0.906 | 0.851 | 0.88 / 0.60 / 0.77 | 3.7 | 7.42 | 30.9 |
| b_mnv3_large | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.911 / 0.732 / 0.793 | 0.917 | 0.859 | 0.89 / 0.66 / 0.77 | 4.53 | 9.14 | 23.3 |
| b_mnv4_medium | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.872 / 0.688 / 0.781 | 0.906 | 0.839 | 0.86 / 0.61 / 0.77 | 8.77 | 17.52 | 40.5 |
| b_repvit_m09 | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.925 / 0.709 / 0.798 | 0.921 | 0.861 | 0.89 / 0.64 / 0.78 | 4.82 | 9.78 | 87.1 |
| s1_student_kd_mixed | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.883 / 0.716 / 0.778 | 0.893 | 0.841 | 0.87 / 0.65 / 0.77 | 2.82 | 5.68 | 14.1 |
| t1_teacher_mixed | RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse | CC BY-NC, needs author permission for shipping | 0.906 / 0.764 / 0.813 | 0.910 | 0.866 | 0.89 / 0.67 / 0.79 | 20.51 | 40.93 | 115.7 |
| c3_cleared_convnext | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.750 / 0.521 / 0.217 | 0.885 | 0.643 | 0.67 / 0.51 / 0.16 | 3.46 | 6.98 | 27.4 |
| c4_cleared_edgenext | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.793 / 0.504 / 0.376 | 0.911 | 0.677 | 0.79 / 0.47 / 0.35 | 1.2 | 2.62 | 17.0 |
| s3_student_convnext_kd_cleared | RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD) | cleared data only | 0.820 / 0.521 / 0.373 | 0.909 | 0.687 | 0.81 / 0.50 / 0.33 | 3.46 | 6.98 | 27.4 |

### Table 4: the classes the app acts on (recall)

| Variant | water (seq) | water (days) | snow/ice (days) | severe (seq) | unpaved RTK held-out | unpaved RTK-Q | unpaved Seasons | unpaved Loudoun |
|---|---|---|---|---|---|---|---|---|
| shipped | 0.794 | n/a | n/a | 0.899 | 0.060 | 0.088 | 0.550 | 0.157 |
| shipped-exactnorm | 0.778 | n/a | n/a | 0.911 | 0.060 | 0.058 | 0.573 | 0.133 |
| c1_cleared_only | 0.000 | 0.000 | 0.000 | 0.823 | 0.980 | 0.977 | 0.821 | 0.988 |
| c2_cleared_light_aug | 0.000 | 0.000 | 0.000 | 0.418 | 1.000 | 0.975 | 0.688 | 0.994 |
| m1_mixed | 0.865 | 0.894 | 0.843 | 0.823 | 1.000 | 1.000 | 0.445 | 0.994 |
| m2_rscd_pretrain_finetune | 0.865 | 0.883 | 0.889 | 0.823 | 1.000 | 0.997 | 0.541 | 1.000 |
| r1_rscd_only | 0.887 | 0.881 | 0.842 | 0.785 | 0.220 | 0.083 | 0.342 | 0.036 |
| b_convnext_atto | 0.889 | 0.901 | 0.878 | 0.886 | 1.000 | 1.000 | 0.483 | 0.988 |
| b_edgenext_xxs | 0.884 | 0.898 | 0.868 | 0.861 | 1.000 | 1.000 | 0.432 | 1.000 |
| s2_student_kd_cleared | 0.000 | 0.000 | 0.000 | 0.722 | 0.980 | 0.997 | 0.658 | 0.994 |
| t2_teacher_cleared | 0.000 | 0.000 | 0.000 | 0.570 | 1.000 | 1.000 | 0.578 | 1.000 |
| b_effnet_lite0 | 0.908 | 0.902 | 0.911 | 0.848 | 1.000 | 1.000 | 0.507 | 1.000 |
| b_mnv3_large | 0.922 | 0.902 | 0.883 | 0.861 | 1.000 | 1.000 | 0.514 | 1.000 |
| b_mnv4_medium | 0.894 | 0.886 | 0.886 | 0.873 | 1.000 | 0.997 | 0.517 | 1.000 |
| b_repvit_m09 | 0.929 | 0.896 | 0.890 | 0.810 | 1.000 | 1.000 | 0.612 | 0.982 |
| s1_student_kd_mixed | 0.879 | 0.889 | 0.853 | 0.823 | 1.000 | 1.000 | 0.446 | 0.994 |
| t1_teacher_mixed | 0.868 | 0.891 | 0.904 | 0.899 | 1.000 | 1.000 | 0.470 | 1.000 |
| c3_cleared_convnext | 0.000 | 0.000 | 0.000 | 0.823 | 1.000 | 1.000 | 0.592 | 0.982 |
| c4_cleared_edgenext | 0.000 | 0.000 | 0.000 | 0.506 | 1.000 | 1.000 | 0.519 | 0.982 |
| s3_student_convnext_kd_cleared | 0.000 | 0.000 | 0.000 | 0.671 | 0.980 | 0.997 | 0.431 | 0.988 |

### Table 5: SYNTHETIC camera conditions on the RSCD sequences (accuracy; ops from ml/augment.py at strength 0.7)

| Variant | Head | Clean | Mean of 9 ops | Worst op | Worst accuracy |
|---|---|---|---|---|---|
| c1_cleared_only | material | 0.709 | 0.715 | glare | 0.672 |
| c1_cleared_only | friction | 0.508 | 0.512 | fog | 0.491 |
| c1_cleared_only | uneven | 0.237 | 0.261 | glare | 0.197 |
| c2_cleared_light_aug | material | 0.664 | 0.640 | low_light | 0.433 |
| c2_cleared_light_aug | friction | 0.433 | 0.433 | motion_blur | 0.398 |
| c2_cleared_light_aug | uneven | 0.386 | 0.346 | rain_streaks | 0.221 |
| m1_mixed | material | 0.877 | 0.874 | rain_streaks | 0.853 |
| m1_mixed | friction | 0.685 | 0.656 | fog | 0.637 |
| m1_mixed | uneven | 0.789 | 0.782 | low_light | 0.766 |
| m2_rscd_pretrain_finetune | material | 0.890 | 0.882 | low_light | 0.865 |
| m2_rscd_pretrain_finetune | friction | 0.690 | 0.656 | low_light | 0.613 |
| m2_rscd_pretrain_finetune | uneven | 0.781 | 0.790 | rain_streaks | 0.780 |
| r1_rscd_only | material | 0.898 | 0.890 | low_light | 0.872 |
| r1_rscd_only | friction | 0.678 | 0.655 | low_light | 0.624 |
| r1_rscd_only | uneven | 0.790 | 0.784 | low_light | 0.764 |
| b_convnext_atto | material | 0.883 | 0.881 | rain_streaks | 0.870 |
| b_convnext_atto | friction | 0.712 | 0.688 | jpeg | 0.649 |
| b_convnext_atto | uneven | 0.784 | 0.788 | dash_crop | 0.777 |
| b_edgenext_xxs | material | 0.873 | 0.868 | rain_streaks | 0.852 |
| b_edgenext_xxs | friction | 0.727 | 0.692 | fog | 0.642 |
| b_edgenext_xxs | uneven | 0.796 | 0.793 | motion_blur | 0.777 |
| s2_student_kd_cleared | material | 0.792 | 0.794 | dash_crop | 0.767 |
| s2_student_kd_cleared | friction | 0.534 | 0.540 | dash_crop | 0.526 |
| s2_student_kd_cleared | uneven | 0.484 | 0.505 | rain_streaks | 0.477 |
| t2_teacher_cleared | material | 0.799 | 0.799 | jpeg | 0.783 |
| t2_teacher_cleared | friction | 0.506 | 0.520 | dash_crop | 0.492 |
| t2_teacher_cleared | uneven | 0.409 | 0.432 | rain_streaks | 0.380 |
| b_effnet_lite0 | material | 0.912 | 0.903 | low_light | 0.884 |
| b_effnet_lite0 | friction | 0.704 | 0.669 | jpeg | 0.598 |
| b_effnet_lite0 | uneven | 0.794 | 0.793 | low_light | 0.774 |
| b_mnv3_large | material | 0.914 | 0.904 | low_light | 0.887 |
| b_mnv3_large | friction | 0.722 | 0.690 | jpeg | 0.656 |
| b_mnv3_large | uneven | 0.787 | 0.789 | motion_blur | 0.769 |
| b_mnv4_medium | material | 0.872 | 0.873 | rain_streaks | 0.863 |
| b_mnv4_medium | friction | 0.682 | 0.650 | fog | 0.613 |
| b_mnv4_medium | uneven | 0.768 | 0.775 | dash_crop | 0.765 |
| b_repvit_m09 | material | 0.919 | 0.906 | jpeg | 0.892 |
| b_repvit_m09 | friction | 0.701 | 0.672 | jpeg | 0.643 |
| b_repvit_m09 | uneven | 0.806 | 0.796 | low_light | 0.777 |
| s1_student_kd_mixed | material | 0.883 | 0.882 | motion_blur | 0.868 |
| s1_student_kd_mixed | friction | 0.702 | 0.673 | low_light | 0.651 |
| s1_student_kd_mixed | uneven | 0.774 | 0.786 | motion_blur | 0.771 |
| t1_teacher_mixed | material | 0.906 | 0.903 | motion_blur | 0.887 |
| t1_teacher_mixed | friction | 0.739 | 0.716 | fog | 0.665 |
| t1_teacher_mixed | uneven | 0.817 | 0.810 | low_light | 0.794 |
| c3_cleared_convnext | material | 0.751 | 0.748 | dash_crop | 0.673 |
| c3_cleared_convnext | friction | 0.520 | 0.529 | white_balance | 0.505 |
| c3_cleared_convnext | uneven | 0.204 | 0.234 | jpeg | 0.164 |
| c4_cleared_edgenext | material | 0.807 | 0.810 | low_light | 0.794 |
| c4_cleared_edgenext | friction | 0.483 | 0.498 | white_balance | 0.472 |
| c4_cleared_edgenext | uneven | 0.383 | 0.392 | low_light | 0.348 |
| s3_student_convnext_kd_cleared | material | 0.831 | 0.822 | fog | 0.806 |
| s3_student_convnext_kd_cleared | friction | 0.519 | 0.521 | fog | 0.504 |
| s3_student_convnext_kd_cleared | uneven | 0.382 | 0.394 | low_light | 0.331 |


## Calibration, abstaining and the app gate

Per-head temperatures were fitted on validation days and are applied inside the Core ML model (`ml/ws17/convert.py`), so the probabilities the app thresholds are the calibrated ones. Temperatures for the two wired models: best `[0.897, 0.917, 1.018]`, cleared `[1.012, 1.000, 0.939]` (material, friction, unevenness), i.e. both are already close to calibrated.

`DashAbstain.v2` stays at 0.55 per head. `ml/ws17/gate_replay.py` replays the app's six-frame consensus on the RSCD sequences (one stream per sequence and patch position; the sequences' frame rate is not the phone's 5 fps, so this shows how much smoothing helps, not what the phone does). From abstain 0 to 0.55 the accuracy of accepted readings moves by at most 2.6 points (the cleared model's unevenness, which accepts few frames) and no call's recall drops, so 0.55 sits in a flat region (at 0.65 the cleared model's accepted friction accuracy rises 4.8 points and the coverage of every head grows slightly):

| Model | Abstain | Accepted-reading coverage (material / friction / uneven) | Unpaved recall | Water or snow recall | Severe recall |
|---|---|---|---|---|---|
| shipped (exact normalization) | 0 | 0.82 / 0.22 / 0.19 | 0.62 | 0.29 | 0.00 |
| shipped (exact normalization) | 0.55 | 0.82 / 0.24 / 0.21 | 0.64 | 0.30 | 0.00 |
| best (`b_repvit_m09`) | 0 | 0.82 / 0.19 / 0.33 | 0.75 | 0.30 | 0.00 |
| best (`b_repvit_m09`) | 0.55 | 0.82 / 0.21 / 0.35 | 0.75 | 0.32 | 0.00 |
| cleared (`s2_student_kd_cleared`) | 0 | 0.81 / 0.13 / 0.06 | 0.26 | 0.00 | 0.01 |
| cleared (`s2_student_kd_cleared`) | 0.55 | 0.80 / 0.14 / 0.07 | 0.27 | 0.00 | 0.01 |

Two findings the gate replay adds. First, the app's four-of-six and 0.8 rules cut the best model's per-frame recall of water or snow (0.93) to about 0.3 and of severe unevenness (0.81) to zero, and the shipped model's the same way; the gate, not the model, is what limits those two calls. Changing the gate would move warnings, so it is outside this workstream. Second, the cleared-only model's unpaved recall through the gate is 0.26 on the RSCD sequences (Beijing roads it never saw), against 0.75 for the best model.

## Conversion and checks

- `ml/ws17/convert.py` normalizes per channel and applies the temperature inside the model; `ml/convert_coreml.py` (the older converter) now does per-channel normalization too, so `ml/check_coreml.py` agrees with the PyTorch checkpoint. The old package's single 1/(255*0.229) scale cost 1.7 to 4 accuracy points in `docs/results/ws17-error-analysis.md`.
- `ml/ws17/check_package.py` evaluates a converted package with `ml/coreml_ref.py` (torch, no Core ML runtime) and compares it with the checkpoint on 24 RTK-Q frames: best model max probability difference 0.0006 / 0.0144 / 0.0171 (material / friction / unevenness, 0 argmax flips; the Linux evaluator uses the package's fp16 constants), cleared model 0.0002 / 0.0005 / 0.0009 (0 flips). MobileNetV3-Large (the alternative) 0.0003 / 0.0033 / 0.0021 with one flip on a near-tie frame. This checks the conversion graph, not the Neural Engine.
- `ios/RydARTests/DashModelParityTests.swift` repeats the check on the macOS CI simulator against the bundled model and prints `DASH_MODEL_LATENCY` lines (CPU-only and default compute units). `tools/mac/checkpoint_parity.py` and `tools/mac/coremlbench` (WS19) do the same on a real Mac with the Neural Engine.
- Size and latency proxies are from `ml/ws17/model_cost.py` (Kaggle CPU, one thread, 224x224, median): MobileNetV4-Small 5.7 MB, 14 ms; EdgeNeXt-XXS 2.6 MB, 17 ms; MobileNetV3-Large 9.1 MB, 23 ms; ConvNeXt-Atto 7.0 MB, 27 ms; EfficientNet-Lite0 7.4 MB, 31 ms; MobileNetV4-Medium 17.5 MB, 41 ms; RepViT-M0.9 9.8 MB, 87 ms; EfficientNetV2-S (teachers) 40.9 MB, 116 ms. These are Linux CPU numbers and say nothing about the Neural Engine; WS19 measured 0.43 to 1.0 ms on the Neural Engine for WS17-sized architectures with random weights.

## How the numbers were produced

Test sets, none trained on and all cut by whole day, sequence or block: `rscd_testseq` (12 official RSCD sequences, 2,880 patches), `rscd_test_days` (9 held-out RSCD capture days, 10,966 images, capped at 500 per class), `rtk_heldout` (151 frames in held-out blocks), `rtkq_test` (1,875 frames, 14 blocks; unevenness is a quality-class proxy), `seasons_test` (1,388 images, 26 groups), `cycling_test` (Loudoun gravel, 286 stills, 8 blocks), `wadverse_test` (67 frames, 7 sequences; dry versus wet only). The shipped model is scored on the same sequences and cleared sets with `ml/ws17/predict.py`. 95% intervals resample whole groups (500 resamples). The selection rule and the score are in `ml/ws17/report.py`'s docstring and were fixed before the tables were read; the score is computed on the test sets, so the "best" labels carry selection bias that the near ties above make visible.

Training used the datasets in `docs/results/ws17-datasets.md`: RSCD train days (77,949 images, capped at 3,500 per class), RTK (550 frames), RTK-Q (4,108), Seasons (2,675), Loudoun (1,171), weather-adverse (254). Sampler `dataset_balanced` for every mixed or cleared run, RSCD weighted 3.0 and weather-adverse 0.3 in the mixes. EMA 0.999, label smoothing 0.1, strong GPU augmentation unless noted.

Runs (Kaggle kernels under user aravhawk, T4, torch 2.11.0, timm 1.0.30, Python 3.13, seed 17):

| Kernel | Commit | Variants |
|---|---|---|
| rydar-ws17-a1 | 57d8a13 | r1_rscd_only, m2_rscd_pretrain_finetune |
| rydar-ws17-a2 | 57d8a13 | c1_cleared_only, c2_cleared_light_aug, m1_mixed |
| rydar-ws17-b1 | 024609e | b_mnv4_medium, b_effnet_lite0, b_mnv3_large, b_repvit_m09, t1_teacher_mixed, s1_student_kd_mixed |
| rydar-ws17-b2 | 024609e | b_convnext_atto, b_edgenext_xxs, t2_teacher_cleared, s2_student_kd_cleared |
| rydar-ws17-c1 | f7349a5 | c3_cleared_convnext, c4_cleared_edgenext, t2_teacher_cleared (rerun; reproduced b2's numbers exactly), s3_student_convnext_kd_cleared |

Reproduce:

```
python3 ml/ws17/build_kernel.py --sha <commit> --extra="--only <variants>" --out kernel.py   # paste into a Kaggle script kernel, GPU and Internet on
python3 ml/ws17/kaggle_run.py --work <dir> --out <dir> --only <variants>                       # what the kernel runs
python3 ml/ws17/compare.py --runs <out dir> [--runs ...] --out compare.json                    # accuracy, CIs, recalls, synthetic slices
python3 ml/ws17/report.py --compare compare.json ... --cost cost.json --out docs/results/ws17-dash-model
python3 ml/ws17/convert.py <checkpoint.pt> RoadSurfaceV2.mlpackage --license "<text>"
python3 ml/ws17/check_package.py RoadSurfaceV2.mlpackage <checkpoint.pt> --manifest <test manifest>
```

## Not measured, and risks

- Real Arkansas roads, night, rain on glass, and snow on a phone camera: none of it is in the test sets. SYNTHETIC rows show sensitivity to nine camera effects, not recorded weather.
- Seasons is hard for every model (material 0.63 to 0.72) and unpaved recall there is 0.43 to 0.82. RTK and RTK-Q material are near ceiling for every mixed model, so they say little beyond "this domain is learned".
- Weather-adverse has 67 test frames from 7 sequences, so its intervals are wide. RTK held-out has 151 frames from 4 blocks, so its intervals are wide too.
- One seed per variant. The spread among the mixed models (0.839 to 0.866) is probably seed-sized.
- Water, snow/ice and severe unevenness are caught by the best model per frame but almost never pass the app gate (recall about 0.3 and 0.0). This is a property of the gate that the new model does not change.
- The cleared-only model has no water or snow/ice knowledge at all. A better cleared model needs cleared water and snow data; the best lead is the IEEE DataPort "Road Surface Recognition Image" set (CC BY on its page), not downloaded here.
- The wired RepViT model's conversion error (0.017) is about ten times that of the other candidates; the Mac check should confirm it before release.
