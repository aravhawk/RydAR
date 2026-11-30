# Road-surface model

The phone uses the Core ML package bundled in the app. It does not retrain this network. A separate on-device network, `ios/RydAR/OnsetNet.swift`, learns where this phone starts braking and can move a warning earlier. It learns a distance, and it leaves the advisory speed on the formula. Three measured braking starts on a road replace the network for that road.

## What was trained

One timm MobileNetV4-Conv-Small trunk (`mobilenetv4_conv_small.e2400_r224_in1k`) and three heads (`ml/roadnet.py`). Conv-Small, not the hybrid and not the large. The trunk width is `backbone.conv_head.out_channels` (1,280 pooled). Create ML is the backup if conversion fails. It trains material only, and it cannot run the three-head job on an NVIDIA GPU.

| Head | Labels | Effect on the phone |
|---|---|---|
| Material | paved, unpaved, cant_tell | Can lower a paved file to unpaved. Cannot raise an unpaved file. |
| Friction appearance | dry, wet, water, snow_ice, cant_tell | Water or snow/ice can move the warning earlier. Dry and wet change nothing. |
| Unevenness | smooth, slight, severe, cant_tell | Severe, on a paved surface, can move the warning earlier. |

`cant_tell` is on each head. It was not trained, because the set has no non-road crops. The phone does not treat a reading as "not a road."

Images: RSCD (Tsinghua), Mendeley DOI `10.17632/w86hvkrzc5`. The Mendeley and figshare deposits say CC BY 4.0, but the authors' official site (thu-rsxd.com) says RSCD is CC BY-NC, academic research only. This repo follows the authors' site: RSCD is research-only, and a model trained on it needs the authors' written permission before it ships in the app (see `docs/results/ws5-dataset-licenses.md`). The 27 folder names already carry the three properties. RSCD has no speed label, so this dataset is not a speed predictor. The million-image RSXD release (CC BY-NC) and StreetSurfaceVis (CC BY-SA) are not used.

## Split

This is the only trained vision model, so it is the only split.

- Train: 90% of each of the 27 class folders. Snow and ice stay in, with material and unevenness masked. Gravel and mud stay in, with unevenness masked.
- Validation: the other 10% of each folder, for early stopping only. Neighboring frames can leak across this cut because the folders do not name the drive. The validation accuracy in `ml/runs/roadsurface.metrics.json` is an early-stopping score. It is not a claim about the model.
- Test: the official 12 sequences, 30 frames each, 8 labeled patches per frame. `ml/eval_sequences.py` scores the shipped checkpoint on those frames. They were not in the training folders. The sequences are Beijing roads. Report the three heads separately. `ml/sequence-test.json` is that record. If one number from it is required, use macro recall. AUC is a ranking score. AURC is lower-is-better and is a selective-risk score.

The phone does not act on one patch. It crops the lower center of the frame and keeps a label when 4 of the last 6 frames agree. `ml/eval_phone_gate.py` replays that rule. `ml/phone-gate.json` is that record. Material accepts a vote at 0.7 (`DriveRules.materialConfidence`), because on these sequences that cutoff held the unpaved precision of 0.8 and caught more unpaved windows. Water, snow, and severe stay at 0.8 (`DriveRules.cameraConfidence`). Severe produced no phone action at any cutoff from 0.5 to 0.9, so the 4-of-6 rule stays as it is.

The timing memory has no split. It starts from a prior of two late and two early passes and updates on the phone. The public export lists a curve as soon as one anonymous pass is stored. It is a count of passes on curves that already exist, not a fitted model and not a search for new roads.

The trunk's ImageNet top-1 is a pretraining figure for the backbone. It is separate from road-surface accuracy. It is not a claim about road surfaces.

## Train, then convert

The trained checkpoint is `ml/runs/roadsurface.pt` (gitignored). The held-out results are `ml/sequence-test.json` and `ml/phone-gate.json`. A new GPU run is only needed to retrain: `colab new -s rydar --gpu A100` (then `G4`, then `L4` if A100 returns 400), with `--timeout` on `colab exec`. For scoring, download only the test-set prefix of the Mendeley zip, not the million-image release.

On a Mac:

```bash
python3 ml/convert_coreml.py ml/runs/roadsurface.pt ios/RydAR/RoadSurface.mlpackage
```

Commit the package only after a conversion that was actually required. The app loads it from the bundle when Dash opens. The user does not download it, and launch does not load it. Core ML uses one image scale for all channels. Training uses a per-channel standard deviation. The shipped package already uses this conversion.

If conversion fails, train a material-only backup in the Create ML app from the folders made by `ml/prepare_createml_folders.py`, using Image Feature Print V2. Say that it is a Create ML model, and that it is material only.

## Multi-dataset training, augmentation, and Arkansas evaluation

Added after the Beijing-only model above. Nothing here replaces `ios/RydAR/RoadSurface.mlpackage`, and `ml/train_surface.py` still works as before. The numbers in `ml/sequence-test.json` are Beijing numbers. The first Arkansas number appears only after someone labels Arkansas drives and runs `ml/eval_arkansas.py` on them.

| File | Job |
|---|---|
| `ml/datasets.py` | Registry. Adapters map each dataset to the three heads. A head a dataset does not label is masked (-1), not cant_tell. `rscd`, `rtk`, and `manifest` (the labeling tool's export). |
| `ml/train_multi.py` | Trainer over any mix of datasets: masked loss, optional dataset-balanced sampling, group-aware validation, per-dataset validation scores, zero-shot `--eval-dataset`, `--device auto` (cuda, then mps, then cpu). |
| `ml/augment.py`, `ml/augment_grid.py` | Rain streaks, fog, glare, low light and noise, motion blur, JPEG, white balance, windshield/dash crop, rolling exposure. Presets `none`, `light`, `strong`, or your own JSON. The grid script writes a PNG. |
| `ml/eval_arkansas.py`, `ml/metrics.py` | Per-head accuracy, macro-F1, confusion matrices, ECE, cluster-bootstrap 95% intervals, per-condition breakdown, as .md and .json. |
| `ml/labeling/` | Frame extraction from dashcam or iPhone video and a local keyboard labeling page. See `ml/labeling/README.md`. |
| `ml/fetch_rscd_subset.py` | Downloads a seeded, class-balanced subset of the RSCD train set with HTTP range requests instead of the 6 GB zip. |
| `ml/check_coreml.py` | Checks a converted package's inputs, outputs, and labels, and on a Mac compares Core ML to PyTorch. |

Dataset licenses (what may go into a free App Store app) are in `docs/results/ws5-dataset-licenses.md`. Only RTK is cleared; RSCD is research-only per its authors. Read it before adding a dataset.

### Mac setup (Apple silicon, 16 GB)

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r ml/requirements.txt            # torch uses Metal (mps) by default on macOS
brew install ffmpeg                           # for ml/labeling only
python3 -m unittest discover -s ml/tests -t . # 23 tests, no network, no GPU
```

### Get the allowed data

```bash
# RSCD: a balanced 200 images per class (5,400 images, about 90 MB), no 6 GB download
python3 ml/fetch_rscd_subset.py --out ml/data/rscd --per-class 200
# RTK (CC BY 4.0, 100 MB; the only dataset here cleared for the app): download RTK.zip from https://data.mendeley.com/datasets/hssswvmjwf and unzip into ml/data/rtk
python3 ml/datasets.py summary rscd=ml/data/rscd rtk=ml/data/rtk
```

### Train and check

```bash
python3 ml/augment_grid.py --images ml/data/rscd --out /tmp/aug-grid.png   # look at it first
python3 ml/train_multi.py --dataset rscd=ml/data/rscd --dataset rtk=ml/data/rtk \
    --aug strong --epochs 6 --batch 32 --device mps --sampler dataset_balanced \
    --val-fraction 0.25 --out ml/runs/multi.pt
python3 ml/eval_arkansas.py --labels ml/data/arkansas/frames/labels.csv --checkpoint ml/runs/multi.pt \
    --out docs/results/arkansas-eval
python3 ml/convert_coreml.py ml/runs/multi.pt /tmp/RoadSurface.mlpackage
python3 ml/check_coreml.py ml/runs/multi.pt /tmp/RoadSurface.mlpackage
```

Do not copy a new package into `ios/` until the Arkansas evaluation beats the shipped model on the same labeled frames. Run `eval_arkansas.py` with the shipped checkpoint first so there is a baseline.

## WS17: dash model comparison, Kaggle runs, and your Arkansas video

The comparison of the dash-mode models (RSCD only, cleared data only, mixed, distilled) is in `docs/results/ws17-dash-model.md`. Code is in `ml/ws17/`.

```
# 1. Kaggle (GPU, Internet on). Builds a script kernel that clones this repository at a pushed commit.
python3 ml/ws17/build_kernel.py --sha $(git rev-parse HEAD) --extra="--only m1_mixed,c1_cleared_only" --out /tmp/kernel.py
python3 ml/ws17/kaggle_run.py --list                      # every variant: group, data, license tag, one-line note
# 2. Download the kernel output (checkpoints, prediction CSVs, metrics) and compare
python3 ml/ws17/compare.py --runs <output dir> --out compare.json
python3 ml/ws17/report.py --compare compare.json --cost <cost.json> --out docs/results/ws17-dash-model
# 3. Convert (per-channel normalization and the fitted temperature go inside the model) and check
python3 ml/ws17/convert.py <checkpoint.pt> RoadSurfaceV2.mlpackage --license "<what it was trained on>"
python3 ml/ws17/check_package.py RoadSurfaceV2.mlpackage <checkpoint.pt> --manifest <test manifest>
```

Which model the app uses is a build-time constant: `DashModelChoice.bundled` in `ios/RydAR/DashModelChoice.swift`. `ios/RydAR/RoadSurfaceV2.mlpackage` is the model in use; the cleared-only candidate sits in `ios/DashModels/RoadSurfaceCleared.mlpackage` (outside the app target). `tools/make_cleared_branch.sh` builds and re-syncs the branch `conrad/integration-cleared-model`, which is `conrad/integration` with the constant flipped and the RSCD-trained model files removed. Re-run it after every change to integration.

### Your Arkansas video (after you label it with ml/labeling)

```
python3 ml/ws17/arkansas.py --labels ml/data/arkansas/frames/labels.csv --out ml/runs/arkansas \
    --model shipped-exactnorm --model ckpt:<the best checkpoint> --model ckpt:<the cleared checkpoint>
```

This cuts the labeled frames into train, val and test by 30-second blocks of each video (never by frame), scores every `--model` on the test blocks, and prints accuracy with 95% intervals per head and the majority-class baseline. Add `--finetune <checkpoint> [--backbone <name>] [--mix name=cache/prefix:1.0]` to also fine-tune on the train blocks (and keep the mixed data in the training set so the model does not forget it) and score the result on the same test blocks. The result is "accuracy on these test frames from N videos", not Arkansas accuracy; do not replace the model in `ios/` until the fine-tuned model beats the current one on the same test frames.

