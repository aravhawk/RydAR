#!/usr/bin/env python3
"""Parity check of a converted Core ML package against its PyTorch checkpoint, on Linux.

    python3 ml/ws17/check_package.py out/RoadSurfaceV2.mlpackage runs/m1.pt --manifest m/rtkq_test.csv

Scores 24 images from the manifest with the checkpoint (ml/ws17/predict.py path) and with the package (evaluated by
ml/coreml_ref.py), and prints the largest probability difference and the argmax flips for each head. This checks
the conversion graph, not the Neural Engine: run the same package on a Mac for that.
"""

import argparse
import csv
import sys
from pathlib import Path

import numpy as np
import torch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from coreml_ref import CoreMLRef  # noqa: E402
from predict import load_image, load_model  # noqa: E402

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("package")
parser.add_argument("checkpoint")
parser.add_argument("--manifest", type=Path, required=True)
parser.add_argument("--images", type=int, default=24)
args = parser.parse_args()
rows = list(csv.DictReader(args.manifest.open(newline="")))
rows = rows[:: max(1, len(rows) // args.images)][: args.images]
x = torch.from_numpy(np.stack([np.asarray(load_image(r["image"], r["crop"] == "dash")).transpose(2, 0, 1) for r in rows])).float()
run, _ = load_model("ckpt:" + args.checkpoint)
reference, converted = run(x), CoreMLRef(args.package)(x)
worst = 0.0
for head, (p, q) in enumerate(zip(reference, converted)):
    q = q[:, : p.shape[1]]
    diff, flips = float((p - q).abs().max()), int((p.argmax(1) != q.argmax(1)).sum())
    worst = max(worst, diff)
    print(f"head {head}: max probability difference {diff:.5f}, argmax flips {flips} of {len(rows)}")
raise SystemExit(0 if worst < 0.01 else 1)
