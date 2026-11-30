# WS17 error analysis: the shipped dash model and e1-e4

## What this is

Error analysis of the shipped `ios/RydAR/RoadSurface.mlpackage` and of this branch's earlier RSCD models (e1-e4 from the WS5 20-epoch Kaggle run) before any fix. The shipped checkpoint is not in the repo, so the package itself is scored on Linux: `ml/coreml_ref.py` evaluates the package's MIL program (46 convolutions, ReLU, hard-swish head, three softmax heads) with torch. Check that this reproduces the shipped model: with exact per-channel normalization it gives 0.881 / 0.720 / 0.716 (material / friction / uneven) on the 12 RSCD test sequences against the recorded PyTorch checkpoint scores in `ml/sequence-test.json` of 0.879 / 0.717 / 0.705 (the small gap is fp16 weights and PIL versus Vision resizing).

Test data is only what is fair for the shipped model: the 12 official RSCD test sequences (never trained on; research-only data, Beijing, June-July 2022) and RTK (Brazil, CC BY 4.0, never seen by the shipped model or e1/e2). The shipped model trained on a random 90 percent of RSCD folders, so RSCD test-day images would be a home game and are not used here. **None of this is Arkansas; no labeled Arkansas data exists.** Cells marked SYNTHETIC are camera effects from `ml/augment.py`, not recorded weather.

## Findings, in order of how much they matter

1. **The deployed package loses accuracy to a conversion bug.** `ml/convert_coreml.py` gave the package one image scale for all channels (1/(255*0.229)) while training divided by 0.229, 0.224 and 0.225. Feeding the same weights exact per-channel normalization lifts the sequences from 0.856 / 0.703 / 0.676 to 0.881 / 0.720 / 0.716, i.e. +2.5, +1.7 and +4.0 points, with no retraining. The new converter (`ml/ws17/convert.py`) normalizes per channel inside the model.
2. **The shipped model almost never recognizes unpaved roads it has not seen.** On RTK it finds 7 of 200 unpaved images (recall 0.035) and 2 of 501 paved ones were called unpaved. The RSCD-trained e1 and e2 are no better (0.055 and 0.130 recall on the same images). The same networks do far better on the RSCD sequences (shipped unpaved recall 0.775, e2 0.727), so the gap is the Beijing-to-Brazil shift, not the head. This is the largest gap in the data and the one cleared data (RTK is CC BY) can address directly.
3. **Material accuracy swings by drive.** Per sequence the shipped model ranges from 0.554 to 1.000 (sequences 6, 7 and 11 are 0.55, 0.75 and 0.58). It reads 0.979 on the dawn/dusk sequences and 0.814 on the daytime ones; the sequences differ in more than light, so this is a pointer, not a cause. Patch position (near versus far rows, a proxy for crop and mount angle) moves material by up to 8 points (0.828 to 0.908) with no clean near-versus-far pattern.
4. **Unevenness is below the always-smooth rate.** The shipped head scores 0.676 on the sequences against 0.753 for always answering smooth (the exact-norm fix gets 0.716, still below). It calls 7 percent of smooth patches severe (123 of 1,719). At the app's 0.8 threshold severe has precision 0.41 and recall 0.71 per patch; at argmax precision 0.21. A false severe only moves a warning earlier, so it is conservative, but it is the least trustworthy of the three heads.
5. **Friction: wet versus dry is not what the app acts on.** Dry recall is 0.63 (378 of 1,162 dry patches called wet). The app only acts on water or snow/ice: the shipped model finds 0.79 of water at argmax with precision 0.61 (0.68 recall, 0.76 precision at the 0.8 threshold). There is no snow or ice in the 12 sequences, so snow/ice recall is not measured here.
6. **Low light, rain and glare hurt the shipped model most (SYNTHETIC).** At strength 0.7, material falls 21 points under low light and 12 under rain streaks; friction falls 26 points under rain streaks, 21 under glare, 18 under low light and 14 under motion blur. Fog, JPEG and rolling exposure change little. A model trained with strong augmentation (e2) holds 0.77-0.80 across all ten conditions, but it was trained on the same kind of corruption, so this favors it.
7. **Confidence carries information, so abstaining can work.** At 80 percent coverage the shipped material accuracy goes from 0.856 to 0.921, uneven from 0.676 to 0.740, friction from 0.703 to 0.749. On RTK material goes from 0.722 to 0.768 at 80 percent coverage, which is small: on RTK the shipped model is confidently wrong about unpaved roads, and no threshold fixes that.

## What this data cannot show

Real glare, shadow, rain and hood-in-frame: the sequences carry no such tags, and the RTK frames are daytime and clear. Gravel versus dirt: the sequences have no folder class (the held-out RSCD test days do, and the Kaggle runs report them). Real mount-angle variation: only the synthetic dash_crop op and the patch-position proxy are available. These are scored in the Kaggle comparison where the data allows, and labeled when they are synthetic.

## 1. Headline numbers on the two cleared-or-fair test sets

Accuracy is argmax over the model's three class lists, on rows whose label is not masked. 95% CIs resample whole groups (sequences for RSCD, 50-frame blocks for RTK). Material head only exists for RTK. e3 and e4 are scored on RTK held-out blocks only (they trained on the other blocks); on RTK all 701 for the others.

### RSCD official test sequences (Beijing, 12 sequences, June-July 2022)

| Model | Head | n | Accuracy [95% CI] | Majority-class accuracy | Macro recall | ECE | AURC |
|---|---|---|---|---|---|---|---|
| shipped RoadSurface.mlpackage (as deployed) | material | 2880 | 0.856 [0.766, 0.937] | 0.793 | 0.826 | 0.086 | 0.047 |
| shipped RoadSurface.mlpackage (as deployed) | friction | 2880 | 0.703 [0.640, 0.760] | 0.450 | 0.721 | 0.135 | 0.184 |
| shipped RoadSurface.mlpackage (as deployed) | uneven | 2284 | 0.676 [0.573, 0.779] | 0.753 | 0.709 | 0.134 | 0.146 |
| shipped weights, exact per-channel normalization | material | 2880 | 0.881 [0.811, 0.947] | 0.793 | 0.831 | 0.069 | 0.029 |
| shipped weights, exact per-channel normalization | friction | 2880 | 0.720 [0.660, 0.778] | 0.450 | 0.732 | 0.119 | 0.161 |
| shipped weights, exact per-channel normalization | uneven | 2284 | 0.716 [0.631, 0.803] | 0.753 | 0.738 | 0.101 | 0.122 |
| e1 RSCD, no aug (20 ep) | material | 2880 | 0.872 [0.756, 0.966] | 0.793 | 0.723 | 0.107 | 0.028 |
| e1 RSCD, no aug (20 ep) | friction | 2880 | 0.721 [0.662, 0.785] | 0.450 | 0.746 | 0.202 | 0.141 |
| e1 RSCD, no aug (20 ep) | uneven | 2284 | 0.811 [0.738, 0.888] | 0.753 | 0.681 | 0.150 | 0.060 |
| e2 RSCD, strong aug (20 ep) | material | 2880 | 0.918 [0.862, 0.965] | 0.793 | 0.847 | 0.052 | 0.015 |
| e2 RSCD, strong aug (20 ep) | friction | 2880 | 0.693 [0.635, 0.762] | 0.450 | 0.743 | 0.178 | 0.193 |
| e2 RSCD, strong aug (20 ep) | uneven | 2284 | 0.802 [0.733, 0.878] | 0.753 | 0.725 | 0.122 | 0.072 |
| e3 RSCD+RTK, strong aug (20 ep) | material | 2880 | 0.907 [0.851, 0.956] | 0.793 | 0.834 | 0.039 | 0.017 |
| e3 RSCD+RTK, strong aug (20 ep) | friction | 2880 | 0.667 [0.595, 0.738] | 0.450 | 0.724 | 0.159 | 0.209 |
| e3 RSCD+RTK, strong aug (20 ep) | uneven | 2284 | 0.795 [0.728, 0.868] | 0.753 | 0.716 | 0.093 | 0.068 |
| e4 RTK only (material head only) | material | 2880 | 0.592 [0.467, 0.718] | 0.793 | 0.582 | 0.196 | 0.272 |

### RTK (Brazil, all 701 images)

| Model | Head | n | Accuracy [95% CI] | Majority-class accuracy | Macro recall | ECE | AURC |
|---|---|---|---|---|---|---|---|
| shipped RoadSurface.mlpackage (as deployed) | material | 701 | 0.722 [0.564, 0.880] | 0.715 | 0.516 | 0.252 | 0.141 |
| shipped weights, exact per-channel normalization | material | 701 | 0.722 [0.562, 0.879] | 0.715 | 0.514 | 0.248 | 0.129 |
| e1 RSCD, no aug (20 ep) | material | 701 | 0.725 [0.558, 0.877] | 0.715 | 0.524 | 0.269 | 0.158 |
| e2 RSCD, strong aug (20 ep) | material | 701 | 0.750 [0.615, 0.895] | 0.715 | 0.564 | 0.226 | 0.082 |
| e3 RSCD+RTK, strong aug (20 ep) | material | 151 | 0.993 [0.943, 1.000] | 0.669 | 0.995 | 0.006 | 0.000 |
| e4 RTK only (material head only) | material | 151 | 0.974 [0.941, 1.000] | 0.669 | 0.975 | 0.021 | 0.005 |

## 2. Per-class confusion (rows are truth, columns are predicted)

### shipped RoadSurface.mlpackage (as deployed) on rscd_testseq

**material**

| truth \\ predicted | paved | unpaved | recall |
|---|---|---|---|
| paved | 2002 | 282 | 0.877 |
| unpaved | 134 | 462 | 0.775 |

**friction**

| truth \\ predicted | dry | wet | water | snow_ice | recall |
|---|---|---|---|---|---|
| dry | 729 | 378 | 43 | 12 | 0.627 |
| wet | 173 | 959 | 163 | 0 | 0.741 |
| water | 30 | 57 | 336 | 0 | 0.794 |
| snow_ice | 0 | 0 | 0 | 0 | n/a |

**uneven**

| truth \\ predicted | smooth | slight | severe | recall |
|---|---|---|---|---|
| smooth | 1219 | 377 | 123 | 0.709 |
| slight | 94 | 253 | 139 | 0.521 |
| severe | 1 | 7 | 71 | 0.899 |

### e2 RSCD, strong aug (20 ep) on rscd_testseq

**material**

| truth \\ predicted | paved | unpaved | recall |
|---|---|---|---|
| paved | 2210 | 74 | 0.968 |
| unpaved | 163 | 433 | 0.727 |

**friction**

| truth \\ predicted | dry | wet | water | snow_ice | recall |
|---|---|---|---|---|---|
| dry | 833 | 276 | 29 | 24 | 0.717 |
| wet | 274 | 775 | 237 | 9 | 0.598 |
| water | 7 | 26 | 387 | 3 | 0.915 |
| snow_ice | 0 | 0 | 0 | 0 | n/a |

**uneven**

| truth \\ predicted | smooth | slight | severe | recall |
|---|---|---|---|---|
| smooth | 1503 | 168 | 48 | 0.874 |
| slight | 130 | 269 | 87 | 0.553 |
| severe | 4 | 16 | 59 | 0.747 |

### shipped RoadSurface.mlpackage (as deployed) on rtk_all

**material**

| truth \\ predicted | paved | unpaved | recall |
|---|---|---|---|
| paved | 499 | 2 | 0.996 |
| unpaved | 193 | 7 | 0.035 |

### e2 RSCD, strong aug (20 ep) on rtk_all

**material**

| truth \\ predicted | paved | unpaved | recall |
|---|---|---|---|
| paved | 500 | 1 | 0.998 |
| unpaved | 174 | 26 | 0.130 |

## 2b. The three calls that change what the app does

The model can only make the app more cautious: unpaved lowers a paved file, water or snow/ice moves the warning earlier, severe unevenness on paved moves it earlier. These are the calls that matter. Recall is how many real events the model caught; false alarm rate is how often a clean road got the call. The phone additionally needs 4 of 6 frames and a confidence of 0.7 (material) or 0.8 (water, snow, severe); the thresholded rows apply that confidence to single patches only, so they are an upper bound on recall of the gated app.

| Set | Model | Call | threshold | real events | recall | false-alarm rate | precision |
|---|---|---|---|---|---|---|---|
| rscd_testseq | e1 RSCD, no aug (20 ep) | unpaved | argmax | 596 | 0.470 | 0.024 | 0.838 |
| rscd_testseq | e1 RSCD, no aug (20 ep) | unpaved | >= 0.7 | 596 | 0.436 | 0.016 | 0.875 |
| rscd_testseq | e1 RSCD, no aug (20 ep) | water or snow/ice | argmax | 423 | 0.837 | 0.098 | 0.594 |
| rscd_testseq | e1 RSCD, no aug (20 ep) | water or snow/ice | >= 0.8 | 423 | 0.790 | 0.063 | 0.682 |
| rscd_testseq | e1 RSCD, no aug (20 ep) | severe unevenness | argmax | 79 | 0.671 | 0.043 | 0.358 |
| rscd_testseq | e1 RSCD, no aug (20 ep) | severe unevenness | >= 0.8 | 79 | 0.608 | 0.033 | 0.400 |
| rtk_all | e1 RSCD, no aug (20 ep) | unpaved | argmax | 200 | 0.055 | 0.008 | 0.733 |
| rtk_all | e1 RSCD, no aug (20 ep) | unpaved | >= 0.7 | 200 | 0.055 | 0.006 | 0.786 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | unpaved | argmax | 596 | 0.727 | 0.032 | 0.854 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | unpaved | >= 0.7 | 596 | 0.671 | 0.025 | 0.877 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | water or snow/ice | argmax | 423 | 0.922 | 0.122 | 0.566 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | water or snow/ice | >= 0.8 | 423 | 0.835 | 0.073 | 0.664 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | severe unevenness | argmax | 79 | 0.747 | 0.061 | 0.304 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | severe unevenness | >= 0.8 | 79 | 0.620 | 0.034 | 0.395 |
| rtk_all | e2 RSCD, strong aug (20 ep) | unpaved | argmax | 200 | 0.130 | 0.002 | 0.963 |
| rtk_all | e2 RSCD, strong aug (20 ep) | unpaved | >= 0.7 | 200 | 0.085 | 0.000 | 1.000 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | unpaved | argmax | 596 | 0.775 | 0.123 | 0.621 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | unpaved | >= 0.7 | 596 | 0.730 | 0.099 | 0.659 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | water or snow/ice | argmax | 423 | 0.794 | 0.089 | 0.606 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | water or snow/ice | >= 0.8 | 423 | 0.683 | 0.037 | 0.763 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | severe unevenness | argmax | 79 | 0.899 | 0.119 | 0.213 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | severe unevenness | >= 0.8 | 79 | 0.709 | 0.036 | 0.412 |
| rtk_all | shipped RoadSurface.mlpackage (as deployed) | unpaved | argmax | 200 | 0.035 | 0.004 | 0.778 |
| rtk_all | shipped RoadSurface.mlpackage (as deployed) | unpaved | >= 0.7 | 200 | 0.010 | 0.000 | 1.000 |
| rscd_testseq | shipped weights, exact per-channel normalization | unpaved | argmax | 596 | 0.745 | 0.084 | 0.699 |
| rscd_testseq | shipped weights, exact per-channel normalization | unpaved | >= 0.7 | 596 | 0.681 | 0.061 | 0.744 |
| rscd_testseq | shipped weights, exact per-channel normalization | water or snow/ice | argmax | 423 | 0.778 | 0.100 | 0.573 |
| rscd_testseq | shipped weights, exact per-channel normalization | water or snow/ice | >= 0.8 | 423 | 0.671 | 0.038 | 0.753 |
| rscd_testseq | shipped weights, exact per-channel normalization | severe unevenness | argmax | 79 | 0.911 | 0.104 | 0.239 |
| rscd_testseq | shipped weights, exact per-channel normalization | severe unevenness | >= 0.8 | 79 | 0.684 | 0.030 | 0.446 |
| rtk_all | shipped weights, exact per-channel normalization | unpaved | argmax | 200 | 0.030 | 0.002 | 0.857 |
| rtk_all | shipped weights, exact per-channel normalization | unpaved | >= 0.7 | 200 | 0.025 | 0.002 | 0.833 |

## 3. Slices on the RSCD test sequences

Clock period comes from the time stamp in the file name (a proxy for light, not a measurement). Patch position is where the 240x360 patch sat in the 1920x1080 frame: far rows start at y=200, near rows at y=560 (near is closer to the hood and to what the phone's lower-center crop sees). It is the closest real proxy for crop and mount angle in this data. Sequence slices show how much one drive moves the number.

### shipped RoadSurface.mlpackage (as deployed): by clock_period

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| dawn_dusk | 720 | 0.979 (n 720) | 0.742 (n 720) | 0.843 (n 720) |
| day | 2160 | 0.814 (n 2160) | 0.690 (n 2160) | 0.598 (n 1564) |

### shipped RoadSurface.mlpackage (as deployed): by patch_position

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| far-left | 360 | 0.867 (n 360) | 0.700 (n 360) | 0.630 (n 281) |
| far-mid-left | 360 | 0.908 (n 360) | 0.733 (n 360) | 0.696 (n 286) |
| far-mid-right | 360 | 0.850 (n 360) | 0.772 (n 360) | 0.683 (n 287) |
| far-right | 360 | 0.831 (n 360) | 0.781 (n 360) | 0.681 (n 288) |
| near-left | 360 | 0.875 (n 360) | 0.675 (n 360) | 0.710 (n 286) |
| near-mid-left | 360 | 0.856 (n 360) | 0.642 (n 360) | 0.709 (n 285) |
| near-mid-right | 360 | 0.831 (n 360) | 0.650 (n 360) | 0.639 (n 285) |
| near-right | 360 | 0.828 (n 360) | 0.669 (n 360) | 0.657 (n 286) |

### shipped RoadSurface.mlpackage (as deployed): by sequence

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| seq1-2022-06-27 | 240 | 0.996 (n 240) | 0.650 (n 240) | 0.954 (n 240) |
| seq10-2022-06-28 | 240 | 0.846 (n 240) | 0.671 (n 240) | 0.333 (n 3) |
| seq11-2022-06-28 | 240 | 0.575 (n 240) | 0.617 (n 240) | 0.545 (n 77) |
| seq12-2022-06-28 | 240 | 0.938 (n 240) | 0.508 (n 240) | 0.750 (n 84) |
| seq2-2022-06-27 | 240 | 1.000 (n 240) | 0.817 (n 240) | 0.958 (n 240) |
| seq3-2022-06-27 | 240 | 0.942 (n 240) | 0.758 (n 240) | 0.617 (n 240) |
| seq4-2022-06-15 | 240 | 0.996 (n 240) | 0.842 (n 240) | 0.396 (n 240) |
| seq5-2022-06-15 | 240 | 0.988 (n 240) | 0.571 (n 240) | 0.742 (n 240) |
| seq6-2022-07-05 | 240 | 0.554 (n 240) | 0.900 (n 240) | 0.662 (n 240) |
| seq7-2022-07-05 | 240 | 0.754 (n 240) | 0.721 (n 240) | 0.558 (n 240) |
| seq8-2022-07-05 | 240 | 0.867 (n 240) | 0.613 (n 240) | 0.595 (n 200) |
| seq9-2022-07-05 | 240 | 0.812 (n 240) | 0.767 (n 240) | 0.604 (n 240) |

### shipped RoadSurface.mlpackage (as deployed): by day

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| 20220615 | 480 | 0.992 (n 480) | 0.706 (n 480) | 0.569 (n 480) |
| 20220627 | 720 | 0.979 (n 720) | 0.742 (n 720) | 0.843 (n 720) |
| 20220628 | 720 | 0.786 (n 720) | 0.599 (n 720) | 0.646 (n 164) |
| 20220705 | 960 | 0.747 (n 960) | 0.750 (n 960) | 0.605 (n 920) |

### shipped RoadSurface.mlpackage (as deployed): by true class (wet versus dry and the rest)

| Head | True class | rows | recall |
|---|---|---|---|
| material | paved | 2284 | 0.877 |
| material | unpaved | 596 | 0.775 |
| friction | dry | 1162 | 0.627 |
| friction | wet | 1295 | 0.741 |
| friction | water | 423 | 0.794 |
| uneven | smooth | 1719 | 0.709 |
| uneven | slight | 486 | 0.521 |
| uneven | severe | 79 | 0.899 |

### shipped weights, exact per-channel normalization: by clock_period

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| dawn_dusk | 720 | 0.994 (n 720) | 0.751 (n 720) | 0.860 (n 720) |
| day | 2160 | 0.843 (n 2160) | 0.709 (n 2160) | 0.650 (n 1564) |

### shipped weights, exact per-channel normalization: by patch_position

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| far-left | 360 | 0.883 (n 360) | 0.714 (n 360) | 0.655 (n 281) |
| far-mid-left | 360 | 0.917 (n 360) | 0.756 (n 360) | 0.738 (n 286) |
| far-mid-right | 360 | 0.881 (n 360) | 0.764 (n 360) | 0.739 (n 287) |
| far-right | 360 | 0.850 (n 360) | 0.767 (n 360) | 0.691 (n 288) |
| near-left | 360 | 0.889 (n 360) | 0.697 (n 360) | 0.769 (n 286) |
| near-mid-left | 360 | 0.914 (n 360) | 0.683 (n 360) | 0.761 (n 285) |
| near-mid-right | 360 | 0.867 (n 360) | 0.667 (n 360) | 0.667 (n 285) |
| near-right | 360 | 0.847 (n 360) | 0.711 (n 360) | 0.710 (n 286) |

### shipped weights, exact per-channel normalization: by sequence

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| seq1-2022-06-27 | 240 | 1.000 (n 240) | 0.721 (n 240) | 0.946 (n 240) |
| seq10-2022-06-28 | 240 | 0.717 (n 240) | 0.667 (n 240) | 0.333 (n 3) |
| seq11-2022-06-28 | 240 | 0.637 (n 240) | 0.667 (n 240) | 0.494 (n 77) |
| seq12-2022-06-28 | 240 | 0.950 (n 240) | 0.542 (n 240) | 0.786 (n 84) |
| seq2-2022-06-27 | 240 | 1.000 (n 240) | 0.767 (n 240) | 0.967 (n 240) |
| seq3-2022-06-27 | 240 | 0.983 (n 240) | 0.767 (n 240) | 0.667 (n 240) |
| seq4-2022-06-15 | 240 | 1.000 (n 240) | 0.912 (n 240) | 0.508 (n 240) |
| seq5-2022-06-15 | 240 | 1.000 (n 240) | 0.596 (n 240) | 0.775 (n 240) |
| seq6-2022-07-05 | 240 | 0.688 (n 240) | 0.908 (n 240) | 0.671 (n 240) |
| seq7-2022-07-05 | 240 | 0.829 (n 240) | 0.679 (n 240) | 0.629 (n 240) |
| seq8-2022-07-05 | 240 | 0.912 (n 240) | 0.629 (n 240) | 0.625 (n 200) |
| seq9-2022-07-05 | 240 | 0.854 (n 240) | 0.783 (n 240) | 0.696 (n 240) |

### shipped weights, exact per-channel normalization: by day

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| 20220615 | 480 | 1.000 (n 480) | 0.754 (n 480) | 0.642 (n 480) |
| 20220627 | 720 | 0.994 (n 720) | 0.751 (n 720) | 0.860 (n 720) |
| 20220628 | 720 | 0.768 (n 720) | 0.625 (n 720) | 0.640 (n 164) |
| 20220705 | 960 | 0.821 (n 960) | 0.750 (n 960) | 0.657 (n 920) |

### shipped weights, exact per-channel normalization: by true class (wet versus dry and the rest)

| Head | True class | rows | recall |
|---|---|---|---|
| material | paved | 2284 | 0.916 |
| material | unpaved | 596 | 0.745 |
| friction | dry | 1162 | 0.686 |
| friction | wet | 1295 | 0.731 |
| friction | water | 423 | 0.778 |
| uneven | smooth | 1719 | 0.755 |
| uneven | slight | 486 | 0.547 |
| uneven | severe | 79 | 0.911 |

### e2 RSCD, strong aug (20 ep): by clock_period

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| dawn_dusk | 720 | 0.983 (n 720) | 0.671 (n 720) | 0.887 (n 720) |
| day | 2160 | 0.896 (n 2160) | 0.700 (n 2160) | 0.762 (n 1564) |

### e2 RSCD, strong aug (20 ep): by patch_position

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| far-left | 360 | 0.900 (n 360) | 0.642 (n 360) | 0.733 (n 281) |
| far-mid-left | 360 | 0.900 (n 360) | 0.694 (n 360) | 0.780 (n 286) |
| far-mid-right | 360 | 0.925 (n 360) | 0.728 (n 360) | 0.770 (n 287) |
| far-right | 360 | 0.917 (n 360) | 0.667 (n 360) | 0.705 (n 288) |
| near-left | 360 | 0.919 (n 360) | 0.697 (n 360) | 0.871 (n 286) |
| near-mid-left | 360 | 0.925 (n 360) | 0.706 (n 360) | 0.867 (n 285) |
| near-mid-right | 360 | 0.928 (n 360) | 0.714 (n 360) | 0.846 (n 285) |
| near-right | 360 | 0.928 (n 360) | 0.694 (n 360) | 0.843 (n 286) |

### e2 RSCD, strong aug (20 ep): by sequence

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| seq1-2022-06-27 | 240 | 0.992 (n 240) | 0.592 (n 240) | 0.996 (n 240) |
| seq10-2022-06-28 | 240 | 0.725 (n 240) | 0.621 (n 240) | 0.000 (n 3) |
| seq11-2022-06-28 | 240 | 0.775 (n 240) | 0.542 (n 240) | 0.597 (n 77) |
| seq12-2022-06-28 | 240 | 0.783 (n 240) | 0.679 (n 240) | 0.774 (n 84) |
| seq2-2022-06-27 | 240 | 1.000 (n 240) | 0.754 (n 240) | 0.988 (n 240) |
| seq3-2022-06-27 | 240 | 0.958 (n 240) | 0.667 (n 240) | 0.679 (n 240) |
| seq4-2022-06-15 | 240 | 1.000 (n 240) | 0.912 (n 240) | 0.717 (n 240) |
| seq5-2022-06-15 | 240 | 1.000 (n 240) | 0.604 (n 240) | 0.912 (n 240) |
| seq6-2022-07-05 | 240 | 0.942 (n 240) | 0.879 (n 240) | 0.804 (n 240) |
| seq7-2022-07-05 | 240 | 0.933 (n 240) | 0.625 (n 240) | 0.738 (n 240) |
| seq8-2022-07-05 | 240 | 0.929 (n 240) | 0.633 (n 240) | 0.705 (n 200) |
| seq9-2022-07-05 | 240 | 0.975 (n 240) | 0.804 (n 240) | 0.746 (n 240) |

### e2 RSCD, strong aug (20 ep): by day

| Value | rows | material | friction | uneven |
|---|---|---|---|---|
| 20220615 | 480 | 1.000 (n 480) | 0.758 (n 480) | 0.815 (n 480) |
| 20220627 | 720 | 0.983 (n 720) | 0.671 (n 720) | 0.887 (n 720) |
| 20220628 | 720 | 0.761 (n 720) | 0.614 (n 720) | 0.677 (n 164) |
| 20220705 | 960 | 0.945 (n 960) | 0.735 (n 960) | 0.750 (n 920) |

### e2 RSCD, strong aug (20 ep): by true class (wet versus dry and the rest)

| Head | True class | rows | recall |
|---|---|---|---|
| material | paved | 2284 | 0.968 |
| material | unpaved | 596 | 0.727 |
| friction | dry | 1162 | 0.717 |
| friction | wet | 1295 | 0.598 |
| friction | water | 423 | 0.915 |
| uneven | smooth | 1719 | 0.874 |
| uneven | slight | 486 | 0.553 |
| uneven | severe | 79 | 0.747 |

## 4. SYNTHETIC robustness slices (not a road test)

The images are 1,200 random test-sequence patches with one ml/augment.py op applied at strength 0.7. These are simulated camera effects, not weather the cameras recorded. Cells are the mean of the three head accuracies; the clean column uses the same 1,200 patches. Models trained with ml/augment.py (e2, e3) are favored by construction.

| Condition | shipped RoadSurface.mlpackage (as deployed) | shipped weights, exact per-channel normalization | e1 RSCD, no aug (20 ep) | e2 RSCD, strong aug (20 ep) | e3 RSCD+RTK, strong aug (20 ep) |
|---|---|---|---|---|---|
| clean | 0.747 | 0.773 | 0.801 | 0.801 | 0.784 |
| fog | 0.758 | 0.750 | 0.741 | 0.792 | 0.776 |
| rain_streaks | 0.623 | 0.647 | 0.648 | 0.792 | 0.777 |
| glare | 0.690 | 0.677 | 0.670 | 0.796 | 0.771 |
| low_light | 0.607 | 0.647 | 0.719 | 0.767 | 0.758 |
| motion_blur | 0.700 | 0.708 | 0.743 | 0.781 | 0.768 |
| jpeg | 0.767 | 0.772 | 0.781 | 0.800 | 0.779 |
| white_balance | 0.716 | 0.720 | 0.723 | 0.800 | 0.776 |
| rolling_exposure | 0.740 | 0.757 | 0.773 | 0.794 | 0.781 |
| dash_crop | 0.757 | 0.763 | 0.761 | 0.787 | 0.772 |

Per-head accuracy drop (clean minus corrupted, points) for the shipped model, as deployed:

| Condition | material | friction | uneven |
|---|---|---|---|
| fog | -1.0 | +5.1 | -7.4 |
| rain_streaks | +11.9 | +26.1 | -0.8 |
| glare | +0.1 | +21.2 | -4.3 |
| low_light | +21.2 | +17.8 | +2.9 |
| motion_blur | +0.9 | +14.1 | -0.8 |
| jpeg | +0.3 | +3.4 | -9.9 |
| white_balance | +3.4 | +12.3 | -6.2 |
| rolling_exposure | -0.8 | +3.1 | +0.0 |
| dash_crop | -2.2 | -0.2 | -0.6 |

## 5. Risk-coverage: accuracy if the model abstains on its least confident calls

Rows are kept in order of max-softmax confidence. Coverage 100 is plain argmax. Higher accuracy at lower coverage means confidence carries information that an abstain output can use.

| Set | Model | Head | cov 100 | cov 90 | cov 80 | cov 70 | cov 50 |
|---|---|---|---|---|---|---|---|
| rscd_testseq | e2 RSCD, strong aug (20 ep) | material | 0.918 | 0.954 | 0.976 | 0.986 | 0.994 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | friction | 0.693 | 0.716 | 0.738 | 0.753 | 0.794 |
| rscd_testseq | e2 RSCD, strong aug (20 ep) | uneven | 0.802 | 0.839 | 0.872 | 0.904 | 0.948 |
| rtk_all | e2 RSCD, strong aug (20 ep) | material | 0.750 | 0.797 | 0.852 | 0.886 | 0.946 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | material | 0.856 | 0.889 | 0.921 | 0.941 | 0.967 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | friction | 0.703 | 0.726 | 0.749 | 0.772 | 0.815 |
| rscd_testseq | shipped RoadSurface.mlpackage (as deployed) | uneven | 0.676 | 0.712 | 0.740 | 0.774 | 0.846 |
| rtk_all | shipped RoadSurface.mlpackage (as deployed) | material | 0.722 | 0.750 | 0.768 | 0.778 | 0.840 |

