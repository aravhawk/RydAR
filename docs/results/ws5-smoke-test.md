# WS5 pipeline check: smoke-test results (not model quality)

> **These are smoke-test numbers.** The point is to show that the pipeline (dataset registry, masked loss, augmentation, training, Arkansas-format evaluation, Core ML conversion) runs end to end. Each run trains a tiny subset for 5 epochs on a CPU. None of it is Arkansas accuracy, and none of it predicts what a full run on a Mac would reach. RTK is Brazilian daytime imagery, not Arkansas.

## r1_rscd_noaug: RSCD only, no augmentation

Train images 4050, validation images 1350, 5 epochs on cpu, 416.5 s.

Last-epoch validation (RSCD cut is random inside a class folder and can leak between neighboring frames, so it is optimistic; RTK cut is whole 50-frame blocks):

| Dataset | material acc | friction acc | uneven acc |
|---|---|---|---|
| rscd | 0.868 (n=1200) | 0.739 (n=1350) | 0.681 (n=900) |

RTK held-out blocks (the same 151 frames for every run), material head, saved checkpoint, `eval_arkansas.py`: n=151, accuracy 0.669 [0.118, 1.000], macro-F1 0.419 [0.105, 1.000], ECE 0.270 [0.009, 0.773]. Groups: 4.

All 701 RTK frames, model never saw RTK (zero-shot), material head, saved checkpoint, `eval_arkansas.py`: n=701, accuracy 0.695 [0.532, 0.849], macro-F1 0.462 [0.379, 0.534], ECE 0.177 [0.054, 0.334]. Groups: 15.

## r2_rscd_strongaug: RSCD only, strong augmentation

Train images 4050, validation images 1350, 5 epochs on cpu, 409.1 s.

Last-epoch validation (RSCD cut is random inside a class folder and can leak between neighboring frames, so it is optimistic; RTK cut is whole 50-frame blocks):

| Dataset | material acc | friction acc | uneven acc |
|---|---|---|---|
| rscd | 0.797 (n=1200) | 0.677 (n=1350) | 0.658 (n=900) |

RTK held-out blocks (the same 151 frames for every run), material head, saved checkpoint, `eval_arkansas.py`: n=151, accuracy 0.748 [0.412, 0.961], macro-F1 0.639 [0.393, 0.980], ECE 0.115 [0.108, 0.401]. Groups: 4.

All 701 RTK frames, model never saw RTK (zero-shot), material head, saved checkpoint, `eval_arkansas.py`: n=701, accuracy 0.706 [0.566, 0.845], macro-F1 0.525 [0.451, 0.590], ECE 0.052 [0.039, 0.172]. Groups: 15.

## r3_rscd_rtk_strongaug: RSCD + RTK (balanced sampling), strong augmentation

Train images 4600, validation images 1501, 5 epochs on cpu, 440.6 s.

Last-epoch validation (RSCD cut is random inside a class folder and can leak between neighboring frames, so it is optimistic; RTK cut is whole 50-frame blocks):

| Dataset | material acc | friction acc | uneven acc |
|---|---|---|---|
| rscd | 0.726 (n=1200) | 0.582 (n=1350) | 0.606 (n=900) |
| rtk | 0.960 (n=151) | n/a (n=0) | n/a (n=0) |

RTK held-out blocks (the same 151 frames for every run), material head, saved checkpoint, `eval_arkansas.py`: n=151, accuracy 0.960 [0.922, 1.000], macro-F1 0.954 [0.852, 1.000], ECE 0.049 [0.027, 0.125]. Groups: 4.

## Synthetic corruption check (r1 vs r2)

SYNTHETIC corruptions on held-out images. Not a road test. Not Arkansas. 600 held-out RSCD images, one ml/augment.py op at strength 0.7, seed 17. Mean of the three head accuracies. r2 trained with the same augmenter, so it is favored by construction.

| Condition | r1_rscd_noaug | r2_rscd_strongaug | r2 minus r1 |
|---|---|---|---|
| clean | 0.773 | 0.715 | -0.058 |
| dash_crop | 0.755 | 0.700 | -0.055 |
| rolling_exposure | 0.764 | 0.702 | -0.063 |
| white_balance | 0.646 | 0.708 | +0.062 |
| fog | 0.635 | 0.647 | +0.013 |
| rain_streaks | 0.723 | 0.689 | -0.034 |
| glare | 0.696 | 0.697 | +0.002 |
| low_light | 0.541 | 0.604 | +0.063 |
| motion_blur | 0.698 | 0.663 | -0.034 |
| jpeg | 0.761 | 0.710 | -0.051 |

## Core ML conversion

Structure check of the converted package (`ml/check_coreml.py`): {"input_ok": true, "outputs_ok": true, "labels_ok": true}. Numeric parity: prediction not run (Core ML runtime not available on this OS)

## Reading these numbers

- RSCD validation is a random cut inside each class folder; neighboring frames can sit on both sides, so it overstates accuracy on new roads.
- The RTK held-out frames are whole 50-frame blocks, but they come from the same few drives as the RTK frames r3 trained on. r3's high score there says the pipeline learns RTK. It is not evidence about other roads.
- r1 and r2 never saw RTK, so their RTK numbers are a cross-dataset check (a different country, camera, and label source). The RTK label here is derived from a segmentation mask inside the phone's crop (see `index_rtk`), not a human crop label.
- Only the material head can be scored on RTK; it has no friction or unevenness labels.
- 5 epochs on 4,050 images is far too short for strong augmentation to pay off; r2 gives up clean accuracy it might recover with a full run. That is untested here.
- Intervals are cluster-bootstrap over groups; with 4 groups they are very wide.

## Environment and reproduction

torch 2.15.0+cpu on Linux-6.1.158+-x86_64-with-glibc2.39.

```bash
python3 -m venv .venv && source .venv/bin/activate && pip install -r ml/requirements.txt
DEVICE=cpu EPOCHS=5 bash ml/smoke_test.sh            # fetches data, trains r1-r3, evaluates, converts
python3 ml/summarize_smoke.py                        # rewrites docs/results/ws5-smoke-test.md and .json
python3 ml/augment_grid.py --images ml/data/rscd --out docs/results/ws5-augmentation-grid.png --rows 3
```

Per-run commands are in `ml/smoke_test.sh`. Per-dataset licenses are in `docs/results/ws5-dataset-licenses.md`.

