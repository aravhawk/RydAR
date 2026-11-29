#!/usr/bin/env python3
"""Write a PNG grid of augmentations: one row per source image, one column per op.

    python3 ml/augment_grid.py --images ml/data/rscd-subset --out docs/results/ws5-augmentation-grid.png

Columns: the original, each op at the given strength, then two random draws of
the chosen preset. The source images are not stored in the repo; the grid is.
"""

from __future__ import annotations

import argparse
import random
from pathlib import Path

from PIL import Image, ImageDraw

import augment

CELL = 224


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--images", type=Path, required=True, help="Folder searched recursively for jpg/png")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--rows", type=int, default=4)
    parser.add_argument("--strength", type=float, default=0.8)
    parser.add_argument("--preset", default="strong", help="Preset name or JSON path for the last two columns")
    parser.add_argument("--seed", type=int, default=7)
    args = parser.parse_args()

    files = sorted(p for p in args.images.rglob("*") if p.suffix.lower() in {".jpg", ".jpeg", ".png"})
    if not files:
        raise SystemExit(f"No images under {args.images}")
    rng = random.Random(args.seed)
    sources = rng.sample(files, min(args.rows, len(files)))
    config = augment.load_config(args.preset)
    names = ["original", *augment.ORDER, f"{args.preset} #1", f"{args.preset} #2"]
    label_h = 18
    sheet = Image.new("RGB", (CELL * len(names), (CELL + label_h) * len(sources) + label_h), "white")
    draw = ImageDraw.Draw(sheet)
    for col, name in enumerate(names):
        shown = name if name in ("original",) or " #" in name else f"{name} {args.strength:g}"
        draw.text((col * CELL + 4, 3), shown, fill="black")
    for row, path in enumerate(sources):
        image = Image.open(path).convert("RGB").resize((CELL, CELL), Image.BILINEAR)
        y = label_h + row * (CELL + label_h)
        cells = [image]
        cells += [augment.apply(image, {}, random.Random(args.seed + row), force={op: args.strength}) for op in augment.ORDER]
        cells += [augment.apply(image, config, random.Random(args.seed * 100 + row * 2 + k)) for k in range(2)]
        for col, cell in enumerate(cells):
            sheet.paste(cell, (col * CELL, y))
        draw.text((4, y + CELL + 3), str(path.name)[:60], fill="gray")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(args.out)
    print(f"Wrote {args.out} ({sheet.size[0]}x{sheet.size[1]}) from {len(sources)} images, seed {args.seed}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
