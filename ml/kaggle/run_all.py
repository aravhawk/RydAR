#!/usr/bin/env python3
"""Prepare data, train four models, evaluate them on held-out sets, write results.

    python3 ml/kaggle/run_all.py --work /kaggle/temp/rydar --out /kaggle/working/out

Experiments (all use the same architecture, seed, and optimizer; checkpoint = best
epoch on rscd_val, which are whole days that are not in train or test):
  e1_rscd_noaug      RSCD train days, no augmentation
  e2_rscd_strongaug  RSCD train days, strong augmentation
  e3_rscd_rtk_strong RSCD train days + RTK train blocks, strong augmentation, dataset-balanced sampling
  e4_rtk_only_strong RTK train blocks only (material head only), strong augmentation, last epoch

Every checkpoint is scored with ml/eval_arkansas.py on:
  rscd_test_days   held-out days of RSCD (capped sample)           same country, other days
  rscd_testseq     official 12 test sequences, June-July 2022       same cars and cities, later months
  rtk_heldout      held-out 50-frame blocks of RTK                   other country, same routes as RTK train
  rtk_all          all RTK, only for models that never saw RTK       other country, zero-shot
and e1-e3 get a synthetic corruption check on rscd_test_days.
"""

from __future__ import annotations

import argparse
import json
import platform
import subprocess
import sys
import time
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
ROOT = ML.parent


def run(cmd: list[str], log: Path | None = None) -> None:
    print("$", " ".join(cmd), flush=True)
    started = time.time()
    if log is None:
        subprocess.run(cmd, check=True, cwd=ROOT)
    else:
        with log.open("w") as handle:
            proc = subprocess.run(cmd, cwd=ROOT, stdout=handle, stderr=subprocess.STDOUT)
        if proc.returncode:
            print(log.read_text()[-3000:], flush=True)
            raise SystemExit(f"failed: {' '.join(cmd)}")
    print(f"  done in {time.time() - started:.0f}s", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--epochs", type=int, default=8)
    parser.add_argument("--rtk-epochs", type=int, default=30)
    parser.add_argument("--batch", type=int, default=128)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--device", default="cuda", help="cuda on Kaggle; cpu only for a local dry run")
    parser.add_argument("--train-cap", type=int, default=3500, help="max RSCD train images per class")
    parser.add_argument("--val-cap", type=int, default=300)
    parser.add_argument("--test-cap", type=int, default=500)
    parser.add_argument("--quick", action="store_true", help="tiny caps and 1 epoch, to check the pipeline")
    parser.add_argument("--only", default="", help="comma-separated experiment names to run")
    args = parser.parse_args()
    py = sys.executable
    out, work = args.out, args.work
    out.mkdir(parents=True, exist_ok=True)
    manifests = work / "manifests"
    caps = ["--train-cap", "60", "--val-cap", "20", "--test-cap", "20"] if args.quick else [
        "--train-cap", str(args.train_cap), "--val-cap", str(args.val_cap), "--test-cap", str(args.test_cap)]
    started = time.time()

    if not (work / "data_report.json").exists() or args.quick:
        run([py, "ml/kaggle/prepare_data.py", "--work", str(work), "--seed", str(args.seed), *caps])
    (out / "data_report.json").write_text((work / "data_report.json").read_text())
    timings = {"prepare_seconds": round(time.time() - started)}

    epochs = 1 if args.quick else args.epochs
    rtk_epochs = 2 if args.quick else args.rtk_epochs
    m = lambda name: str(manifests / f"{name}.csv")  # noqa: E731
    common = ["--batch", str(args.batch), "--workers", str(args.workers), "--seed", str(args.seed), "--device", args.device] + (["--amp"] if args.device == "cuda" else [])
    experiments = {
        "e1_rscd_noaug": (["--dataset", f"manifest={m('rscd_train')}", "--aug", "none", "--epochs", str(epochs)], "best"),
        "e2_rscd_strongaug": (["--dataset", f"manifest={m('rscd_train')}", "--aug", "strong", "--epochs", str(epochs)], "best"),
        "e3_rscd_rtk_strong": ([
            "--dataset", f"manifest={m('rscd_train')}", "--dataset", f"manifest={m('rtk_train')}",
            "--aug", "strong", "--sampler", "dataset_balanced", "--epochs", str(epochs)], "best"),
        "e4_rtk_only_strong": (["--dataset", f"manifest={m('rtk_train')}", "--aug", "strong", "--epochs", str(rtk_epochs)], "last"),
    }
    wanted = [n for n in experiments if not args.only or n in args.only.split(",")]
    eval_sets = {
        "rscd_test_days": "folder,clock_period,day",
        "rscd_testseq": "clock_period,day",
        "rtk_heldout": "",
        "rtk_all": "",
    }
    for name in wanted:
        flags, select = experiments[name]
        ckpt = out / f"{name}.pt"
        t0 = time.time()
        if not ckpt.exists():
            run([py, "ml/train_multi.py", *flags, *common, "--val-dataset", f"manifest={m('rscd_val')}", "--select", select,
                 "--out", str(ckpt)], out / f"{name}.train.log")
        timings[f"{name}_train_seconds"] = round(time.time() - t0)
        for set_name, conditions in eval_sets.items():
            if set_name == "rtk_all" and name in ("e3_rscd_rtk_strong", "e4_rtk_only_strong"):
                continue  # these trained on part of RTK
            run([py, "ml/eval_arkansas.py", "--labels", m(set_name), "--checkpoint", str(ckpt), "--device", args.device,
                 "--batch", "256", "--conditions", conditions, "--resamples", "300" if args.quick else "1000",
                 "--cond-resamples", "100" if args.quick else "300",
                 "--title", f"{name} on {set_name} (NOT an Arkansas result)",
                 "--out", str(out / f"{name}.{set_name}")], out / f"{name}.{set_name}.log")
    corrupt = [str(out / f"{n}.pt") for n in ("e1_rscd_noaug", "e2_rscd_strongaug", "e3_rscd_rtk_strong") if (out / f"{n}.pt").exists()]
    if corrupt:
        cmd = [py, "ml/eval_corruptions.py", "--dataset", f"manifest={m('rscd_test_days')}", "--split", "all", "--limit", "1500",
               "--device", args.device, "--out", str(out / "corruptions")]
        for c in corrupt:
            cmd += ["--checkpoint", c]
        run(cmd, out / "corruptions.log")
    timings["total_seconds"] = round(time.time() - started)
    env = {"python": platform.python_version(), "platform": platform.platform()}
    try:
        import timm
        import torch

        env |= {"torch": torch.__version__, "timm": timm.__version__, "cuda": torch.cuda.get_device_name(0) if torch.cuda.is_available() else None}
    except ImportError:
        pass
    (out / "run_info.json").write_text(json.dumps({"args": {k: str(v) for k, v in vars(args).items()}, "timings": timings, "env": env}, indent=2) + "\n")
    print(json.dumps(timings), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
