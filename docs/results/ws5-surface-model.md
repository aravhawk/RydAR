# WS5: road-surface model generalization, real GPU run

> **Research-only.** RSCD is licensed CC BY-NC by its authors (docs/results/ws5-dataset-licenses.md), so these checkpoints must not ship in the app. **None of this is an Arkansas result**: no labeled Arkansas data exists yet. Test sets are other *days* in the same Beijing data, other *months* (the 12 official test sequences), and a different country (RTK, Brazil).

## Setup

GPU Tesla T4, torch 2.11.0+cu130, timm 1.0.30, Python 3.13.16. Kernel: https://www.kaggle.com/code/aravhawk/rydar-surface-train-20ep. Total 230 min (data prep 4 min). Seed 17, one training run per experiment.

Data (from `data_report.json`):

- RSCD zip 6,043,496,636 bytes, 370,151 train-set images over 62 days; days split 44 train / 9 validation / 9 test (split seed 31263, full-size shares {'train': 247656, 'val': 53512, 'test': 68983}).
- Sampled (per-class caps {'train': 3500, 'val': 300, 'test': 500}): train 77,949, validation 7,462, test-days 10,966 images.
- Official test sequences: 12 sequences, 2,880 patches, dates 20220615, 20220627, 20220628, 20220705; later than every training day: True.
- RTK: 701 images; train 550, held-out blocks 151 (4 blocks).

Training: epochs 20 (e4: RTK is tiny, more epochs), Adam 1e-3, cosine, fp16, batch 128. Checkpoint = best epoch on day-held-out validation (e4: last epoch).

## A. Held-out RSCD days

Whole capture days never used for training or checkpoint choice. Same country, cars, and cameras as training. CIs resample days.

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 9725 | 0.906 [0.858, 0.975] | 0.692 | 0.883 [0.733, 0.961] | 0.073 [0.017, 0.112] |
| e1 RSCD, no aug | friction | 10966 | 0.802 [0.756, 0.865] | 0.317 | 0.811 [0.649, 0.846] | 0.146 [0.091, 0.185] |
| e1 RSCD, no aug | uneven | 6725 | 0.772 [0.736, 0.822] | 0.446 | 0.746 [0.669, 0.809] | 0.176 [0.133, 0.207] |
| e2 RSCD, strong aug | material | 9725 | 0.906 [0.870, 0.967] | 0.692 | 0.885 [0.708, 0.911] | 0.061 [0.018, 0.088] |
| e2 RSCD, strong aug | friction | 10966 | 0.785 [0.721, 0.867] | 0.317 | 0.798 [0.640, 0.828] | 0.122 [0.056, 0.179] |
| e2 RSCD, strong aug | uneven | 6725 | 0.793 [0.760, 0.843] | 0.446 | 0.772 [0.702, 0.829] | 0.134 [0.098, 0.164] |
| e3 RSCD+RTK, strong aug | material | 9725 | 0.904 [0.879, 0.951] | 0.692 | 0.885 [0.639, 0.905] | 0.040 [0.014, 0.054] |
| e3 RSCD+RTK, strong aug | friction | 10966 | 0.769 [0.673, 0.845] | 0.317 | 0.783 [0.610, 0.825] | 0.117 [0.051, 0.194] |
| e3 RSCD+RTK, strong aug | uneven | 6725 | 0.800 [0.773, 0.843] | 0.446 | 0.782 [0.704, 0.833] | 0.096 [0.071, 0.113] |
| e4 RTK only (material head only) | material | 9725 | 0.566 [0.345, 0.719] | 0.692 | 0.527 [0.311, 0.631] | 0.274 [0.149, 0.450] |

## B. Official RSCD test sequences

12 sequences from June to July 2022, after every training day. CIs resample sequences (12, so wide).

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 2880 | 0.872 [0.748, 0.966] | 0.793 | 0.763 [0.574, 0.861] | 0.107 [0.024, 0.220] |
| e1 RSCD, no aug | friction | 2880 | 0.721 [0.660, 0.785] | 0.450 | 0.725 [0.648, 0.776] | 0.202 [0.149, 0.254] |
| e1 RSCD, no aug | uneven | 2284 | 0.811 [0.725, 0.888] | 0.753 | 0.632 [0.554, 0.693] | 0.150 [0.087, 0.227] |
| e2 RSCD, strong aug | material | 2880 | 0.918 [0.861, 0.965] | 0.793 | 0.867 [0.806, 0.884] | 0.052 [0.020, 0.090] |
| e2 RSCD, strong aug | friction | 2880 | 0.693 [0.634, 0.762] | 0.450 | 0.702 [0.627, 0.756] | 0.178 [0.119, 0.232] |
| e2 RSCD, strong aug | uneven | 2284 | 0.802 [0.730, 0.880] | 0.753 | 0.634 [0.536, 0.709] | 0.122 [0.069, 0.173] |
| e3 RSCD+RTK, strong aug | material | 2880 | 0.907 [0.848, 0.957] | 0.793 | 0.851 [0.779, 0.871] | 0.039 [0.014, 0.072] |
| e3 RSCD+RTK, strong aug | friction | 2880 | 0.667 [0.597, 0.739] | 0.450 | 0.674 [0.593, 0.736] | 0.159 [0.103, 0.216] |
| e3 RSCD+RTK, strong aug | uneven | 2284 | 0.795 [0.724, 0.870] | 0.753 | 0.628 [0.543, 0.697] | 0.093 [0.052, 0.135] |
| e4 RTK only (material head only) | material | 2880 | 0.592 [0.467, 0.716] | 0.793 | 0.532 [0.393, 0.644] | 0.196 [0.112, 0.292] |

Reference, the shipped model on the same 12 sequences (`ml/sequence-test.json`, argmax accuracy, no CI): material 0.879, friction 0.717, uneven 0.705. It trained on a random 90% of train-set folders, so its leakage differs from these day-split runs; compare with care.

## C1. Cross-dataset, RSCD (Beijing) to RTK (Brazil), zero-shot

Models that never saw RTK, scored on all 701 RTK images (material head only; RTK has no friction or unevenness labels). Label source differs (segmentation mask, not a crop label) and RTK is daytime and clear only. CIs resample 50-frame blocks.

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 701 | 0.725 [0.549, 0.887] | 0.715 | 0.470 [0.383, 0.561] | 0.269 [0.109, 0.443] |
| e2 RSCD, strong aug | material | 701 | 0.750 [0.595, 0.897] | 0.715 | 0.540 [0.437, 0.613] | 0.226 [0.091, 0.368] |

## C2. RTK held-out blocks

Whole 50-frame blocks held out of RTK training. They share routes with RTK train blocks, so this is weaker than C1. Models e1 and e2 never saw RTK here.

| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|---|---|
| e1 RSCD, no aug | material | 151 | 0.722 [0.275, 1.000] | 0.669 | 0.552 [0.273, 1.000] | 0.275 [0.000, 0.718] |
| e2 RSCD, strong aug | material | 151 | 0.742 [0.314, 1.000] | 0.669 | 0.599 [0.309, 1.000] | 0.220 [0.005, 0.594] |
| e3 RSCD+RTK, strong aug | material | 151 | 0.993 [0.943, 1.000] | 0.669 | 0.993 [0.868, 1.000] | 0.006 [0.001, 0.056] |
| e4 RTK only (material head only) | material | 151 | 0.974 [0.941, 1.000] | 0.669 | 0.970 [0.847, 1.000] | 0.021 [0.005, 0.067] |

C3 is the reverse direction: e4 trained on RTK only and scored on RSCD, in tables A and B above (material head only; its friction and unevenness heads are untrained and not reported).

## D. Per-condition breakdown (held-out days)

Clock period is the time in the file name (08-16 day, 06-07 and 17-19 dawn/dusk, otherwise night); it is a proxy for light, not a measured light level. Folder is the RSCD class.

### e1 RSCD, no aug: by clock period

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dawn_dusk | 1752 | 0.935 | 0.776 | 0.614 |
| day | 4444 | 0.970 | 0.845 | 0.809 |
| night | 4770 | 0.837 | 0.770 | 0.834 |

### e2 RSCD, strong aug: by clock period

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dawn_dusk | 1752 | 0.923 | 0.772 | 0.611 |
| day | 4444 | 0.935 | 0.808 | 0.837 |
| night | 4770 | 0.874 | 0.767 | 0.864 |

### e2: by RSCD class folder

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dry_asphalt_severe | 112 | 1.000 | 0.812 | 0.491 |
| dry_asphalt_slight | 500 | 0.998 | 0.532 | 0.886 |
| dry_asphalt_smooth | 500 | 0.956 | 0.720 | 0.670 |
| dry_concrete_severe | 300 | 0.997 | 0.790 | 0.940 |
| dry_concrete_slight | 380 | 0.945 | 0.845 | 0.511 |
| dry_concrete_smooth | 500 | 0.994 | 0.826 | 0.966 |
| dry_gravel | 500 | 0.872 | 0.976 | n/a |
| dry_mud | 500 | 0.756 | 0.926 | n/a |
| fresh_snow | 430 | n/a | 0.944 | n/a |
| ice | 311 | n/a | 0.717 | n/a |
| melted_snow | 500 | n/a | 0.924 | n/a |
| water_asphalt_severe | 297 | 0.929 | 0.630 | 0.747 |
| water_asphalt_slight | 143 | 0.951 | 0.825 | 0.608 |
| water_asphalt_smooth | 500 | 0.974 | 0.772 | 0.930 |
| water_concrete_severe | 463 | 0.907 | 0.961 | 0.518 |
| water_concrete_slight | 53 | 0.774 | 0.943 | 0.283 |
| water_concrete_smooth | 500 | 0.968 | 0.914 | 0.942 |
| water_gravel | 500 | 0.602 | 0.936 | n/a |
| water_mud | 500 | 0.592 | 0.880 | n/a |
| wet_asphalt_severe | 398 | 0.987 | 0.779 | 0.691 |
| wet_asphalt_slight | 500 | 0.994 | 0.712 | 0.924 |
| wet_asphalt_smooth | 500 | 0.960 | 0.866 | 0.934 |
| wet_concrete_severe | 500 | 0.958 | 0.690 | 0.628 |
| wet_concrete_slight | 79 | 0.937 | 0.582 | 0.392 |
| wet_concrete_smooth | 500 | 0.992 | 0.580 | 0.984 |
| wet_gravel | 500 | 0.922 | 0.736 | n/a |
| wet_mud | 500 | 0.866 | 0.348 | n/a |

### e2: official test sequences by clock period

| Value | frames | material acc | friction acc | uneven acc |
|---|---|---|---|---|
| dawn_dusk | 720 | 0.983 | 0.671 | 0.887 |
| day | 2160 | 0.896 | 0.700 | 0.762 |

## E. Synthetic corruption check

SYNTHETIC corruptions on held-out images. Not a road test. Not Arkansas. 1500 held-out-day images, one augmenter op at strength 0.7. Mean of three head accuracies. Models trained with the augmenter are favored by construction.

| Condition | e1_rscd_noaug | e2_rscd_strongaug | e3_rscd_rtk_strong |
|---|---|---|---|
| clean | 0.820 | 0.829 | 0.831 |
| dash_crop | 0.791 | 0.827 | 0.825 |
| rolling_exposure | 0.803 | 0.830 | 0.825 |
| white_balance | 0.734 | 0.827 | 0.827 |
| fog | 0.712 | 0.818 | 0.814 |
| rain_streaks | 0.705 | 0.813 | 0.820 |
| glare | 0.702 | 0.815 | 0.812 |
| low_light | 0.677 | 0.816 | 0.806 |
| motion_blur | 0.745 | 0.816 | 0.807 |
| jpeg | 0.795 | 0.825 | 0.821 |

## F. Training curves (validation mean accuracy over heads, day-held-out validation)

| Epoch | e1 RSCD, no aug | e2 RSCD, strong aug | e3 RSCD+RTK, strong aug | e4 RTK only (material head only) |
|---|---|---|---|---|
| 1 | 0.780 | 0.728 | 0.660 | 0.422 |
| 2 | 0.783 | 0.703 | 0.757 | 0.445 |
| 3 | 0.800 | 0.786 | 0.738 | 0.445 |
| 4 | 0.810 | 0.796 | 0.767 | 0.417 |
| 5 | 0.815 | 0.794 | 0.775 | 0.449 |
| 6 | 0.817 | 0.805 | 0.774 | 0.405 |
| 7 | 0.828 | 0.819 | 0.789 | 0.382 |
| 8 | 0.836 | 0.811 | 0.802 | 0.390 |
| 9 | 0.834 | 0.810 | 0.805 | 0.322 |
| 10 | 0.829 | 0.826 | 0.811 | 0.328 |
| 11 | 0.833 | 0.836 | 0.818 | 0.350 |
| 12 | 0.836 | 0.835 | 0.819 | 0.444 |
| 13 | 0.847 | 0.841 | 0.826 | 0.388 |
| 14 | 0.854 | 0.840 | 0.824 | 0.366 |
| 15 | 0.850 | 0.837 | 0.829 | 0.378 |
| 16 | 0.845 | 0.840 | 0.832 | 0.370 |
| 17 | 0.845 | 0.842 | 0.835 | 0.395 |
| 18 | 0.845 | 0.840 | 0.838 | 0.339 |
| 19 | 0.850 | 0.843 | 0.837 | 0.331 |
| 20 | 0.849 | 0.843 | 0.839 | 0.355 |
| 21 |  |  |  | 0.377 |
| 22 |  |  |  | 0.379 |
| 23 |  |  |  | 0.371 |
| 24 |  |  |  | 0.367 |
| 25 |  |  |  | 0.359 |
| 26 |  |  |  | 0.356 |
| 27 |  |  |  | 0.356 |
| 28 |  |  |  | 0.360 |
| 29 |  |  |  | 0.355 |
| 30 |  |  |  | 0.360 |

## Pipeline check

The earlier CPU smoke test (small subset, random-ish splits) is kept only as a pipeline check in docs/results/ws5-smoke-test.md. Its numbers are not model quality.

## Reproduce

See ml/kaggle/README.md. Summary: `python3 ml/kaggle/build_script.py`, run the script on a Kaggle T4 with Internet on, download the output, then `python3 ml/kaggle/summarize.py --run <output folder> --out docs/results/ws5-surface-model`.

