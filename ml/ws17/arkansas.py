#!/usr/bin/env python3
"""One command from the labeling tool's export to a scored (and optionally fine-tuned) dash model.

    python3 ml/ws17/arkansas.py --labels ml/data/arkansas/frames/labels.csv --out ml/runs/arkansas \
        --model shipped-exactnorm --model ckpt:ml/runs/m1.pt            # score only
    python3 ml/ws17/arkansas.py --labels labels.csv --out ml/runs/arkansas --model ckpt:ml/runs/m1.pt \
        --finetune ml/runs/m1.pt --mix rtkq_train=/path/cache/rtkq_train:1.0                # fine-tune too

The labels file is the export of ml/labeling/label_server.py (the registry's `manifest` adapter, ml/datasets.py).
Every frame joins a block (its video plus 30 seconds of video time), and whole blocks go to train, val, or test
(60/15/25 percent, seeded), never single frames, so a drive does not leak across the split. Writes
<out>/manifests/arkansas_{train,val,test}.csv, scores each --model on the test blocks into
<out>/preds/<model>.arkansas_test.csv, and prints accuracy with 95% intervals per head. Report these numbers
as "Arkansas test frames, N videos", never as a general Arkansas accuracy.

--finetune CKPT starts fast_train.py from that checkpoint on the Arkansas train blocks (plus any --mix cache,
for example the cleared sets, so the model does not forget them), selects on the Arkansas val blocks, and scores
the result on the same test blocks as <out>/finetuned.pt. It runs on a GPU; on a Mac use --device mps.
"""

from __future__ import annotations

import argparse
import csv
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

from datasets import _bucket  # noqa: E402


def run(cmd: list[str]) -> None:
    print("$", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True)


def block_of(row: dict) -> str:
    video = (row.get("video") or row.get("group") or "video").strip()
    try:
        return f"{video}:{int(float(row.get('t_sec') or 0) // 30)}"
    except ValueError:
        return video


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--labels", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--model", action="append", default=[], help="shipped, shipped-exactnorm, or ckpt:PATH; repeatable")
    parser.add_argument("--finetune", default="", help="checkpoint to fine-tune on the Arkansas train blocks")
    parser.add_argument("--mix", action="append", default=[], help="name=cachePrefix[:weight] added to the fine-tune training set")
    parser.add_argument("--backbone", default="", help="backbone of the --finetune checkpoint when it is not the default MobileNetV4-Small")
    parser.add_argument("--epochs", type=int, default=8)
    parser.add_argument("--device", default="auto")
    parser.add_argument("--seed", type=int, default=17)
    args = parser.parse_args()
    py = sys.executable

    with args.labels.open(newline="") as handle:
        rows = list(csv.DictReader(handle))
    base = args.labels.parent
    for row in rows:
        image = Path(row["image"])
        row["image"] = str(image if image.is_absolute() else base / image)
        row["group"] = block_of(row)
        row["source"] = row.get("source") or "arkansas"
        row["crop"] = row.get("crop") or "dash"
    fields = list(rows[0].keys())
    manifests = args.out / "manifests"
    manifests.mkdir(parents=True, exist_ok=True)
    parts = {"train": [], "val": [], "test": []}
    for row in rows:
        u = _bucket("arkansas:" + row["group"], args.seed)
        parts["train" if u < 0.6 else "val" if u < 0.75 else "test"].append(row)
    for side, part in parts.items():
        with (manifests / f"arkansas_{side}.csv").open("w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fields)
            writer.writeheader()
            writer.writerows(part)
    summary = {side: {"frames": len(part), "blocks": len({r["group"] for r in part}), "videos": len({(r.get("video") or "").strip() for r in part})} for side, part in parts.items()}
    print(json.dumps(summary), flush=True)

    models = list(args.model)
    if args.finetune:
        cache = args.out / "cache"
        for side in ("train", "val", "test"):
            run([py, str(HERE / "cache.py"), "--manifest", str(manifests / f"arkansas_{side}.csv"), "--out", str(cache / f"arkansas_{side}")])
        train = [f"--train=arkansas_train={cache / 'arkansas_train'}:1.0", *[f"--train={m}" for m in args.mix]]
        run([py, str(HERE / "fast_train.py"), *train, f"--val={cache / 'arkansas_val'}", f"--eval=arkansas_test={cache / 'arkansas_test'}", "--init", args.finetune, *(["--backbone", args.backbone] if args.backbone else []), "--lr", "3e-4", "--epochs", str(args.epochs), "--aug", "strong2", "--sampler", "dataset_balanced", "--device", args.device, "--seed", str(args.seed), "--out", str(args.out / "finetuned")])
        models.append(f"ckpt:{args.out / 'finetuned.pt'}")

    preds = args.out / "preds"
    for spec in models:
        name = spec.split(":", 1)[-1].rsplit("/", 1)[-1].removesuffix(".pt") if spec.startswith("ckpt:") else spec
        run([py, str(HERE / "predict.py"), "--model", spec, "--manifest", str(manifests / "arkansas_test.csv"), "--out", str(preds / f"{name}.arkansas_test.csv")])
    sys.path.insert(0, str(HERE))
    from slices import HEADS, Preds, head_numbers

    report = {"split": summary, "models": {}}
    for path in sorted(preds.glob("*.arkansas_test.csv")):
        p = Preds(path)
        report["models"][path.name.split(".")[0]] = {head: head_numbers(p, h, ci=True) for h, head in enumerate(HEADS) if head_numbers(p, h)["n"]}
    (args.out / "arkansas_report.json").write_text(json.dumps(report, indent=1) + "\n")
    for name, heads in report["models"].items():
        for head, r in heads.items():
            low, high = r["ci95"]["accuracy"]
            print(f"{name:28s} {head:9s} n={r['n']:5d} accuracy {r['accuracy']:.3f} [{low:.3f}, {high:.3f}] majority {r['majority_baseline']:.3f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
