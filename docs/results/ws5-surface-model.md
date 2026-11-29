# WS5: road-surface model generalization, real GPU run

> **Research-only.** RSCD is licensed CC BY-NC by its authors (docs/results/ws5-dataset-licenses.md), so these checkpoints must not ship in the app. **None of this is an Arkansas result**: no labeled Arkansas data exists yet. Test sets are other *days* in the same Beijing data, other *months* (the 12 official test sequences), and a different country (RTK, Brazil).

## Setup

GPU Tesla T4, torch 2.11.0+cu130, timm 1.0.30, Python 3.13.16. Kernel: https://www.kaggle.com/code/aravhawk/rydar-surface-train. Total 107 min (data prep 9 min). Seed 17, one training run per experiment.

Data (from `data_report.json`):

- RSCD zip 6,043,496,636 bytes, 370,151 train-set images over 62 days; days split 44 train / 9 validation / 9 test (split seed 31263, full-size shares {'train': 247656, 'val': 53512, 'test': 68983}).
- Sampled (per-class caps {'train': 3500, 'val': 300, 'test': 500}): train 77,949, validation 7,462, test-days 10,966 images.
- Official test sequences: 12 sequences, 2,880 patches, dates 20220615, 20220627, 20220628, 20220705; later than every training day: True.
- RTK: 701 images; train 550, held-out blocks 151 (4 blocks).

Training: epochs 8 (e4: RTK is tiny, more epochs), Adam 1e-3, cosine, fp16, batch 128. Checkpoint = best epoch on day-held-out validation (e4: last epoch).

## A. Held-out RSCD days

Whole capture days never used for training or checkpoint choice. Same country, cars, and cameras as training. CIs resample days.

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 9725 | 0.890 [0.842, 0.974] | 0.692 | 0.862 [0.733, 0.917] | 0.081 [0.016, 0.120] |
| e1 RSCD, no aug | friction | 10966 | 0.809 [0.767, 0.880] | 0.317 | 0.820 [0.669, 0.846] | 0.129 [0.067, 0.169] |
| e1 RSCD, no aug | uneven | 6725 | 0.786 [0.740, 0.865] | 0.446 | 0.765 [0.699, 0.854] | 0.155 [0.086, 0.197] |
| e2 RSCD, strong aug | material | 9725 | 0.908 [0.887, 0.952] | 0.692 | 0.890 [0.655, 0.925] | 0.041 [0.015, 0.057] |
| e2 RSCD, strong aug | friction | 10966 | 0.772 [0.666, 0.848] | 0.317 | 0.786 [0.611, 0.834] | 0.102 [0.045, 0.188] |
| e2 RSCD, strong aug | uneven | 6725 | 0.785 [0.738, 0.854] | 0.446 | 0.764 [0.669, 0.844] | 0.098 [0.046, 0.133] |
| e3 RSCD+RTK, strong aug | material | 9725 | 0.895 [0.864, 0.929] | 0.692 | 0.877 [0.591, 0.895] | 0.020 [0.012, 0.040] |
| e3 RSCD+RTK, strong aug | friction | 10966 | 0.750 [0.619, 0.831] | 0.317 | 0.760 [0.576, 0.818] | 0.091 [0.035, 0.197] |
| e3 RSCD+RTK, strong aug | uneven | 6725 | 0.754 [0.709, 0.823] | 0.446 | 0.733 [0.641, 0.810] | 0.100 [0.054, 0.130] |
| e4 RTK only (material head only) | material | 9725 | 0.636 [0.446, 0.801] | 0.692 | 0.521 [0.354, 0.593] | 0.251 [0.080, 0.441] |

## B. Official RSCD test sequences

12 sequences from June to July 2022, after every training day. CIs resample sequences (12, so wide).

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 2880 | 0.855 [0.726, 0.947] | 0.793 | 0.734 [0.484, 0.822] | 0.121 [0.038, 0.247] |
| e1 RSCD, no aug | friction | 2880 | 0.737 [0.686, 0.796] | 0.450 | 0.741 [0.678, 0.784] | 0.166 [0.120, 0.208] |
| e1 RSCD, no aug | uneven | 2284 | 0.809 [0.731, 0.886] | 0.753 | 0.649 [0.557, 0.714] | 0.145 [0.082, 0.213] |
| e2 RSCD, strong aug | material | 2880 | 0.908 [0.851, 0.956] | 0.793 | 0.854 [0.759, 0.891] | 0.038 [0.015, 0.071] |
| e2 RSCD, strong aug | friction | 2880 | 0.666 [0.598, 0.746] | 0.450 | 0.678 [0.599, 0.747] | 0.151 [0.089, 0.212] |
| e2 RSCD, strong aug | uneven | 2284 | 0.798 [0.734, 0.871] | 0.753 | 0.642 [0.553, 0.706] | 0.074 [0.044, 0.105] |
| e3 RSCD+RTK, strong aug | material | 2880 | 0.900 [0.856, 0.938] | 0.793 | 0.852 [0.734, 0.888] | 0.019 [0.012, 0.042] |
| e3 RSCD+RTK, strong aug | friction | 2880 | 0.617 [0.524, 0.704] | 0.450 | 0.633 [0.540, 0.699] | 0.165 [0.093, 0.247] |
| e3 RSCD+RTK, strong aug | uneven | 2284 | 0.800 [0.733, 0.878] | 0.753 | 0.632 [0.545, 0.697] | 0.061 [0.033, 0.095] |
| e4 RTK only (material head only) | material | 2880 | 0.639 [0.523, 0.765] | 0.793 | 0.481 [0.406, 0.541] | 0.214 [0.105, 0.331] |

Reference, the shipped model on the same 12 sequences (`ml/sequence-test.json`, argmax accuracy, no CI): material 0.879, friction 0.717, uneven 0.705. It trained on a random 90% of train-set folders, so its leakage differs from these day-split runs; compare with care.

## C1. Cross-dataset, RSCD (Beijing) to RTK (Brazil), zero-shot

Models that never saw RTK, scored on all 701 RTK images (material head only; RTK has no friction or unevenness labels). Label source differs (segmentation mask, not a crop label) and RTK is daytime and clear only. CIs resample 50-frame blocks.

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 701 | 0.716 [0.542, 0.877] | 0.715 | 0.462 [0.379, 0.544] | 0.268 [0.113, 0.442] |
| e2 RSCD, strong aug | material | 701 | 0.783 [0.640, 0.917] | 0.715 | 0.628 [0.519, 0.736] | 0.165 [0.060, 0.282] |

## C2. RTK held-out blocks

Whole 50-frame blocks held out of RTK training. They share routes with RTK train blocks, so this is weaker than C1. Models e1 and e2 never saw RTK here.

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 151 | 0.715 [0.255, 1.000] | 0.669 | 0.535 [0.255, 1.000] | 0.278 [0.000, 0.724] |
| e2 RSCD, strong aug | material | 151 | 0.781 [0.451, 1.000] | 0.669 | 0.684 [0.424, 1.000] | 0.154 [0.003, 0.379] |
| e3 RSCD+RTK, strong aug | material | 151 | 0.993 [0.980, 1.000] | 0.669 | 0.992 [0.939, 1.000] | 0.007 [0.001, 0.030] |
| e4 RTK only (material head only) | material | 151 | 0.967 [0.941, 1.000] | 0.669 | 0.963 [0.847, 1.000] | 0.027 [0.014, 0.061] |

C3 is the reverse direction: e4 trained on RTK only and scored on RSCD, in tables A and B above (material head only; its friction and unevenness heads are untrained and not reported).

## D. Per-condition breakdown (held-out days)

Clock period is the time in the file name (08-16 day, 06-07 and 17-19 dawn/dusk, otherwise night); it is a proxy for light, not a measured light level. Folder is the RSCD class.

### e1 RSCD, no aug: by clock period

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dawn_dusk | 1752 | 0.933 | 0.817 | 0.606 |
| day | 4444 | 0.937 | 0.848 | 0.824 |
| night | 4770 | 0.831 | 0.770 | 0.862 |

### e2 RSCD, strong aug: by clock period

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dawn_dusk | 1752 | 0.894 | 0.758 | 0.612 |
| day | 4444 | 0.947 | 0.797 | 0.835 |
| night | 4770 | 0.879 | 0.754 | 0.842 |

### e2: by RSCD class folder

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dry_asphalt_severe | 112 | 0.991 | 0.714 | 0.518 |
| dry_asphalt_slight | 500 | 1.000 | 0.416 | 0.902 |
| dry_asphalt_smooth | 500 | 0.912 | 0.736 | 0.596 |
| dry_concrete_severe | 300 | 0.987 | 0.753 | 0.937 |
| dry_concrete_slight | 380 | 0.926 | 0.792 | 0.447 |
| dry_concrete_smooth | 500 | 0.986 | 0.798 | 0.966 |
| dry_gravel | 500 | 0.884 | 0.972 | n/a |
| dry_mud | 500 | 0.890 | 0.894 | n/a |
| fresh_snow | 430 | n/a | 0.963 | n/a |
| ice | 311 | n/a | 0.678 | n/a |
| melted_snow | 500 | n/a | 0.928 | n/a |
| water_asphalt_severe | 297 | 0.859 | 0.694 | 0.737 |
| water_asphalt_slight | 143 | 0.888 | 0.818 | 0.580 |
| water_asphalt_smooth | 500 | 0.972 | 0.830 | 0.932 |
| water_concrete_severe | 463 | 0.886 | 0.950 | 0.533 |
| water_concrete_slight | 53 | 0.811 | 1.000 | 0.358 |
| water_concrete_smooth | 500 | 0.956 | 0.912 | 0.900 |
| water_gravel | 500 | 0.682 | 0.932 | n/a |
| water_mud | 500 | 0.640 | 0.876 | n/a |
| wet_asphalt_severe | 398 | 0.960 | 0.495 | 0.761 |
| wet_asphalt_slight | 500 | 0.984 | 0.774 | 0.938 |
| wet_asphalt_smooth | 500 | 0.938 | 0.866 | 0.926 |
| wet_concrete_severe | 500 | 0.948 | 0.724 | 0.580 |
| wet_concrete_slight | 79 | 0.899 | 0.544 | 0.494 |
| wet_concrete_smooth | 500 | 0.994 | 0.518 | 0.974 |
| wet_gravel | 500 | 0.926 | 0.784 | n/a |
| wet_mud | 500 | 0.860 | 0.396 | n/a |

### e2: official test sequences by clock period

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dawn_dusk | 720 | 0.978 | 0.647 | 0.887 |
| day | 2160 | 0.885 | 0.673 | 0.757 |

## E. Synthetic corruption check

SYNTHETIC corruptions on held-out images. Not a road test. Not Arkansas. 1500 held-out-day images, one augmenter op at strength 0.7. Mean of three head accuracies. Models trained with the augmenter are favored by construction.

| Condition | e1_rscd_noaug | e2_rscd_strongaug | e3_rscd_rtk_strong |
|---|---|---|---|
| clean | 0.819 | 0.826 | 0.804 |
| dash_crop | 0.794 | 0.815 | 0.794 |
| rolling_exposure | 0.810 | 0.823 | 0.803 |
| white_balance | 0.744 | 0.823 | 0.799 |
| fog | 0.708 | 0.810 | 0.795 |
| rain_streaks | 0.716 | 0.822 | 0.787 |
| glare | 0.717 | 0.810 | 0.786 |
| low_light | 0.700 | 0.805 | 0.791 |
| motion_blur | 0.737 | 0.811 | 0.782 |
| jpeg | 0.802 | 0.825 | 0.803 |

## F. Training curves (validation mean accuracy over heads, day-held-out validation)

| Epoch | e1 RSCD, no aug | e2 RSCD, strong aug | e3 RSCD+RTK, strong aug | e4 RTK only (material head only) |
|---|---|---|---|---|
| 1 | 0.780 | 0.718 | 0.698 | 0.372 |
| 2 | 0.799 | 0.762 | 0.723 | 0.400 |
| 3 | 0.812 | 0.799 | 0.755 | 0.316 |
| 4 | 0.826 | 0.802 | 0.769 | 0.346 |
| 5 | 0.835 | 0.824 | 0.770 | 0.326 |
| 6 | 0.840 | 0.829 | 0.803 | 0.340 |
| 7 | 0.845 | 0.833 | 0.823 | 0.357 |
| 8 | 0.854 | 0.839 | 0.824 | 0.319 |
| 9 |  |  |  | 0.341 |
| 10 |  |  |  | 0.347 |
| 11 |  |  |  | 0.375 |
| 12 |  |  |  | 0.376 |
| 13 |  |  |  | 0.342 |
| 14 |  |  |  | 0.346 |
| 15 |  |  |  | 0.354 |
| 16 |  |  |  | 0.356 |
| 17 |  |  |  | 0.355 |
| 18 |  |  |  | 0.364 |
| 19 |  |  |  | 0.367 |
| 20 |  |  |  | 0.367 |
| 21 |  |  |  | 0.370 |
| 22 |  |  |  | 0.360 |
| 23 |  |  |  | 0.353 |
| 24 |  |  |  | 0.360 |
| 25 |  |  |  | 0.366 |
| 26 |  |  |  | 0.369 |
| 27 |  |  |  | 0.369 |
| 28 |  |  |  | 0.369 |
| 29 |  |  |  | 0.366 |
| 30 |  |  |  | 0.367 |

## Pipeline check

The earlier CPU smoke test (small subset, random-ish splits) is kept only as a pipeline check in docs/results/ws5-smoke-test.md. Its numbers are not model quality.

## Reproduce

See ml/kaggle/README.md. Summary: `python3 ml/kaggle/build_script.py`, run the script on a Kaggle T4 with Internet on, download the output, then `python3 ml/kaggle/summarize.py --run <output folder> --out docs/results/ws5-surface-model`.

