#!/usr/bin/env python3
"""WS17 Kaggle run: data, caches, then the variant matrix. One command per notebook.

    python3 ml/ws17/kaggle_run.py --work /kaggle/temp/rydar --out /kaggle/working/out --group A

Groups split the matrix across the two GPU sessions Kaggle allows. Every variant trains the same three-head
RoadNet with ml/ws17/fast_train.py, picks its epoch on held-out validation days or blocks, fits a per-head
temperature there, and writes labeled predictions on every test set. ml/ws17/analyze_run.py turns those files
into the comparison table. License status of each variant:

  CLEARED   trained only on datasets whose publishers allow commercial reuse (docs/results/ws17-datasets.md)
  RSCD      includes RSCD, CC BY-NC per its authors: research comparison only, needs author permission to ship

Test sets (never trained on, never used to pick an epoch): rscd_test_days, rscd_testseq (RSCD, research-only
data), rtk_heldout, rtkq_test, seasons_test, cycling_test, wadverse_test (cleared data).
"""

from __future__ import annotations

import argparse
import json
import platform
import shutil
import subprocess
import sys
import time
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
ROOT = ML.parent
sys.path.insert(0, str(ML / "ws17"))

import cache as cache_module  # noqa: E402

SMALL = "mobilenetv4_conv_small.e2400_r224_in1k"
CLEARED_TRAIN = ["rtk_train", "rtkq_train", "seasons_train", "cycling_train", "wadverse_train"]
CLEARED_VAL = ["rtkq_val", "seasons_val", "cycling_val", "wadverse_val"]
TEST_SETS = ["rscd_test_days", "rscd_testseq", "rtk_heldout", "rtk_all", "rtkq_test", "seasons_test", "cycling_test", "wadverse_test", "wadverse_all"]
CACHE_SETS = ["rscd_train", "rscd_val", *TEST_SETS, *CLEARED_TRAIN, *CLEARED_VAL]
SAMPLER_WEIGHTS = {"rscd_train": 3.0, "rtk_train": 1.0, "rtkq_train": 1.0, "seasons_train": 1.0, "cycling_train": 1.0, "wadverse_train": 0.3}


def run(cmd: list[str], log: Path | None = None) -> None:
    print("$", " ".join(cmd), flush=True)
    started = time.time()
    if log is None:
        subprocess.run(cmd, check=True, cwd=ROOT)
    else:
        with log.open("w") as handle:
            proc = subprocess.run(cmd, cwd=ROOT, stdout=handle, stderr=subprocess.STDOUT)
        if proc.returncode:
            print(log.read_text()[-4000:], flush=True)
            raise SystemExit(f"failed: {' '.join(cmd)}")
    print(f"  done in {time.time() - started:.0f}s", flush=True)


def variants(cache: Path) -> dict[str, dict]:
    """name -> {args, group, license, note}. Paths are cache prefixes."""
    c = lambda n: str(cache / n)  # noqa: E731

    def train(names, weights=True):
        return [f"--train={n}={c(n)}" + (f":{SAMPLER_WEIGHTS[n]}" if weights else "") for n in names]

    val_rscd = [f"--val={c('rscd_val')}"]
    val_clear = [f"--val={c(n)}" for n in CLEARED_VAL]
    evals = [f"--eval={n}={c(n)}" for n in TEST_SETS] + ["--synthetic=rscd_testseq", "--synthetic=rtkq_test"]
    base = ["--aug", "strong2", "--ema", "0.999", "--label-smoothing", "0.1"]
    mixed = [*train(["rscd_train", *CLEARED_TRAIN]), *val_rscd, *val_clear, "--sampler", "dataset_balanced"]
    cleared = [*train(CLEARED_TRAIN), *val_clear, "--sampler", "dataset_balanced"]

    def backbone(name: str, short: str, lr: str = "1e-3") -> dict:
        return {"args": [*mixed, *evals, *base, "--backbone", name, "--epochs", "12", "--lr", lr], "group": "B", "license": "RSCD", "note": f"mixed data, {short} backbone, 12 epochs"}

    return {
        "r1_rscd_only": {"args": [*train(["rscd_train"], False), *val_rscd, *evals, *base, "--epochs", "20"], "group": "A", "license": "RSCD", "note": "RSCD only, improved recipe (GPU aug, EMA, label smoothing, temperature)"},
        "c1_cleared_only": {"args": [*cleared, *evals, *base, "--epochs", "40"], "group": "A", "license": "CLEARED", "note": "cleared datasets only, no RSCD anywhere in the pipeline"},
        "m1_mixed": {"args": [*mixed, *evals, *base, "--epochs", "20"], "group": "A", "license": "RSCD", "note": "RSCD + cleared, dataset-balanced sampling"},
        "m2_rscd_pretrain_finetune": {"args": [*train(["rscd_train", *CLEARED_TRAIN]), *val_rscd, *val_clear, *evals, *base, "--sampler", "dataset_balanced", "--epochs", "10", "--lr", "3e-4", "--init", "{OUT}/r1_rscd_only.pt"], "group": "A", "license": "RSCD", "note": "start from r1 (RSCD), then fine-tune on RSCD + cleared"},
        "c2_cleared_light_aug": {"args": [*cleared, *evals, "--aug", "light", "--ema", "0.999", "--label-smoothing", "0.1", "--epochs", "40"], "group": "A", "license": "CLEARED", "note": "cleared only, light augmentation (is strong aug too much for 12k images?)"},
        "b_mnv4_medium": backbone("mobilenetv4_conv_medium.e500_r256_in1k", "MobileNetV4-Conv-Medium"),
        "b_effnet_lite0": backbone("tf_efficientnet_lite0.in1k", "EfficientNet-Lite0"),
        "b_mnv3_large": backbone("mobilenetv3_large_100.ra_in1k", "MobileNetV3-Large"),
        "b_repvit_m09": backbone("repvit_m0_9.dist_450e_in1k", "RepViT-M0.9"),
        "b_convnext_atto": backbone("convnext_atto.d2_in1k", "ConvNeXt-Atto", "5e-4"),
        "b_edgenext_xxs": backbone("edgenext_xx_small.in1k", "EdgeNeXt-XXS"),
        "c3_cleared_convnext": {"args": [*cleared, *evals, *base, "--backbone", "convnext_atto.d2_in1k", "--epochs", "40", "--lr", "5e-4"], "group": "C", "license": "CLEARED", "note": "cleared only, ConvNeXt-Atto backbone"},
        "c4_cleared_edgenext": {"args": [*cleared, *evals, *base, "--backbone", "edgenext_xx_small.in1k", "--epochs", "40", "--lr", "1e-3"], "group": "C", "license": "CLEARED", "note": "cleared only, EdgeNeXt-XXS backbone"},
        "t1_teacher_mixed": {"args": [*mixed, *evals, *base, "--backbone", "tf_efficientnetv2_s.in21k_ft_in1k", "--epochs", "12", "--lr", "5e-4"], "group": "B", "license": "RSCD", "note": "big teacher (EfficientNetV2-S), mixed data; not for the app"},
        "s1_student_kd_mixed": {"args": [*mixed, *evals, *base, "--epochs", "20", "--teacher", "{OUT}/t1_teacher_mixed.pt", "--kd-alpha", "0.5"], "group": "B", "license": "RSCD", "note": "MobileNetV4-Conv-Small student distilled from t1 on mixed data"},
        "t2_teacher_cleared": {"args": [*cleared, *evals, *base, "--backbone", "tf_efficientnetv2_s.in21k_ft_in1k", "--epochs", "30", "--lr", "5e-4"], "group": "B", "license": "CLEARED", "note": "big teacher on cleared data only"},
        "s2_student_kd_cleared": {"args": [*cleared, *evals, *base, "--epochs", "40", "--teacher", "{OUT}/t2_teacher_cleared.pt", "--kd-alpha", "0.5"], "group": "B", "license": "CLEARED", "note": "student distilled from t2; RSCD-free"},
        "s3_student_convnext_kd_cleared": {"args": [*cleared, *evals, *base, "--backbone", "convnext_atto.d2_in1k", "--epochs", "40", "--lr", "5e-4", "--teacher", "{OUT}/t2_teacher_cleared.pt", "--kd-alpha", "0.5"], "group": "C", "license": "CLEARED", "note": "ConvNeXt-Atto student distilled from the cleared teacher t2 (RSCD-free)"},
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--group", default="", help="A or B; empty runs only --only")
    parser.add_argument("--only", default="", help="comma list of variant names")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--train-cap", type=int, default=3500)
    parser.add_argument("--val-cap", type=int, default=300)
    parser.add_argument("--test-cap", type=int, default=500)
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--batch", type=int, default=128)
    parser.add_argument("--quick", action="store_true", help="tiny caps and 1 epoch to check the pipeline")
    args = parser.parse_args()
    work, out = args.work, args.out
    cache = work / "cache"
    catalog = variants(cache)
    if args.list:
        print(json.dumps({k: {x: v[x] for x in ("group", "license", "note")} for k, v in catalog.items()}, indent=1))
        return 0
    out.mkdir(parents=True, exist_ok=True)
    py = sys.executable
    started = time.time()
    timings: dict[str, float] = {}

    caps = ["--train-cap", "60", "--val-cap", "20", "--test-cap", "20"] if args.quick else ["--train-cap", str(args.train_cap), "--val-cap", str(args.val_cap), "--test-cap", str(args.test_cap)]
    if not (work / "data_report.json").exists():
        run([py, "ml/kaggle/prepare_data.py", "--work", str(work), "--seed", str(args.seed), *caps])
    if not (work / "cleared_report.json").exists():
        run([py, "ml/ws17/prepare_cleared.py", "--work", str(work)])
    shutil.copy(work / "data_report.json", out / "data_report.json")
    shutil.copy(work / "cleared_report.json", out / "cleared_report.json")
    timings["prepare_seconds"] = round(time.time() - started)

    manifests = work / "manifests"
    t0 = time.time()
    for name in CACHE_SETS:
        manifest = manifests / f"{name}.csv"
        if not manifest.exists() or (cache / f"{name}.json").exists():
            continue
        count = cache_module.build(manifest, cache / name, workers=4)
        print("cached", name, count, flush=True)
    for name in TEST_SETS:
        shutil.copy(manifests / f"{name}.csv", out / f"manifest.{name}.csv") if (manifests / f"{name}.csv").exists() else None
    timings["cache_seconds"] = round(time.time() - t0)
    free = shutil.disk_usage(work).free // 2**30
    print("free GB after caches", free, flush=True)

    wanted = [n for n, v in catalog.items() if (args.only and n in args.only.split(",")) or (args.group and v["group"] == args.group and not args.only)]
    for name in wanted:
        spec = catalog[name]
        argv = [a.replace("{OUT}", str(out)) for a in spec["args"]]
        argv = [a for a in argv if not (a.startswith("--eval=") and not (cache / f"{a.split('=')[1]}.json").exists())]
        argv = [a for a in argv if not (a.startswith("--train=") and not (cache / f"{a.split('=')[1]}.json").exists())]
        argv = [a for a in argv if not (a.startswith("--val=") and not Path(a[len("--val="):] + ".json").exists())]
        if args.quick:
            argv = [("1" if prev == "--epochs" else a) for prev, a in zip([""] + argv[:-1], argv)]
        t = time.time()
        if not (out / f"{name}.pt").exists():
            try:
                run([py, "ml/ws17/fast_train.py", *argv, "--batch", str(args.batch), "--seed", str(args.seed), "--out", str(out / name)], out / f"{name}.train.log")
            except SystemExit as failure:
                print(f"VARIANT FAILED {name}: {failure}", flush=True)
                timings[f"{name}_failed"] = 1
                continue
        timings[f"{name}_seconds"] = round(time.time() - t)
        (out / "variants.json").write_text(json.dumps({n: {x: catalog[n][x] for x in ("group", "license", "note")} for n in catalog}, indent=1))
        (out / "progress.json").write_text(json.dumps(timings, indent=1))

    backbones = sorted({a for v in catalog.values() for prev, a in zip([""] + v["args"][:-1], v["args"]) if prev == "--backbone"} | {SMALL})
    if args.group in ("A", "B", "") and (args.group == "B" or args.only == ""):
        try:
            subprocess.run([py, "-m", "pip", "install", "-q", "coremltools"], check=False)
            run([py, "ml/ws17/model_cost.py", *[x for b in backbones for x in ("--backbone", b)], "--out", str(out / f"cost.{args.group or 'x'}.json")], out / "cost.log")
        except SystemExit as failure:
            print("cost step failed:", failure, flush=True)

    timings["total_seconds"] = round(time.time() - started)
    env = {"python": platform.python_version(), "platform": platform.platform()}
    try:
        import timm
        import torch

        env |= {"torch": torch.__version__, "timm": timm.__version__, "cuda": torch.cuda.get_device_name(0) if torch.cuda.is_available() else None}
    except ImportError:
        pass
    (out / "run_info.json").write_text(json.dumps({"args": {k: str(v) for k, v in vars(args).items()}, "timings": timings, "env": env, "commit": subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()}, indent=1) + "\n")
    print(json.dumps(timings), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
