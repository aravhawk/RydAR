#!/usr/bin/env python3
"""Synthetic robustness check: accuracy on clean images and on each augmentation.

    python3 ml/eval_corruptions.py --dataset rscd=ml/data/rscd --split val:0.25 --limit 600 \
        --checkpoint ml/runs/a.pt --checkpoint ml/runs/b.pt --out docs/results/ws5-corruptions

Takes the held-out cut of a dataset (the same cut train_multi.py makes with the
same --val-fraction and seed, so the images were never trained on), applies one
ml/augment.py op at a time at a fixed strength with a fixed seed, and reports
per-head accuracy for each checkpoint. The corruptions are synthetic. They show
whether a model tolerates the specific distortions the augmenter makes, and
that is a weaker claim than "works in the rain". Models trained with the same
augmenter are favored by construction. A real wet-weather Arkansas test set is
the evidence that matters.
"""

from __future__ import annotations

import argparse
import json
import random
from pathlib import Path

import numpy as np

import augment
import datasets
from eval_arkansas import run_checkpoint, split_heads
from labels import HEAD_NAMES


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dataset", action="append", required=True, help="name=path")
    parser.add_argument("--split", default="val:0.25", help="val:FRACTION (the held-out cut train_multi makes) or all (use every row of the dataset, for a manifest that is already a test set)")
    parser.add_argument("--limit", type=int, default=600)
    parser.add_argument("--checkpoint", action="append", type=Path, required=True)
    parser.add_argument("--strength", type=float, default=0.7)
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    rows = datasets.load_datasets(args.dataset)
    val = rows if args.split == "all" else datasets.split_samples(rows, float(args.split.partition(":")[2] or 0.1), args.seed)[1]
    if len(val) > args.limit:
        val = random.Random(args.seed).sample(val, args.limit)
    truth = np.array([s.target for s in val])
    conditions = ["clean", *augment.ORDER]
    report = {
        "label": "SYNTHETIC corruptions on held-out images. Not a road test. Not Arkansas.",
        "images": len(val),
        "strength": args.strength,
        "seed": args.seed,
        "checkpoints": {},
    }
    for checkpoint in args.checkpoint:
        per = {}
        for condition in conditions:
            rng = random.Random(args.seed)
            transform = None if condition == "clean" else (
                lambda image, op=condition, rng=rng: augment.OPS[op](image, rng, args.strength)
            )
            probs = split_heads(run_checkpoint(checkpoint, val, args.device, 32, 224, transform))
            entry = {}
            for h, name in enumerate(HEAD_NAMES):
                keep = truth[:, h] >= 0
                entry[name] = float((probs[h][keep].argmax(axis=1) == truth[keep][:, h]).mean())
            per[condition] = entry
        report["checkpoints"][str(checkpoint)] = per
    args.out.parent.mkdir(parents=True, exist_ok=True)
    (args.out.parent / (args.out.name + ".json")).write_text(json.dumps(report, indent=2) + "\n")

    lines = ["# Synthetic corruption check", "", f"{report['label']} {len(val)} held-out images, strength {args.strength}, seed {args.seed}.", ""]
    for checkpoint, per in report["checkpoints"].items():
        lines += [f"## {checkpoint}", "", "| Condition | material | friction | uneven | mean |", "|---|---|---|---|---|"]
        for condition, entry in per.items():
            values = [entry[n] for n in HEAD_NAMES]
            lines.append(f"| {condition} | " + " | ".join(f"{v:.3f}" for v in values) + f" | {sum(values) / 3:.3f} |")
        lines.append("")
    (args.out.parent / (args.out.name + ".md")).write_text("\n".join(lines) + "\n")
    print(f"Wrote {args.out}.md and {args.out}.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
