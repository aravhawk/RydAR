#!/usr/bin/env python3
"""Score a model on a manifest and write one row per image with the manifest columns and the
softmax of every head. Models: `shipped` (the bundled Core ML package, run with ml/coreml_ref.py)
or a PyTorch checkpoint written by ml/train_multi.py or ml/ws17/fast_train.py.

    python3 ml/ws17/predict.py --model shipped --manifest m/rtk_all.csv --out preds/shipped.rtk_all.csv
    python3 ml/ws17/predict.py --model ckpt:runs/e2.pt --manifest m/rscd_testseq.csv --out preds/e2.testseq.csv

Images are cropped like the phone (lower-center when the manifest says crop=dash), stretched to
224x224 like VNImageCropAndScaleOption.scaleFill, then scored. Synthetic corruptions
(`--corrupt fog:0.7`) run ml/augment.py before scoring and are written as a column.
"""

from __future__ import annotations

import argparse
import csv
import random
import sys
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))

import numpy as np  # noqa: E402
import torch  # noqa: E402
from PIL import Image  # noqa: E402

import augment  # noqa: E402
from datasets import DASH_CROP  # noqa: E402
from labels import FRICTION, MATERIAL, UNEVEN, parse_head_label  # noqa: E402

HEAD_CLASSES = (MATERIAL, FRICTION, UNEVEN)
HEAD_NAMES = ("material", "friction", "uneven")


def load_image(path: str, crop: bool, size: int = 224) -> Image.Image:
    image = Image.open(path).convert("RGB")
    if crop:
        w, h = image.size
        left, top, right, bottom = DASH_CROP
        image = image.crop((int(left * w), int(top * h), int(right * w), int(bottom * h)))
    return image.resize((size, size), Image.BILINEAR)


def load_model(spec: str):
    """Returns (callable taking (N,3,224,224) float 0..255 RGB, returning 3 prob tensors, name)."""
    if spec in ("shipped", "shipped-exactnorm"):
        from coreml_ref import CoreMLRef

        ref = CoreMLRef(ML.parent / "ios" / "RydAR" / "RoadSurface.mlpackage")
        if spec == "shipped":
            return (lambda x: ref(x)), "shipped"
        # The package scales every channel by 1/(255*0.229) but training divided by 0.229, 0.224, 0.225.
        # This feeds the package pixels that undo that mismatch, i.e. what a corrected conversion computes.
        mean = torch.tensor((0.485, 0.456, 0.406)).view(1, 3, 1, 1)
        std = torch.tensor((0.229, 0.224, 0.225)).view(1, 3, 1, 1)
        scale, bias = 1.0 / (255.0 * 0.229), -mean / std
        return (lambda x: ref((((x / 255.0 - mean) / std) - bias) / scale)), "shipped-exactnorm"
    kind, _, path = spec.partition(":")
    if kind != "ckpt":
        raise SystemExit("model must be 'shipped', 'shipped-exactnorm' or 'ckpt:PATH'")
    blob = torch.load(path, map_location="cpu", weights_only=False)
    from roadnet import RoadNet

    backbone = blob.get("backbone")
    model = RoadNet(pretrained=False) if backbone is None else RoadNet(pretrained=False, backbone=backbone)
    model.load_state_dict(blob["state_dict"])
    model.eval()
    mean = torch.tensor(blob.get("mean", (0.485, 0.456, 0.406))).view(1, 3, 1, 1)
    std = torch.tensor(blob.get("std", (0.229, 0.224, 0.225))).view(1, 3, 1, 1)
    temps = [float(t) for t in blob.get("temperature", (1.0, 1.0, 1.0))]

    @torch.no_grad()
    def run(x):
        logits = model((x / 255.0 - mean) / std)
        return tuple(torch.softmax(l / t, dim=1) for l, t in zip(logits, temps))

    return run, Path(path).stem


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--model", required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--batch", type=int, default=64)
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--corrupt", default="", help="op:strength, one augment.py op applied before scoring (synthetic)")
    parser.add_argument("--seed", type=int, default=17)
    args = parser.parse_args()

    run, name = load_model(args.model)
    with args.manifest.open(newline="") as handle:
        rows = list(csv.DictReader(handle))
    if args.limit:
        rows = random.Random(args.seed).sample(rows, min(args.limit, len(rows)))
    op, _, strength = args.corrupt.partition(":")
    rng = random.Random(args.seed)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    header = list(rows[0].keys()) + [f"p_{h}_{c}" for h, cs in zip(HEAD_NAMES, HEAD_CLASSES) for c in cs]
    header += ["model", "corruption"]
    with args.out.open("w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(header)
        for start in range(0, len(rows), args.batch):
            chunk = rows[start : start + args.batch]
            images = []
            for row in chunk:
                image = load_image(row["image"], (row.get("crop") or "dash").strip().lower() != "none")
                if op:
                    image = augment.OPS[op](image, rng, float(strength))
                images.append(np.asarray(image, dtype=np.float32))
            batch = torch.from_numpy(np.stack(images)).permute(0, 3, 1, 2)
            probs = [p.numpy() for p in run(batch)]
            for i, row in enumerate(chunk):
                writer.writerow(list(row.values()) + [f"{v:.6f}" for p in probs for v in p[i]] + [name, args.corrupt])
    print(f"{name}: wrote {len(rows)} rows to {args.out}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
