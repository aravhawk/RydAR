"""Synthetic road geometry for the radius-estimator tests and sensitivity sweep.

curve_polyline builds a tangent / clothoid / arc / clothoid / tangent centerline by integrating heading
along arclength, then samples it at a fixed vertex spacing (vertices lie exactly on the true curve, like a GIS
digitization) and optionally adds iid Gaussian position noise.
"""
from __future__ import annotations

import math

import numpy as np


def curve_polyline(R_m: float, sweep_deg: float, spacing_m: float, noise_m: float = 0.0, rng: np.random.Generator | None = None,
                   spiral_m: float = 0.0, tangent_m: float = 80.0, irregular: bool = False, left: bool = True):
    """Returns (xy, info). info: arc_s0, arc_s1 (true arc section, metres along the line), radius_m, length_m.

    sweep_deg is the total deflection. spiral_m is the length of each clothoid (0 gives a plain arc); it is
    reduced if two spirals would use more than 60 percent of the deflection.
    """
    theta = math.radians(sweep_deg)
    spiral = min(spiral_m, 0.6 * theta * R_m)
    arc_len = theta * R_m - spiral
    total = 2 * tangent_m + 2 * spiral + arc_len
    h = 0.05
    s = np.arange(0.0, total + h, h)
    kappa = np.zeros_like(s)
    a0 = tangent_m
    a1 = a0 + spiral
    a2 = a1 + arc_len
    a3 = a2 + spiral
    if spiral > 0:
        up = (s >= a0) & (s < a1)
        kappa[up] = (s[up] - a0) / spiral / R_m
        dn = (s >= a2) & (s < a3)
        kappa[dn] = (a3 - s[dn]) / spiral / R_m
    kappa[(s >= a1) & (s < a2)] = 1.0 / R_m
    if not left:
        kappa = -kappa
    head = np.r_[0.0, np.cumsum(0.5 * (kappa[1:] + kappa[:-1]) * h)]
    x = np.r_[0.0, np.cumsum(0.5 * (np.cos(head[1:]) + np.cos(head[:-1])) * h)]
    y = np.r_[0.0, np.cumsum(0.5 * (np.sin(head[1:]) + np.sin(head[:-1])) * h)]
    rng = rng or np.random.default_rng(0)
    if irregular:
        steps = rng.uniform(0.5, 1.5, int(total / spacing_m * 2) + 4) * spacing_m
        sv = np.r_[0.0, np.cumsum(steps)]
        sv = sv[sv < total]
        sv = np.r_[sv, total]
    else:
        sv = np.linspace(0, total, int(round(total / spacing_m)) + 1)
    xy = np.c_[np.interp(sv, s, x), np.interp(sv, s, y)]
    if noise_m > 0:
        xy = xy + rng.normal(0, noise_m, xy.shape)
    return xy, dict(arc_s0=a1, arc_s1=a2, radius_m=R_m, length_m=total, spiral_m=spiral)
