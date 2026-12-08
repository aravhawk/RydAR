#!/usr/bin/env python3
"""Decode a manifest once into a uint8 array so training never touches JPEG decoding again.

    python3 ml/ws17/cache.py --manifest m/rscd_train.csv --out cache/rscd_train

Writes <out>.u8.npy of shape (N, 224, 224, 3) (cropped like the phone when the row says crop=dash, then
stretched to 224x224) and <out>.json with the manifest rows in the same order. 78k images take 11.7 GB, so a
Kaggle notebook keeps it on /kaggle/temp.
"""

from __future__ import annotations

import argparse
import csv
import json
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))

import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

from datasets import DASH_CROP  # noqa: E402

SIZE = 224


def decode(row: dict) -> np.ndarray:
    image = Image.open(row["image"]).convert("RGB")
    if (row.get("crop") or "dash").strip().lower() != "none":
        w, h = image.size
        left, top, right, bottom = DASH_CROP
        image = image.crop((int(left * w), int(top * h), int(right * w), int(bottom * h)))
    return np.asarray(image.resize((SIZE, SIZE), Image.BILINEAR), dtype=np.uint8)


def build(manifest: Path, out: Path, workers: int = 4, limit: int = 0) -> int:
    with manifest.open(newline="") as handle:
        rows = list(csv.DictReader(handle))
    if limit:
        rows = rows[:limit]
    if not rows:
        return 0
    out.parent.mkdir(parents=True, exist_ok=True)
    array = np.lib.format.open_memmap(str(out) + ".u8.npy", mode="w+", dtype=np.uint8, shape=(len(rows), SIZE, SIZE, 3))
    with ThreadPoolExecutor(workers) as pool:
        for i, pixels in enumerate(pool.map(decode, rows, chunksize=64)):
            array[i] = pixels
    array.flush()
    Path(str(out) + ".json").write_text(json.dumps(rows))
    return len(rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args()
    print(build(args.manifest, args.out, args.workers, args.limit), "images cached")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
