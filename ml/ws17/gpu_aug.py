"""Batched camera augmentation on the GPU.

ml/augment.py runs one PIL image at a time on the CPU, which kept a T4 at about a third of its speed in the WS5
run. This module applies the same kinds of effect to a whole (B, 3, H, W) float batch in 0..1, each sample with
its own random strength, so training is limited by the network and not by the data loader. The effects imitate
what a camera does to the same road (exposure, haze, blur, glare, sensor noise, mount and crop). None of them
paints water, snow or gravel onto a road, so the labels stay true. The implementations differ from
ml/augment.py on purpose: robustness is scored with the PIL ops, so training on this module is not training on
the test corruption.

Presets mirror ml/augment.py (none, light, strong) plus `strong2`, which adds sensor noise, small camera roll
and a mild perspective shift for mount angle.
"""

from __future__ import annotations

import math

import torch
import torch.nn.functional as F

PRESETS: dict[str, dict] = {
    "none": {},
    "light": {
        "dash_crop": (0.3, 0.0, 0.5), "rolling_exposure": (0.2, 0.0, 0.5), "white_balance": (0.4, 0.0, 0.6),
        "low_light": (0.1, 0.0, 0.4), "motion_blur": (0.15, 0.0, 0.4), "jpeg_like": (0.3, 0.0, 0.5),
    },
    "strong": {
        "dash_crop": (0.5, 0.1, 1.0), "rolling_exposure": (0.35, 0.1, 1.0), "white_balance": (0.6, 0.1, 1.0),
        "fog": (0.12, 0.1, 0.7), "rain_streaks": (0.15, 0.1, 0.8), "glare": (0.15, 0.1, 0.9),
        "low_light": (0.2, 0.1, 0.9), "motion_blur": (0.25, 0.1, 0.8), "jpeg_like": (0.5, 0.1, 1.0),
    },
    "strong2": {
        "dash_crop": (0.6, 0.1, 1.0), "rolling_exposure": (0.35, 0.1, 1.0), "white_balance": (0.6, 0.1, 1.0),
        "fog": (0.15, 0.1, 0.7), "rain_streaks": (0.2, 0.1, 0.8), "glare": (0.2, 0.1, 0.9),
        "low_light": (0.3, 0.1, 1.0), "motion_blur": (0.3, 0.1, 0.8), "jpeg_like": (0.5, 0.1, 1.0),
        "sensor_noise": (0.3, 0.1, 1.0),
    },
}
ORDER = ("dash_crop", "rolling_exposure", "white_balance", "fog", "rain_streaks", "glare", "low_light", "sensor_noise", "motion_blur", "jpeg_like")


def _u(n: int, lo: float, hi: float, device) -> torch.Tensor:
    return lo + (hi - lo) * torch.rand(n, device=device)


def _line_kernels(length: torch.Tensor, angle: torch.Tensor, size: int) -> torch.Tensor:
    """(B, size, size) normalized line kernels of per-sample length (pixels) and angle (radians)."""
    device = length.device
    axis = torch.arange(size, device=device, dtype=torch.float32) - (size - 1) / 2
    yy, xx = torch.meshgrid(axis, axis, indexing="ij")
    cos, sin = torch.cos(angle).view(-1, 1, 1), torch.sin(angle).view(-1, 1, 1)
    along = xx * cos + yy * sin
    across = -xx * sin + yy * cos
    kernel = ((along.abs() <= length.view(-1, 1, 1) / 2) & (across.abs() <= 0.7)).float()
    kernel[:, size // 2, size // 2] = 1.0
    return kernel / kernel.sum(dim=(1, 2), keepdim=True)


def _conv_per_sample(x: torch.Tensor, kernels: torch.Tensor) -> torch.Tensor:
    b, c, h, w = x.shape
    k = kernels.shape[-1]
    weight = kernels.unsqueeze(1).repeat_interleave(c, dim=0)
    out = F.conv2d(F.pad(x.reshape(1, b * c, h, w), (k // 2,) * 4, mode="reflect"), weight, groups=b * c)
    return out.reshape(b, c, h, w)


def dash_crop(x, s):
    b, _, h, w = x.shape
    device = x.device
    scale = 1.0 - _u(b, 0.0, 0.35, device) * s
    sx, sy = scale, scale * _u(b, 0.9, 1.0, device)
    tx = (1 - sx) * _u(b, -0.6, 0.6, device)
    ty = (1 - sy) * _u(b, -1.0, 1.0, device)
    roll = (_u(b, -1.0, 1.0, device) * 0.07 * s)
    cos, sin = torch.cos(roll), torch.sin(roll)
    theta = torch.stack([torch.stack([sx * cos, -sx * sin, tx], 1), torch.stack([sy * sin, sy * cos, ty], 1)], 1)
    grid = F.affine_grid(theta, x.shape, align_corners=False)
    out = F.grid_sample(x, grid, mode="bilinear", padding_mode="border", align_corners=False)
    rows = torch.linspace(0, 1, h, device=device).view(1, 1, h, 1)
    band = (_u(b, 0.04, 0.16, device) * s).view(b, 1, 1, 1)
    use = (torch.rand(b, device=device) < 0.5 * s).float().view(b, 1, 1, 1)
    fade = ((rows - (1 - band)) / band.clamp_min(1e-3)).clamp(0, 1) * 0.85 * use
    return out * (1 - fade) + 0.04 * fade


def rolling_exposure(x, s):
    b, _, h, _ = x.shape
    rows = torch.linspace(0, 1, h, device=x.device).view(1, 1, h, 1)
    ramp = _u(b, -1, 1, x.device).view(b, 1, 1, 1) * 0.5 * s.view(b, 1, 1, 1) * (rows - 0.5)
    freq = _u(b, 1, 4, x.device).view(b, 1, 1, 1)
    phase = torch.rand(b, 1, 1, 1, device=x.device)
    on = (torch.rand(b, 1, 1, 1, device=x.device) < 0.5).float()
    band = 0.12 * s.view(b, 1, 1, 1) * torch.sin(2 * math.pi * (freq * rows + phase)) * on
    return x * (1.0 + ramp + band).clamp(0.3, 2.0)


def white_balance(x, s):
    b = x.shape[0]
    warm = _u(b, -1, 1, x.device) * 0.25 * s
    tint = _u(b, -1, 1, x.device) * 0.12 * s
    gains = torch.stack([1 + warm, 1 + tint, 1 - warm], dim=1).view(b, 3, 1, 1)
    return x * gains


def fog(x, s):
    b, _, h, _ = x.shape
    top = torch.linspace(1.0, 0.35, h, device=x.device).view(1, 1, h, 1)
    alpha = ((0.15 + 0.7 * s).view(b, 1, 1, 1) * top).clamp(0, 0.95)
    tone = _u(b, 0.72, 0.9, x.device).view(b, 1, 1, 1)
    return x * (1 - alpha) + tone * alpha


def glare(x, s):
    b, _, h, w = x.shape
    device = x.device
    cx, cy = _u(b, 0, w, device).view(b, 1, 1), _u(b, 0, h * 0.7, device).view(b, 1, 1)
    sigma = _u(b, 0.12, 0.3, device).view(b, 1, 1) * max(h, w)
    xs = torch.arange(w, device=device).view(1, 1, w).float()
    ys = torch.arange(h, device=device).view(1, h, 1).float()
    blob = torch.exp(-((xs - cx) ** 2 + (ys - cy) ** 2) / (2 * sigma**2)).unsqueeze(1)
    tint = torch.tensor([1.0, 0.97, 0.88], device=device).view(1, 3, 1, 1)
    bloom = F.avg_pool2d(x, 9, 1, 4) * 0.3 * s.view(b, 1, 1, 1)
    return x + blob * tint * (0.2 + 0.5 * s).view(b, 1, 1, 1) + bloom * blob


def low_light(x, s):
    b = x.shape[0]
    gain = (1.0 - 0.65 * s).view(b, 1, 1, 1)
    gamma = (1.0 + 0.5 * s).view(b, 1, 1, 1)
    dark = x.clamp(1e-4, 1) ** gamma * gain
    sigma = ((0.01 + 0.07 * s).view(b, 1, 1, 1)) * (0.4 + dark.clamp(0, 1).sqrt())
    return dark + torch.randn_like(dark) * sigma


def sensor_noise(x, s):
    b = x.shape[0]
    luma = x.mean(dim=1, keepdim=True)
    sigma = (0.01 + 0.05 * s).view(b, 1, 1, 1)
    return x + torch.randn_like(x[:, :1]) * sigma * (0.5 + luma) + torch.randn_like(x) * sigma * 0.3


def motion_blur(x, s):
    b = x.shape[0]
    length = 2 + 12 * s
    horizontal = torch.rand(b, device=x.device) < 0.7
    angle = torch.where(horizontal, _u(b, -0.35, 0.35, x.device), _u(b, 0, math.pi, x.device))
    return _conv_per_sample(x, _line_kernels(length, angle, 15))


def rain_streaks(x, s):
    b, _, h, w = x.shape
    device = x.device
    density = (0.0005 + 0.0025 * s).view(b, 1, 1, 1)
    seeds = (torch.rand(b, 1, h, w, device=device) < density).float()
    length = _u(b, 0.05, 0.18, device) * h
    angle = math.pi / 2 + _u(b, -0.25, 0.25, device)
    kernels = _line_kernels(length, angle, 41) * length.view(-1, 1, 1)
    streak = _conv_per_sample(seeds, kernels).clamp(0, 1)
    base = x * (1.0 - 0.18 * s).view(b, 1, 1, 1)
    return base + streak * (0.15 + 0.2 * s).view(b, 1, 1, 1) * _u(b, 0.5, 1.0, device).view(b, 1, 1, 1) + 0.06 * s.view(b, 1, 1, 1)


def jpeg_like(x, s):
    b, _, h, w = x.shape
    factor = 1.0 + 3.0 * s
    out = torch.empty_like(x)
    for i in range(b):
        f = float(factor[i])
        small = F.interpolate(x[i : i + 1], size=(max(8, int(h / f)), max(8, int(w / f))), mode="bilinear", align_corners=False, antialias=True)
        up = F.interpolate(small, size=(h, w), mode="bilinear", align_corners=False)
        levels = float(64 - 52 * float(s[i]))
        out[i : i + 1] = torch.round(up * levels) / levels
    return out


OPS = {
    "dash_crop": dash_crop, "rolling_exposure": rolling_exposure, "white_balance": white_balance, "fog": fog,
    "rain_streaks": rain_streaks, "glare": glare, "low_light": low_light, "sensor_noise": sensor_noise,
    "motion_blur": motion_blur, "jpeg_like": jpeg_like,
}


@torch.no_grad()
def augment(x: torch.Tensor, preset: str | dict, flip: bool = True) -> torch.Tensor:
    """x: (B, 3, H, W) float 0..1 on any device. Returns the same shape, clamped to 0..1."""
    config = PRESETS[preset] if isinstance(preset, str) else preset
    b = x.shape[0]
    if flip:
        mask = torch.rand(b, device=x.device) < 0.5
        x = torch.where(mask.view(b, 1, 1, 1), x.flip(3), x)
    for name in ORDER:
        entry = config.get(name)
        if entry is None:
            continue
        p, lo, hi = entry
        pick = torch.rand(b, device=x.device) < p
        if not bool(pick.any()):
            continue
        s = _u(int(pick.sum()), lo, hi, x.device)
        x = x.clone()
        x[pick] = OPS[name](x[pick], s).clamp(0, 1)
    return x.clamp(0, 1)
