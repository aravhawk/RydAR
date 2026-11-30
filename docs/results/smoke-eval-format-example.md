# SMOKE TEST (r3_rscd_rtk_strongaug): RTK held-out frame blocks, NOT an Arkansas result

- labels: ml/runs/smoke/rtk_heldout.csv
- checkpoint: ml/runs/smoke/r3_rscd_rtk_strongaug.pt
- crop: phone lower-center crop (x 25-75%, y 55-100%) unless the row says crop=none
- resamples: 1000
- seed: 17

Frames: 151. Groups (videos or drives): 4. Intervals are 95% cluster-bootstrap over groups.

> Small test set: fewer than 300 frames or fewer than 5 groups. The intervals are wide and the point numbers should not be quoted as a general result.

## Overall

| Head | n | Accuracy [95% CI] | Macro-F1 [95% CI] | ECE [95% CI] |
|---|---|---|---|---|
| material | 151 | 0.960 [0.922, 1.000] | 0.954 [0.852, 1.000] | 0.049 [0.027, 0.125] |
| friction | 0 | n/a | n/a | n/a |
| uneven | 0 | n/a | n/a | n/a |

Macro-F1 averages over classes with at least one true example. ECE is the gap between confidence and accuracy (lower is better; 0 is perfectly calibrated).

## Confusion matrices

### material (rows are truth, columns are prediction)

| truth \ pred | paved | unpaved | cant_tell | support | F1 |
|---|---|---|---|---|---|
| paved | 101 | 0 | 0 | 101 | 0.971 |
| unpaved | 6 | 44 | 0 | 50 | 0.936 |
| cant_tell | 0 | 0 | 0 | 0 | 0.000 |

