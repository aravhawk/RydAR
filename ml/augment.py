"""Weather, lighting, and camera augmentation for road crops.

Every op takes (PIL RGB image, random.Random, strength in 0..1) and returns a
PIL RGB image of the same size, except dash_crop, which returns a different
view of the same road. They imitate what a phone or dash camera does to the
same road: it does not change what the road surface is. Rain streaks on a dry
road stay a dry-road label. No op paints water, snow, or gravel onto a road.

Pick a preset (none, light, strong) or pass a JSON file. The JSON maps an op
name to {"p": probability, "strength": [low, high]}, for example
  {"fog": {"p": 0.2, "strength": [0.2, 0.6]}, "jpeg": {"p": 0.5, "strength": [0.3, 1.0]}}
Ops not named are off. Print a visual grid with ml/augment_grid.py.
"""

from __future__ import annotations

import io
import json
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


def _arr(image: Image.Image) -> np.ndarray:
    return np.asarray(image, dtype=np.float32) / 255.0


def _img(array: np.ndarray) -> Image.Image:
    return Image.fromarray((np.clip(array, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), "RGB")


def rain_streaks(image, rng, s):
    width, height = image.size
    overlay = Image.new("L", image.size, 0)
    draw = ImageDraw.Draw(overlay)
    count = int((30 + 220 * s) * (width * height) / (224 * 224))
    slant = rng.uniform(-0.25, 0.25)
    for _ in range(count):
        x, y = rng.uniform(0, width), rng.uniform(-0.2 * height, height)
        length = rng.uniform(0.05, 0.18) * height
        draw.line((x, y, x + slant * length, y + length), fill=rng.randint(90, 200), width=1)
    overlay = overlay.filter(ImageFilter.GaussianBlur(0.6))
    streak = _arr(overlay.convert("RGB")) * (0.2 + 0.25 * s)
    base = _arr(image) * (1.0 - 0.18 * s)
    haze = 0.10 * s
    return _img(base + streak + haze * 0.8)


def fog(image, rng, s):
    width, height = image.size
    top = np.linspace(1.0, 0.35, height, dtype=np.float32)[:, None, None]
    alpha = np.clip((0.15 + 0.7 * s) * top, 0, 0.95)
    tone = rng.uniform(0.72, 0.9)
    return _img(_arr(image) * (1 - alpha) + tone * alpha)


def glare(image, rng, s):
    width, height = image.size
    cx, cy = rng.uniform(0, width), rng.uniform(0, height * 0.7)
    sigma = rng.uniform(0.12, 0.3) * max(width, height)
    xs = np.arange(width, dtype=np.float32)[None, :]
    ys = np.arange(height, dtype=np.float32)[:, None]
    blob = np.exp(-((xs - cx) ** 2 + (ys - cy) ** 2) / (2 * sigma**2))[..., None]
    tint = np.array([1.0, 0.97, 0.88], dtype=np.float32)
    bloom = _arr(image.filter(ImageFilter.GaussianBlur(max(2.0, 0.03 * width)))) * 0.3 * s
    return _img(_arr(image) + blob * tint * (0.2 + 0.5 * s) + bloom * blob)


def low_light(image, rng, s):
    gain = 1.0 - 0.65 * s
    gamma = 1.0 + 0.5 * s
    dark = (_arr(image) ** gamma) * gain
    shot = np.random.default_rng(rng.getrandbits(32)).normal(size=dark.shape).astype(np.float32)
    sigma = (0.01 + 0.07 * s) * (0.4 + np.sqrt(np.clip(dark, 0, 1)))
    return _img(dark + shot * sigma)


def motion_blur(image, rng, s):
    steps = 2 + int(12 * s)
    angle = rng.uniform(-0.35, 0.35) if rng.random() < 0.7 else rng.uniform(0, np.pi)
    array = _arr(image)
    out = np.zeros_like(array)
    for k in range(steps):
        t = (k - (steps - 1) / 2.0)
        dx, dy = int(round(t * np.cos(angle))), int(round(t * np.sin(angle)))
        out += np.roll(np.roll(array, dy, axis=0), dx, axis=1)
    return _img(out / steps)


def jpeg(image, rng, s):
    quality = int(95 - 80 * s)
    buffer = io.BytesIO()
    image.save(buffer, "JPEG", quality=max(8, quality))
    buffer.seek(0)
    return Image.open(buffer).convert("RGB")


def white_balance(image, rng, s):
    warm = rng.uniform(-1, 1) * 0.25 * s
    tint = rng.uniform(-1, 1) * 0.12 * s
    gains = np.array([1 + warm, 1 + tint, 1 - warm], dtype=np.float32)
    return _img(_arr(image) * gains)


def rolling_exposure(image, rng, s):
    """Row-wise gain drift, like auto exposure catching up or flicker banding."""
    height = image.size[1]
    rows = np.arange(height, dtype=np.float32) / max(height - 1, 1)
    ramp = rng.uniform(-1, 1) * 0.5 * s * (rows - 0.5)
    band = 0.12 * s * np.sin(2 * np.pi * (rng.uniform(1, 4) * rows + rng.random()))
    gain = np.clip(1.0 + ramp + band * (rng.random() < 0.5), 0.3, 2.0)[:, None, None]
    return _img(_arr(image) * gain)


def dash_crop(image, rng, s):
    """A different crop of the road, plus a dark dash or hood edge at the bottom.

    The phone mount is not the same on every car, so the road fills more or less
    of the crop. The crop keeps the lower-center and returns to the same size.
    """
    width, height = image.size
    scale = 1.0 - rng.uniform(0.0, 0.35) * s
    new_w, new_h = max(8, int(width * scale)), max(8, int(height * scale * rng.uniform(0.9, 1.0)))
    left = int((width - new_w) * rng.uniform(0.2, 0.8))
    top = int((height - new_h) * rng.uniform(0.0, 1.0))
    out = image.crop((left, top, left + new_w, top + new_h)).resize(image.size, Image.BILINEAR)
    if rng.random() < 0.5 * s:
        band = int(height * rng.uniform(0.04, 0.16) * s)
        if band > 0:
            array = _arr(out)
            fade = np.linspace(0.0, 0.85, band, dtype=np.float32)[:, None, None]
            array[-band:] = array[-band:] * (1 - fade) + 0.04 * fade
            out = _img(array)
    return out


OPS = {
    "rain_streaks": rain_streaks,
    "fog": fog,
    "glare": glare,
    "low_light": low_light,
    "motion_blur": motion_blur,
    "jpeg": jpeg,
    "white_balance": white_balance,
    "rolling_exposure": rolling_exposure,
    "dash_crop": dash_crop,
}
ORDER = ("dash_crop", "rolling_exposure", "white_balance", "fog", "rain_streaks", "glare", "low_light", "motion_blur", "jpeg")

PRESETS: dict[str, dict] = {
    "none": {},
    "light": {
        "dash_crop": {"p": 0.3, "strength": [0.0, 0.5]},
        "rolling_exposure": {"p": 0.2, "strength": [0.0, 0.5]},
        "white_balance": {"p": 0.4, "strength": [0.0, 0.6]},
        "low_light": {"p": 0.1, "strength": [0.0, 0.4]},
        "motion_blur": {"p": 0.15, "strength": [0.0, 0.4]},
        "jpeg": {"p": 0.3, "strength": [0.0, 0.5]},
    },
    "strong": {
        "dash_crop": {"p": 0.5, "strength": [0.1, 1.0]},
        "rolling_exposure": {"p": 0.35, "strength": [0.1, 1.0]},
        "white_balance": {"p": 0.6, "strength": [0.1, 1.0]},
        "fog": {"p": 0.12, "strength": [0.1, 0.7]},
        "rain_streaks": {"p": 0.15, "strength": [0.1, 0.8]},
        "glare": {"p": 0.15, "strength": [0.1, 0.9]},
        "low_light": {"p": 0.2, "strength": [0.1, 0.9]},
        "motion_blur": {"p": 0.25, "strength": [0.1, 0.8]},
        "jpeg": {"p": 0.5, "strength": [0.1, 1.0]},
    },
}


def load_config(spec: str | None) -> dict:
    """spec is a preset name, a JSON file path, or None (same as none)."""
    if not spec:
        return {}
    if spec in PRESETS:
        return PRESETS[spec]
    config = json.loads(Path(spec).read_text())
    unknown = set(config) - set(OPS)
    if unknown:
        raise ValueError(f"Unknown augmentation ops {sorted(unknown)}; choose from {sorted(OPS)}")
    return config


def apply(image: Image.Image, config: dict, rng: random.Random, force: dict[str, float] | None = None) -> Image.Image:
    """Run the configured ops in a fixed order. force maps op name to a strength
    and runs that op regardless of probability (used by the sample grid)."""
    image = image.convert("RGB")
    for name in ORDER:
        if force is not None and name in force:
            image = OPS[name](image, rng, force[name])
            continue
        entry = config.get(name)
        if entry is None or rng.random() >= entry.get("p", 0.0):
            continue
        low, high = entry.get("strength", [0.0, 1.0])
        image = OPS[name](image, rng, rng.uniform(low, high))
    return image
