"""Road geometry in travel order: resampling, curvature, bend detection, profiles.

All inputs are planar meters (x, y) in travel order. Nothing here reads a
trajectory or a speed, so nothing here can leak the slowdown label.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

STEP_M = 1.0
"""Resampling step along the centerline."""
CURVATURE_HALF_WINDOW_M = 10.0
"""Curvature is the heading change over +/- this many meters. 10 m, not less: on the app's 5 m-vertex road lines a 3 m window read 11% of matched bends under 10 m radius (vertex noise); 10 m read 0.07% (ml/bendahead/README.md)."""
BEND_ON_CURVATURE = 1.0 / 150.0
"""A point is inside a bend when |curvature| is at least this (radius <= 150 m)."""
BEND_MIN_DEFLECTION_DEG = 15.0
BEND_MAX_MIN_RADIUS_M = 100.0
BEND_MERGE_GAP_M = 4.0

PROFILE_STATIONS_M = tuple(float(k * 4) for k in range(-20, 21))
"""Stations relative to curve entry: 80 m of approach, entry, 80 m into and past the bend."""
PROFILE_SMOOTH_M = 2.0
CURVATURE_SCALE = 50.0
"""asinh(curvature * 50): radius 50 m maps to asinh(1) = 0.88, radius 10 m to 2.31."""


def wrap_angle(a: float) -> float:
    while a > math.pi:
        a -= 2 * math.pi
    while a <= -math.pi:
        a += 2 * math.pi
    return a


def polyline_length(points) -> float:
    return sum(math.dist(points[i], points[i + 1]) for i in range(len(points) - 1))


def resample(points, step: float = STEP_M, tags=None):
    """Points every `step` meters along the polyline. Returns (points, tags).

    `tags`, when given, is one value per input vertex (for example a lane id);
    each output point takes the tag of the segment it falls on.
    """
    pts = [(float(x), float(y)) for x, y in points]
    clean = [pts[0]] if pts else []
    clean_tags = [tags[0]] if (pts and tags is not None) else []
    for i in range(1, len(pts)):
        if math.dist(pts[i], clean[-1]) > 1e-6:
            clean.append(pts[i])
            if tags is not None:
                clean_tags.append(tags[i])
    if len(clean) < 2:
        return clean, clean_tags
    out = [clean[0]]
    out_tags = [clean_tags[0]] if tags is not None else []
    seg = 0
    seg_start = 0.0
    seg_len = math.dist(clean[0], clean[1])
    total = polyline_length(clean)
    s = step
    while s <= total + 1e-9:
        while s > seg_start + seg_len and seg < len(clean) - 2:
            seg_start += seg_len
            seg += 1
            seg_len = math.dist(clean[seg], clean[seg + 1])
        u = 0.0 if seg_len == 0 else min(1.0, (s - seg_start) / seg_len)
        a, b = clean[seg], clean[seg + 1]
        out.append((a[0] + u * (b[0] - a[0]), a[1] + u * (b[1] - a[1])))
        if tags is not None:
            out_tags.append(clean_tags[seg + 1] if u >= 1.0 else clean_tags[seg])
        s += step
    return out, out_tags


def segment_headings(points):
    return [math.atan2(points[i + 1][1] - points[i][1], points[i + 1][0] - points[i][0]) for i in range(len(points) - 1)]


def signed_curvature(points, step: float = STEP_M, half_window_m: float = CURVATURE_HALF_WINDOW_M):
    """Signed curvature (1/m, left turn positive) at each resampled point."""
    n = len(points)
    if n < 3:
        return [0.0] * n
    hd = segment_headings(points)
    h = max(1, int(round(half_window_m / step)))
    out = []
    for i in range(n):
        a = max(0, i - h)
        b = min(len(hd) - 1, i + h - 1)
        if b <= a:
            out.append(0.0)
            continue
        dist = (b - a) * step  # segment a's midpoint to segment b's midpoint
        out.append(wrap_angle(hd[b] - hd[a]) / dist)
    return out


@dataclass(frozen=True)
class Bend:
    start: int
    end: int
    apex: int
    sign: int
    min_radius_m: float
    deflection_deg: float
    length_m: float


def detect_bends(kappa, step: float = STEP_M) -> list[Bend]:
    """Same-sign runs of |curvature| >= BEND_ON_CURVATURE, merged across short gaps."""
    runs = []
    i, n = 0, len(kappa)
    while i < n:
        if abs(kappa[i]) >= BEND_ON_CURVATURE:
            sign = 1 if kappa[i] > 0 else -1
            j = i
            while j + 1 < n and abs(kappa[j + 1]) >= BEND_ON_CURVATURE and (kappa[j + 1] > 0) == (sign > 0):
                j += 1
            runs.append([i, j, sign])
            i = j + 1
        else:
            i += 1
    merged = []
    gap = int(round(BEND_MERGE_GAP_M / step))
    for r in runs:
        if merged and merged[-1][2] == r[2] and r[0] - merged[-1][1] - 1 <= gap:
            merged[-1][1] = r[1]
        else:
            merged.append(r)
    bends = []
    for start, end, sign in merged:
        seg = kappa[start : end + 1]
        top = max(abs(v) for v in seg)
        # First sample within 1e-12 of the peak: plateaus are common with a 10 m window, and an exact
        # comparison would let float rounding pick a different apex in Swift and Python.
        apex = start + next(k for k, v in enumerate(seg) if abs(v) >= top - 1e-12)
        peak = abs(kappa[apex])
        deflection = abs(sum(seg) * step)
        if peak <= 0:
            continue
        rmin = 1.0 / peak
        deg = math.degrees(deflection)
        if deg < BEND_MIN_DEFLECTION_DEG or rmin > BEND_MAX_MIN_RADIUS_M:
            continue
        bends.append(Bend(start, end, apex, sign, rmin, deg, (end - start + 1) * step))
    return bends


def profile(kappa, entry_index: int, sign: int, step: float = STEP_M, stations=PROFILE_STATIONS_M):
    """Bend-relative curvature at fixed stations around entry, in travel order.

    Positive means curving the same way as the bend; negative is a reversal.
    Stations past either end of the known road read 0 (straight).
    """
    half = int(round(PROFILE_SMOOTH_M / step))
    out = []
    for off in stations:
        c = entry_index + int(round(off / step))
        lo, hi = c - half, c + half
        vals = [kappa[k] for k in range(max(0, lo), min(len(kappa), hi + 1))]
        k = (sum(vals) / (hi - lo + 1)) if vals else 0.0
        out.append(math.asinh(sign * k * CURVATURE_SCALE))
    return out


def bend_scalars(kappa, bend: Bend, step: float = STEP_M) -> dict:
    """Single-curve summaries a fixed rule can use. None of them knows order."""
    seg = [abs(k) for k in kappa[bend.start : bend.end + 1]]
    mean_k = sum(seg) / len(seg)
    return {
        "min_radius_m": bend.min_radius_m,
        "deflection_deg": bend.deflection_deg,
        "length_m": bend.length_m,
        "mean_radius_m": 1.0 / mean_k if mean_k > 0 else 1e6,
    }


def physics_advisory_mps(radius_m: float, superelevation: float = -0.02, friction: float = 0.15) -> float:
    """RydAR's screening formula V = sqrt(15 R_ft (e + f)) mph, low end (e = -0.02), in m/s.

    Used only as a baseline ranking score. BendAhead never sets or changes an advisory speed.
    """
    inside = 15.0 * radius_m * 3.28084 * (superelevation + friction)
    return math.sqrt(inside) * 0.44704 if inside > 0 else 0.0


def order_free_profile(kappa, bend: Bend, step: float = STEP_M, n: int = len(PROFILE_STATIONS_M), margin_m: float = 80.0):
    """The ablation input: the curvature distribution of the same road, with order removed.

    Every 1 m sample from `margin_m` before the bend starts to `margin_m` after it
    ends is transformed as in `profile`, sorted, and read at `n` evenly spaced
    quantiles (as many as `profile` has stations).

    The window is anchored on both ends of the bend, not on entry. An entry-anchored
    window leaks order even after sorting: a bend that starts sharp crosses the
    entry threshold earlier on its ramp than one that starts gentle, so the share
    of curved samples in the window tells the two apart. This window covers the
    same road whichever way it is driven, so reversing the bend leaves the input
    unchanged. It covers at least the road the profile covers, plus the rest of a
    long bend, so the ablation knows at least as much about "how sharp, for how long".
    """
    half = int(round(PROFILE_SMOOTH_M / step))
    margin = int(round(margin_m / step))
    dense = []
    for c in range(bend.start - margin, bend.end + margin + 1):
        vals = [kappa[k] for k in range(max(0, c - half), min(len(kappa), c + half + 1))]
        k = (sum(vals) / (2 * half + 1)) if vals else 0.0
        dense.append(math.asinh(bend.sign * k * CURVATURE_SCALE))
    dense.sort()
    return [dense[round(i * (len(dense) - 1) / (n - 1))] for i in range(n)]


def order_free(values):
    """Sorted copy: used in tests to show a list has lost its order."""
    return sorted(values)
