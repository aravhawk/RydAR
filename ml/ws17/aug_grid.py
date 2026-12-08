#!/usr/bin/env python3
"""PNG grid of ml/ws17/gpu_aug.py ops on a few cached images: one row per image, one column per op at strength 0.8."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import numpy as np
import torch
from PIL import Image, ImageDraw

import gpu_aug


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--rows", type=int, default=3)
    args = parser.parse_args()
    pixels = np.load(args.cache + ".u8.npy", mmap_mode="r")
    picks = np.linspace(0, len(pixels) - 1, args.rows).astype(int)
    base = torch.from_numpy(np.stack([pixels[i] for i in picks])).permute(0, 3, 1, 2).float() / 255.0
    torch.manual_seed(3)
    ops = ["original", *gpu_aug.ORDER]
    sheet = Image.new("RGB", (224 * len(ops), 224 * args.rows + 16), "white")
    draw = ImageDraw.Draw(sheet)
    for c, name in enumerate(ops):
        draw.text((c * 224 + 4, 2), name, fill="black")
        out = base if name == "original" else gpu_aug.OPS[name](base.clone(), torch.full((args.rows,), 0.8)).clamp(0, 1)
        for r in range(args.rows):
            tile = Image.fromarray((out[r].permute(1, 2, 0).numpy() * 255).astype(np.uint8))
            sheet.paste(tile, (c * 224, 16 + r * 224))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(args.out)
    print("wrote", args.out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
