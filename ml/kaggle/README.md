# Real training run on a Kaggle GPU

Trains and evaluates four models on held-out days and a second country, end to end, in one Kaggle script. **Research use only: RSCD is research-only per its authors (see `docs/results/ws5-dataset-licenses.md`), so none of these checkpoints may be shipped in the app.** Nothing here replaces `ios/RydAR/RoadSurface.mlpackage`, and none of it is an Arkansas result.

## What runs

`ml/kaggle/run_all.py` (the script below carries it, so a private repo is fine):

1. `prepare_data.py` downloads RSCD (6,043,496,636 bytes, Mendeley DOI 10.17632/w86hvkrzc5, about 4 minutes on Kaggle) and RTK (Mendeley DOI 10.17632/hssswvmjwf, sha256 `78803e8d...9841db` pinned), then builds the splits:
   - **RSCD by capture day** (`ml/rscd_split.py`): 62 days, 44 train / 9 validation / 9 test, found by a seeded search that gives every one of the 27 classes at least 2 days and 40 images in validation and in test, with 8-20% of images in each. Validation picks the checkpoint; test days are never used for any choice. Per-class caps: 3,500 train, 300 validation, 500 test, sampled with seed 17.
   - **RSCD official test sequences**: the 12 sequences (June 15 to July 5, 2022), all later than any training day, 360 frames x 8 labeled patches = 2,880 patches.
   - **RTK** (Brazil, 701 images): material only. Train and held-out cut by 50-frame blocks (25% held out). The held-out blocks share routes with the training blocks, so RTK-heldout is a weaker test than a zero-shot RTK number.
2. Experiments (same architecture, Adam 1e-3, cosine, fp16, batch 128, seed 17): e1 RSCD no aug, e2 RSCD strong aug, e3 RSCD + RTK strong aug with dataset-balanced sampling, e4 RTK only (material head only).
3. Every checkpoint is scored with `ml/eval_arkansas.py` on each held-out set (accuracy, macro-F1, ECE, confusion matrices, 95% cluster-bootstrap CIs over days or sequences, per-condition breakdown: class folder, clock period, day) and e1-e3 get the synthetic corruption check.
4. Outputs land in `/kaggle/working/out`: `*.pt`, `*.md`, `*.json`, logs, `data_report.json`, `run_info.json`.

## Run it

You need a Kaggle account with phone verification (Internet must be on). The T4 GPU quota is 30 h per week; a full run is a few hours.

**Option A: Kaggle website.** Build the script, then New Notebook, File, Import (or paste), set Accelerator to GPU T4 and Internet on, Save and Run All.

```bash
python3 ml/kaggle/build_script.py --out ml/kaggle/rydar_train_kaggle.py
```

**Option B: Kaggle CLI** (`pip install kaggle`, API token in `~/.kaggle/kaggle.json`). Edit `id` in `ml/kaggle/kernel-metadata.json` to your username, then:

```bash
python3 ml/kaggle/build_script.py --out ml/kaggle/rydar_train_kaggle.py
kaggle kernels push -p ml/kaggle
kaggle kernels status YOUR_USER/rydar-surface-train
kaggle kernels output YOUR_USER/rydar-surface-train -p ml/runs/kaggle
```

The committed rydar_train_kaggle.py is rebuilt from the current sources; the 8-epoch run used the same code before the optional --train-cap/--val-cap/--test-cap flags were added to run_all.py. A 10-minute pipeline check (tiny caps, 1 epoch; the 6 GB download still happens): `python3 ml/kaggle/build_script.py --out /tmp/quick.py --run-args=--quick`.

Everything is seeded (`--seed 17` for sampling, splits, and training). GPU training is not bit-for-bit repeatable, so a rerun lands near, not on, the same numbers. There is one training seed per experiment; the confidence intervals are over days and sequences, not over seeds.

## Pinned versions and sources

| Item | Value |
|---|---|
| RSCD | https://data.mendeley.com/datasets/w86hvkrzc5 (deposit v2, 6,043,496,636 bytes); license: authors' site says CC BY-NC, research-only |
| RTK | https://data.mendeley.com/datasets/hssswvmjwf (v1, 101,609,702 bytes); license CC BY 4.0 |
| Backbone | `mobilenetv4_conv_small.e2400_r224_in1k` from timm (Hugging Face), ImageNet weights |
| Software (Kaggle image on 2026-11-28) | Python 3.13, torch 2.11.0+cu130, timm 1.0.30, numpy 2.1.3, Pillow 13.0.0; exact values for each run are in `run_info.json` |
| Kaggle kernels | Headline: 20-epoch run https://www.kaggle.com/code/aravhawk/rydar-surface-train-20ep (T4, 230 min, results in docs/results/ws5-surface-model.md, built with --run-args=--epochs 20). Earlier 8-epoch run https://www.kaggle.com/code/aravhawk/rydar-surface-train (T4, 107 min, docs/results/ws5-surface-model-8ep.md). Both kernels are private to the account that ran them; rebuild and run your own copy with the steps above. |
| Time | 20 epochs: data prep 285 s, e1 2,411 s, e2 4,735 s (CPU-bound augmentation), e3 5,422 s, e4 399 s; total 13,842 s. 8 epochs: prep 583 s, e1 936 s, e2 1,860 s, e3 2,106 s, e4 401 s; total 6,460 s |
| Mendeley downloads | A request to the Mendeley file URL without a Range header can return a 395-byte JSON error instead of the file, and ranges are sometimes refused too; prepare_data.py downloads in 256 MB ranges with retries |
