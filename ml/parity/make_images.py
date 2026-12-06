#!/usr/bin/env python3
"""Writes the fixed images the Core ML parity check feeds to the road-surface model.

  python3 ml/parity/make_images.py --out ml/parity/images

The images are synthetic (gradients, seeded noise, blurred noise with speckle), generated here, so they carry no
license. They are not road photos. Parity only needs the same bytes going into both runtimes: the model does not have
to be right about them, the two runtimes only have to agree. Deterministic: rerunning writes identical files.
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

SIZE = 224


def blurred(rng, sigma, base, spread):
    noise = rng.integers(0, 255, (SIZE, SIZE, 3), dtype=np.uint8)
    image = Image.fromarray(noise).filter(ImageFilter.GaussianBlur(sigma))
    pixels = np.asarray(image).astype(np.float32)
    pixels = (pixels - 127.5) / 127.5 * spread + np.array(base, dtype=np.float32)
    return pixels.clip(0, 255).astype(np.uint8)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(20261130)
    ramp = np.linspace(0, 255, SIZE, dtype=np.float32)

    images = {}
    images["gradient-gray"] = np.repeat(np.repeat(ramp[None, :, None], SIZE, axis=0), 3, axis=2)
    images["gradient-warm"] = np.stack([np.tile(ramp, (SIZE, 1)), np.tile(ramp[::-1, None], (1, SIZE)) * 0.6, np.full((SIZE, SIZE), 70.0)], axis=2)
    images["noise-white"] = rng.integers(0, 255, (SIZE, SIZE, 3), dtype=np.uint8)
    checker = ((np.indices((SIZE, SIZE)).sum(axis=0) // 14) % 2) * 200 + 25
    images["checker"] = np.repeat(checker[:, :, None], 3, axis=2)
    asphalt = blurred(rng, 1.6, (72, 72, 76), 22).astype(np.float32)
    speckle = rng.random((SIZE, SIZE)) > 0.985
    asphalt[speckle] += 70
    images["asphalt-like"] = asphalt
    images["gravel-like"] = blurred(rng, 3.0, (150, 128, 100), 55)
    images["sky-like"] = np.stack([np.full((SIZE, SIZE), 110.0), np.full((SIZE, SIZE), 150.0) + np.tile(ramp[::-1, None], (1, SIZE)) * 0.3, np.full((SIZE, SIZE), 235.0)], axis=2)

    for name, pixels in images.items():
        Image.fromarray(np.asarray(pixels).clip(0, 255).astype(np.uint8), "RGB").save(args.out / f"{name}.png", optimize=True)
    print(f"wrote {len(images)} images to {args.out}")


if __name__ == "__main__":
    main()
