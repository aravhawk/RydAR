#!/usr/bin/env python3
"""Make deterministic 224x224 test images for the Core ML parity run (WS19). Seeded, no downloads."""
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
rng = np.random.default_rng(19)
def save(name, a): Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGB").save(out / f"{name}.png")
for i in range(4):
    save(f"noise-{i}", rng.integers(0, 256, (224, 224, 3)))
y, x = np.mgrid[0:224, 0:224]
save("gradient-h", np.stack([x * 255 / 223] * 3, -1))
save("gradient-v", np.stack([y * 255 / 223, y * 128 / 223, 255 - y * 255 / 223], -1))
save("flat-gray", np.full((224, 224, 3), 128))
save("flat-dark", np.full((224, 224, 3), 20))
save("flat-bright", np.full((224, 224, 3), 235))
save("checker", np.stack([((x // 14 + y // 14) % 2) * 255] * 3, -1))
for i in range(2):
    base = Image.fromarray(rng.integers(0, 256, (224, 224, 3)).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(6 + 6 * i))
    a = np.asarray(base).astype(float)
    a = (a - a.mean()) * (3 + i) + 110
    save(f"smooth-noise-{i}", a)
road = np.zeros((224, 224, 3)); road[:100] = (150, 190, 235); road[100:] = (95, 92, 90)
road[100:] += rng.normal(0, 14, road[100:].shape)
save("road-like-asphalt", road)
gravel = np.zeros((224, 224, 3)); gravel[:90] = (170, 200, 230); gravel[90:] = (160, 140, 110)
gravel[90:] += rng.normal(0, 38, gravel[90:].shape)
save("road-like-gravel", gravel)
