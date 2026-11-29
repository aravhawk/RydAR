#!/usr/bin/env python3
"""Robust curve-radius estimation for RydAR (workstream 2).

The shipped builder (tools/build_curves.py) reports the minimum Menger radius
("rmin") over a smoothed, 5 m resampled centerline. A minimum over a noisy
signal is biased low, and a low radius means a low spoken speed.

This module estimates the radius of the constant-curvature section instead:

1. resample the polyline to a fixed step and estimate a signed curvature
   profile with a sliding local parabola fit (uses every point in the window,
   not three);
2. fit a clothoid-arc-clothoid model (a trapezoid in curvature-vs-arclength:
   zero, linear ramp, plateau, linear ramp, zero) by least squares over a knot
   grid; the plateau is the arc section;
3. fit a circle to the points of the arc section: algebraic Taubin start, then
   Gauss-Newton on the geometric (orthogonal) residuals with Huber weights.
   An optional RANSAC pass trims gross outliers first.

numpy only. The old method stays in build_curves.py; `rmin_stretch_radius`
wraps it for comparison. The speed helpers at the top mirror
ios/RydAR/Screening.swift exactly (line numbers in the docstrings).
"""
from __future__ import annotations

import math
import dataclasses
from dataclasses import dataclass, field
from functools import lru_cache
from itertools import combinations_with_replacement

import numpy as np

FT = 0.3048
DS = 5.0

# --------------------------------------------------------------------------
# App speed model, mirrored from ios/RydAR/Screening.swift
# --------------------------------------------------------------------------


def road_surface(label: str) -> str:
    """Screening.swift lines 10-22 roadSurface(from:): paved or unpaved."""
    name = (label or "").strip().lower()
    if name == "p" or name == "paved" or name.startswith("paved ") or name.startswith("paved:"):
        return "paved"
    if name in ("asphalt", "concrete", "chipnseal", "chip seal", "chipseal"):
        return "paved"
    return "unpaved"


def screening_friction(surface: str, tread: str = "unsure") -> float:
    """Screening.swift lines 38-47 screeningFriction. tread: unsure|new|half|low|bars."""
    if surface == "paved":
        return {"low": 0.12, "bars": 0.10}.get(tread, 0.15)
    return {"low": 0.08, "bars": 0.07}.get(tread, 0.10)


def screening_mph(radius_ft: float, superelevation: float, friction: float) -> float:
    """Screening.swift lines 28-33: V = sqrt(15 * R_ft * (e + f)), 0 when the radicand is not positive."""
    inside = 15.0 * radius_ft * (superelevation + friction)
    return math.sqrt(inside) if inside > 0 else 0.0


def screening_range(radius_ft: float, surface: str, tread: str = "unsure") -> tuple[float, float]:
    """Screening.swift lines 49-55 screeningRange: (low, high) with e = -0.02 / +0.02."""
    f = screening_friction(surface, tread)
    return screening_mph(radius_ft, -0.02, f), screening_mph(radius_ft, 0.02, f)


def advisory_speed_mph(radius_ft: float, surface: str = "paved", tread: str = "unsure") -> int:
    """Screening.swift lines 220-226 advisorySpeedMPH: the low end of the range, rounded down.

    This is the number the app speaks ("Slow to N for the curve ahead.").
    """
    low, _ = screening_range(radius_ft, surface, tread)
    return max(0, int(math.floor(low)))


# --------------------------------------------------------------------------
# Circle fitting
# --------------------------------------------------------------------------


def kasa_fit(P: np.ndarray) -> tuple[float, float, float]:
    """Algebraic least-squares circle (Kasa). Returns (xc, yc, R); R is inf when collinear."""
    P = np.asarray(P, float)
    m = P.mean(axis=0)
    x, y = (P - m).T
    A = np.c_[2 * x, 2 * y, np.ones_like(x)]
    b = x * x + y * y
    sol, *_ = np.linalg.lstsq(A, b, rcond=None)
    r2 = sol[2] + sol[0] ** 2 + sol[1] ** 2
    if not np.isfinite(r2) or r2 <= 0:
        return float(m[0]), float(m[1]), math.inf
    return float(sol[0] + m[0]), float(sol[1] + m[1]), math.sqrt(r2)


def taubin_fit(P: np.ndarray) -> tuple[float, float, float]:
    """Taubin algebraic circle fit (SVD form). Less biased than Kasa on short arcs."""
    P = np.asarray(P, float)
    m = P.mean(axis=0)
    x, y = (P - m).T
    z = x * x + y * y
    zm = z.mean()
    if zm <= 1e-12:
        return float(m[0]), float(m[1]), math.inf
    Z = np.c_[(z - zm) / (2 * math.sqrt(zm)), x, y]
    _, _, vt = np.linalg.svd(Z, full_matrices=False)
    a = vt[2].copy()
    a[0] /= 2 * math.sqrt(zm)
    a0, a1, a2 = a
    a3 = -zm * a0
    if abs(a0) < 1e-15:
        return float(m[0]), float(m[1]), math.inf
    xc, yc = -a1 / (2 * a0), -a2 / (2 * a0)
    r2 = (a1 * a1 + a2 * a2 - 4 * a0 * a3) / (4 * a0 * a0)
    if not np.isfinite(r2) or r2 <= 0:
        return float(m[0]), float(m[1]), math.inf
    return float(xc + m[0]), float(yc + m[1]), math.sqrt(r2)


def geometric_fit(P: np.ndarray, init: tuple[float, float, float] | None = None, huber: bool = True,
                  iters: int = 60, tol: float = 1e-9, min_scale: float = 0.05):
    """Levenberg-Marquardt / Gauss-Newton on orthogonal residuals r_i = |p_i - c| - R.

    With huber, iteratively reweighted: weight 1 inside 1.345 * sigma, 1.345 * sigma / |r| outside,
    sigma = 1.4826 * MAD (floored at min_scale metres). Returns (xc, yc, R, rms_residual, converged).
    """
    P = np.asarray(P, float)
    m = P.mean(axis=0)
    Q = P - m
    xc, yc, R = init if init is not None else taubin_fit(P)
    if not np.isfinite(R) or R > 1e6:
        return float(m[0]), float(m[1]), math.inf, math.nan, False
    xc, yc = xc - m[0], yc - m[1]
    lam = 1e-3
    converged = False

    def resid(xc, yc, R):
        d = np.hypot(Q[:, 0] - xc, Q[:, 1] - yc)
        return d - R, d

    def reweight(r):
        if not huber:
            return np.ones(len(r))
        sig = max(1.4826 * np.median(np.abs(r - np.median(r))), min_scale)
        c = 1.345 * sig
        a = np.abs(r)
        return np.where(a <= c, 1.0, c / np.maximum(a, 1e-12))

    r, d = resid(xc, yc, R)
    w = reweight(r)
    for _ in range(iters):
        d = np.maximum(d, 1e-9)
        J = np.c_[-(Q[:, 0] - xc) / d, -(Q[:, 1] - yc) / d, -np.ones(len(Q))]
        Jw = J * w[:, None]
        H = J.T @ Jw
        g = Jw.T @ r
        cost = float(np.sum(w * r * r))
        accepted = False
        for _ in range(12):
            try:
                step = np.linalg.solve(H + lam * np.diag(np.diag(H) + 1e-12), -g)
            except np.linalg.LinAlgError:
                lam *= 10
                continue
            xn, yn, Rn = xc + step[0], yc + step[1], R + step[2]
            if Rn <= 0:
                lam *= 10
                continue
            rn, dn = resid(xn, yn, Rn)
            if float(np.sum(w * rn * rn)) <= cost:
                lam = max(lam / 3, 1e-12)
                accepted = True
                break
            lam *= 10
        if not accepted:
            converged = True
            break
        shift = float(np.max(np.abs(step)))
        xc, yc, R, r, d = xn, yn, Rn, rn, dn
        w = reweight(r)
        if shift < tol * max(1.0, R):
            converged = True
            break
    rms = float(np.sqrt(np.average(r * r, weights=w))) if w.sum() > 0 else math.nan
    return float(xc + m[0]), float(yc + m[1]), float(R), rms, converged


def _circle3(a, b, c):
    ax, ay = a
    bx, by = b
    cx, cy = c
    d = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))
    if abs(d) < 1e-12:
        return None
    ux = ((ax * ax + ay * ay) * (by - cy) + (bx * bx + by * by) * (cy - ay) + (cx * cx + cy * cy) * (ay - by)) / d
    uy = ((ax * ax + ay * ay) * (cx - bx) + (bx * bx + by * by) * (ax - cx) + (cx * cx + cy * cy) * (bx - ax)) / d
    return ux, uy, math.hypot(ax - ux, ay - uy)


def ransac_inliers(P: np.ndarray, tol: float, n_iter: int = 200, rng: np.random.Generator | None = None) -> np.ndarray:
    """Boolean inlier mask of the best 3-point circle (|distance residual| <= tol). Deterministic by default."""
    P = np.asarray(P, float)
    n = len(P)
    if n < 6:
        return np.ones(n, bool)
    rng = rng or np.random.default_rng(12345)
    best, best_n = np.ones(n, bool), -1
    for _ in range(n_iter):
        i = rng.choice(n, 3, replace=False)
        c = _circle3(P[i[0]], P[i[1]], P[i[2]])
        if c is None or c[2] > 1e5:
            continue
        mask = np.abs(np.hypot(P[:, 0] - c[0], P[:, 1] - c[1]) - c[2]) <= tol
        if mask.sum() > best_n:
            best, best_n = mask, int(mask.sum())
    return best if best_n >= max(4, int(0.5 * n)) else np.ones(n, bool)


# --------------------------------------------------------------------------
# Curvature profile and clothoid-arc-clothoid segmentation
# --------------------------------------------------------------------------


def resample(xy: np.ndarray, ds: float = DS):
    """Same arclength resampling as build_curves.resample. Returns (P, s, cum) or (None, None, cum)."""
    xy = np.asarray(xy, float)
    seg = np.hypot(*np.diff(xy, axis=0).T)
    cum = np.r_[0, np.cumsum(seg)]
    L = cum[-1]
    if L < 1:
        return None, None, cum
    n = max(int(round(L / ds)), 1) + 1
    s = np.linspace(0, L, n)
    return np.c_[np.interp(s, cum, xy[:, 0]), np.interp(s, cum, xy[:, 1])], s, cum


def curvature_profile(P: np.ndarray, s: np.ndarray, half_window_m: float = 15.0) -> np.ndarray | None:
    """Signed curvature (left turn positive, 1/m) at every resampled point.

    Each point gets a window of 2k+1 points (shifted inward near the ends, so ends are noisier but
    defined). In the window's chord frame a parabola b = c0 + c1 a + c2 a^2 is fitted by least squares;
    curvature is read off the parabola at the point itself.
    """
    n = len(P)
    d = s[1] - s[0]
    k = max(2, int(round(half_window_m / d)))
    w = 2 * k + 1
    if n < w:
        w = n if n % 2 == 1 else n - 1
    if w < 5:
        return None
    start = np.clip(np.arange(n) - w // 2, 0, n - w)
    idx = start[:, None] + np.arange(w)[None, :]
    W = P[idx]
    mean = W.mean(axis=1, keepdims=True)
    Wc = W - mean
    chord = W[:, -1] - W[:, 0]
    norm = np.maximum(np.hypot(chord[:, 0], chord[:, 1]), 1e-9)
    u = chord / norm[:, None]
    v = np.c_[-u[:, 1], u[:, 0]]
    a = np.einsum("nwc,nc->nw", Wc, u)
    b = np.einsum("nwc,nc->nw", Wc, v)
    A = np.stack([np.ones_like(a), a, a * a], axis=2)
    AtA = np.einsum("nwi,nwj->nij", A, A) + 1e-9 * np.eye(3)
    Atb = np.einsum("nwi,nw->ni", A, b)
    c = np.linalg.solve(AtA, Atb[..., None])[..., 0]
    a_i = np.einsum("nc,nc->n", P - mean[:, 0], u)
    slope = c[:, 1] + 2 * c[:, 2] * a_i
    return 2 * c[:, 2] / (1 + slope * slope) ** 1.5


@lru_cache(maxsize=8)
def _knot_combos(m: int) -> np.ndarray:
    return np.array(list(combinations_with_replacement(range(m), 4)), dtype=np.int16)


def fit_trapezoid(s: np.ndarray, y: np.ndarray, n_knots: int = 16, extend: float = 0.25):
    """Least-squares fit of y(s) = K * shape(s), shape = 0 / ramp / 1 / ramp / 0 with knots b1<=b2<=b3<=b4.

    Knots lie on a grid that extends `extend` of the span beyond each end, so a curve that continues past
    the data is fine. K is solved in closed form per knot set. Returns dict(b=(b1..b4), K, rmse).
    """
    s0, s1 = float(s[0]), float(s[-1])
    span = max(s1 - s0, 1e-6)
    grid = np.linspace(s0 - extend * span, s1 + extend * span, n_knots)
    combos = _knot_combos(n_knots)
    b1, b2, b3, b4 = (grid[combos[:, i]][:, None] for i in range(4))
    ss = s[None, :]
    with np.errstate(divide="ignore", invalid="ignore"):
        up = np.where(b2 > b1, (ss - b1) / (b2 - b1), (ss >= b2).astype(float))
        dn = np.where(b4 > b3, (b4 - ss) / (b4 - b3), (ss <= b3).astype(float))
    shape = np.clip(np.minimum(up, dn), 0.0, 1.0)
    sy = shape @ y
    ss2 = np.einsum("cn,cn->c", shape, shape)
    ok = ss2 > 1e-9
    K = np.where(ok, sy / np.where(ok, ss2, 1), 0.0)
    sse = float(y @ y) - K * sy
    sse = np.where(ok, sse, np.inf)
    best = int(np.argmin(sse))
    return dict(b=tuple(float(grid[combos[best, i]]) for i in range(4)), K=float(K[best]),
                rmse=float(math.sqrt(max(sse[best], 0) / len(y))))


# --------------------------------------------------------------------------
# Line-arc-line model fit (robust when the curvature profile is buried in noise)
# --------------------------------------------------------------------------


def _lal_distance(Q: np.ndarray, prm: np.ndarray) -> np.ndarray:
    """Orthogonal distance from points Q to a tangent-ray / arc / tangent-ray path.

    prm = (xc, yc, R, phi1, delta): the arc starts at angle phi1 on the circle (centre xc, yc, radius R)
    and sweeps by delta radians (sign = turn direction); the path continues along the tangent lines
    before the start and after the end.
    """
    xc, yc, R, phi1, delta = prm
    sg = 1.0 if delta >= 0 else -1.0
    adelta = abs(delta)
    phi2 = phi1 + delta
    A = np.array([xc + R * math.cos(phi1), yc + R * math.sin(phi1)])
    B = np.array([xc + R * math.cos(phi2), yc + R * math.sin(phi2)])
    uA = sg * np.array([-math.sin(phi1), math.cos(phi1)])
    uB = sg * np.array([-math.sin(phi2), math.cos(phi2)])
    dx, dy = Q[:, 0] - xc, Q[:, 1] - yc
    rel = ((np.arctan2(dy, dx) - phi1) * sg) % (2 * math.pi)
    d_arc = np.where(rel <= adelta, np.abs(np.hypot(dx, dy) - R),
                     np.minimum(np.hypot(Q[:, 0] - A[0], Q[:, 1] - A[1]), np.hypot(Q[:, 0] - B[0], Q[:, 1] - B[1])))
    ta = np.maximum((Q - A) @ -uA, 0.0)
    d_in = np.hypot(*(Q - (A - np.outer(ta, uA))).T)
    tb = np.maximum((Q - B) @ uB, 0.0)
    d_out = np.hypot(*(Q - (B + np.outer(tb, uB))).T)
    return np.minimum(d_arc, np.minimum(d_in, d_out))


def _huber_cost(r: np.ndarray, scale: float) -> float:
    a = np.abs(r) / scale
    return float(np.sum(np.where(a <= 1.345, 0.5 * a * a, 1.345 * (a - 0.5 * 1.345))) * scale * scale)


def lal_fit(Q: np.ndarray, inits: list, scale: float, iters: int = 40):
    """Levenberg-Marquardt on Huber-weighted line-arc-line distances from several starts. Returns (prm, cost)."""
    Q = np.asarray(Q, float)
    best_prm, best_cost = None, math.inf
    for x0 in inits:
        x = np.array(x0, float)
        step_sizes = np.array([0.01, 0.01, 0.01, 1e-4, 1e-4])

        def res(v):
            if v[2] <= 0.5 or abs(v[4]) < 1e-3 or abs(v[4]) > 2 * math.pi:
                return None
            return _lal_distance(Q, v)

        r = res(x)
        if r is None:
            continue
        lam = 1e-2
        for _ in range(iters):
            w = np.sqrt(np.where(np.abs(r) <= 1.345 * scale, 1.0, 1.345 * scale / np.maximum(np.abs(r), 1e-12)))
            J = np.empty((len(Q), 5))
            ok = True
            for k in range(5):
                h = step_sizes[k] * (max(1.0, x[2]) if k < 3 else 1.0)
                xp = x.copy()
                xp[k] += h
                rp = res(xp)
                if rp is None:
                    ok = False
                    break
                J[:, k] = (rp - r) / h
            if not ok:
                break
            Jw, rw = J * w[:, None], r * w
            H, g = Jw.T @ Jw, Jw.T @ rw
            cost = _huber_cost(r, scale)
            improved = False
            for _ in range(10):
                try:
                    dx = np.linalg.solve(H + lam * np.diag(np.diag(H) + 1e-9), -g)
                except np.linalg.LinAlgError:
                    lam *= 10
                    continue
                xn = x + dx
                rn = res(xn)
                if rn is not None and _huber_cost(rn, scale) <= cost:
                    improved = True
                    lam = max(lam / 3, 1e-9)
                    break
                lam *= 10
            if not improved:
                break
            moved = float(np.max(np.abs(dx[:3])))
            x, r = xn, rn
            if moved < 1e-6 * max(1.0, x[2]):
                break
        c = _huber_cost(r, scale)
        if c < best_cost:
            best_prm, best_cost = x, c
    return best_prm, best_cost


def _arc_init(pts: np.ndarray, circ):
    xc, yc, R = circ
    ang = np.unwrap(np.arctan2(pts[:, 1] - yc, pts[:, 0] - xc))
    d = ang[-1] - ang[0]
    if abs(d) < 1e-2:
        d = 1e-2
    return [xc, yc, R, ang[0], d]


# --------------------------------------------------------------------------
# End-to-end estimator
# --------------------------------------------------------------------------


@dataclass
class RadiusFit:
    radius_m: float
    center: tuple[float, float]
    arc_s0: float
    arc_s1: float
    sweep_deg: float
    n_points: int
    rms_m: float
    plateau_radius_m: float
    method: str
    flags: list = field(default_factory=list)

    @property
    def radius_ft(self) -> float:
        return self.radius_m / FT


MAX_RADIUS_M = 5000.0
AUTO_SNR_MIN = 3.0


def despike(xy: np.ndarray, min_dev_m: float = 3.0, k_sigma: float = 6.0) -> np.ndarray:
    """Drop isolated spike vertices (a zigzag: large signed offset from the chord of its neighbours, with the
    opposite sign on both neighbours). A real bend keeps one sign, so curves are not clipped. Ends are kept."""
    xy = np.asarray(xy, float)
    if len(xy) < 5:
        return xy
    a, b, c = xy[:-2], xy[1:-1], xy[2:]
    ac = c - a
    L = np.maximum(np.hypot(ac[:, 0], ac[:, 1]), 1e-9)
    d = ((b[:, 0] - a[:, 0]) * ac[:, 1] - (b[:, 1] - a[:, 1]) * ac[:, 0]) / L
    sigma = 1.4826 * float(np.median(np.abs(d - np.median(d))))
    thr = max(min_dev_m, k_sigma * sigma)
    keep = np.ones(len(xy), bool)
    for i in range(len(d)):
        left = d[i - 1] if i > 0 else 0.0
        right = d[i + 1] if i + 1 < len(d) else 0.0
        if abs(d[i]) > thr and np.sign(d[i]) * np.sign(left) <= 0 and np.sign(d[i]) * np.sign(right) <= 0:
            keep[i + 1] = False
    return xy[keep]


def _plateau_stage(xy: np.ndarray, ds: float, half_window_m: float, min_arc_m: float, ransac: bool, huber: bool):
    """Curvature profile -> trapezoid segmentation -> robust circle fit on the arc section.

    xy is already centred. Returns dict or None. For sharp curves (profile radius below 40 m) the
    whole stage is rerun at a 2 m resampling step so a 20 m arc still gets enough samples.
    """
    for attempt in (0, 1):
        P, s, cum = resample(xy, ds)
        if P is None or len(P) < 5:
            return None
        flags: list[str] = []
        kap = curvature_profile(P, s, half_window_m)
        if kap is None:
            return None
        sign = 1.0 if kap.sum() >= 0 else -1.0
        seg = fit_trapezoid(s, sign * kap)
        if seg["K"] > 1e-9 and 0.35 / seg["K"] < half_window_m:
            sharper = curvature_profile(P, s, max(2 * ds, 0.35 / seg["K"]))
            if sharper is not None:
                kap = sharper
                seg = fit_trapezoid(s, sign * kap)
        if attempt == 0 and seg["K"] > 1e-9 and 1.0 / seg["K"] < 40.0 and ds > 2.0:
            ds = 2.0
            continue
        break
    b1, b2, b3, b4 = seg["b"]
    plateau_r = 1.0 / seg["K"] if seg["K"] > 1e-9 else math.inf
    snr = seg["K"] / max(seg["rmse"], 1e-9)
    s_lo, s_hi = b2, b3
    if s_hi - s_lo < min_arc_m:
        s_lo, s_hi = b1 + 0.7 * (b2 - b1), b4 - 0.7 * (b4 - b3)
        flags.append("short_plateau")
    if s_hi - s_lo < min_arc_m:
        mid = 0.5 * (s_lo + s_hi)
        s_lo, s_hi = mid - 0.5 * min_arc_m, mid + 0.5 * min_arc_m
        flags.append("expanded_to_min_arc")
    s_lo, s_hi = max(s_lo, s[0]), min(s_hi, s[-1])
    raw_in = (cum >= s_lo - 1e-9) & (cum <= s_hi + 1e-9)
    if raw_in.sum() >= 6:
        pts, used = xy[raw_in], "raw_vertices"
    else:
        sel = (s >= s_lo - 1e-9) & (s <= s_hi + 1e-9)
        if sel.sum() < 5:
            sel = np.ones(len(P), bool)
            flags.append("whole_polyline")
        pts, used = P[sel], "resampled"
    if ransac and len(pts) >= 8:
        seed = kasa_fit(pts)
        tol = max(1.0, 3.0 * float(np.std(np.hypot(pts[:, 0] - seed[0], pts[:, 1] - seed[1]) - seed[2])))
        mask = ransac_inliers(pts, tol)
        if not mask.all():
            flags.append(f"ransac_trimmed_{int((~mask).sum())}")
        pts = pts[mask]
    xc, yc, R, rms, ok = geometric_fit(pts, init=taubin_fit(pts), huber=huber)
    if not ok or not np.isfinite(R) or R > MAX_RADIUS_M:
        flags.append("fit_degenerate_used_profile_radius")
        R = min(plateau_r, MAX_RADIUS_M) if np.isfinite(plateau_r) else MAX_RADIUS_M
        xc, yc = math.nan, math.nan
    if np.isfinite(xc):
        ang = np.unwrap(np.arctan2(pts[:, 1] - yc, pts[:, 0] - xc))
        sweep = abs(math.degrees(ang[-1] - ang[0]))
    else:
        sweep = math.nan
    return dict(R=float(R), xc=float(xc), yc=float(yc), rms=float(rms), sweep=sweep, pts=pts, used=used, flags=flags,
                s_lo=float(s_lo), s_hi=float(s_hi), plateau_r=float(plateau_r), snr=float(snr), P=P, s=s, knots=(b1, b2, b3, b4))


def estimate_radius(xy: np.ndarray, ds: float = DS, half_window_m: float = 15.0, min_arc_m: float = 15.0,
                    ransac: bool = False, huber: bool = True, mode: str = "lal",
                    noise_floor_m: float = 0.25) -> RadiusFit | None:
    """Radius of the dominant constant-curvature section of the polyline xy (metric x, y).

    The polyline may include straight lead-in/lead-out and clothoids. Two stages:

    * plateau: curvature profile + clothoid-arc-clothoid (trapezoid) segmentation + robust circle fit on the
      arc section. Best when the curvature profile is clear (low noise).
    * lal: a line-arc-line model (circle plus its two tangent rays) fitted to every vertex by Huber-weighted
      orthogonal distance, started from the plateau circle and from a whole-polyline Taubin circle.
      Tangents are modelled instead of guessed, so it stays unbiased when noise buries the profile.

    mode picks "lal" (default), "plateau", or "auto" (lal when the plateau stage flagged a weak profile or its
    signal-to-noise ratio is below AUTO_SNR_MIN). Original vertices are used for the fits when the
    polyline has at least 8 of them, so a sparse GIS polyline is fitted on real vertices.
    Returns None when the polyline is too short or has no curvature.
    """
    xy = np.asarray(xy, float)
    if len(xy) < 3:
        return None
    origin = xy.mean(axis=0)
    xy = despike(xy - origin)
    a = _plateau_stage(xy, ds, half_window_m, min_arc_m, ransac, huber)
    if a is None:
        return None
    weak = bool({"short_plateau", "expanded_to_min_arc", "whole_polyline", "fit_degenerate_used_profile_radius"} & set(a["flags"])) \
        or a["snr"] < AUTO_SNR_MIN
    if mode == "plateau" or (mode == "auto" and not weak):
        return RadiusFit(radius_m=a["R"], center=(a["xc"] + origin[0], a["yc"] + origin[1]), arc_s0=a["s_lo"], arc_s1=a["s_hi"],
                         sweep_deg=a["sweep"], n_points=int(len(a["pts"])), rms_m=a["rms"], plateau_radius_m=a["plateau_r"],
                         method=f"plateau/taubin+gn_huber/{a['used']}", flags=a["flags"])
    allpts = xy if len(xy) >= 8 else a["P"]
    inits = []
    if np.isfinite(a["xc"]) and "whole_polyline" not in a["flags"]:
        inits.append(_arc_init(a["pts"], (a["xc"], a["yc"], a["R"])))
    b1, b2, b3, b4 = a["knots"]
    for lo, hi in ((b2, b3), (0.5 * (b1 + b2), 0.5 * (b3 + b4)), (b1, b4)):
        lo, hi = max(lo, a["s"][0]), min(hi, a["s"][-1])
        if hi - lo < 8.0:
            continue
        sel = (a["s"] >= lo) & (a["s"] <= hi)
        if sel.sum() < 3:
            continue
        mid = 0.5 * (lo + hi)
        three = [(np.interp(v, a["s"], a["P"][:, 0]), np.interp(v, a["s"], a["P"][:, 1])) for v in (lo, mid, hi)]
        c3 = _circle3(*three)
        if c3 is not None and c3[2] < 1e4:
            inits.append(_arc_init(a["P"][sel], c3))
    t = taubin_fit(allpts)
    if np.isfinite(t[2]) and t[2] < 1e5:
        inits.append(_arc_init(allpts, t))
    if not inits:
        return None
    scale = max(1.4826 * min(float(np.median(np.abs(_lal_distance(allpts, np.array(i))))) for i in inits), noise_floor_m)
    prm, _ = lal_fit(allpts, inits, scale)
    if prm is None:
        return None
    flags = list(a["flags"])
    if prm[2] > MAX_RADIUS_M:
        flags.append("lal_radius_capped")
    return RadiusFit(radius_m=float(min(prm[2], MAX_RADIUS_M)), center=(float(prm[0] + origin[0]), float(prm[1] + origin[1])),
                     arc_s0=a["s_lo"], arc_s1=a["s_hi"], sweep_deg=abs(math.degrees(prm[4])), n_points=int(len(allpts)),
                     rms_m=float(np.sqrt(np.mean(_lal_distance(allpts, prm) ** 2))), plateau_radius_m=a["plateau_r"],
                     method="lal/line-arc-line", flags=flags)


# --------------------------------------------------------------------------
# Guarded estimator: the line-arc-line fit, but never trusted blindly
# --------------------------------------------------------------------------


@dataclass(frozen=True)
class GuardParams:
    """Guard thresholds. Chosen on a separate seeded synthetic split (tools/tests/guard_tuning.py ->
    docs/results/ws2-guard-tuning.json), not on the split the results are reported on.

    ratio_lo, ratio_hi: the guarded radius is clamped to [ratio_lo, ratio_hi] times the shipped rmin radius,
                        which caps how far any one curve's speed can move.
    max_rms_m:          fit residual (RMS distance of the vertices to the fitted path) above this means the model
                        does not describe the line; fall back to rmin.
    min_sweep_deg, min_points: an arc swept by fewer degrees or fewer vertices is not determined; fall back.
    min_rmin_m:         below this rmin radius the fit was worse than rmin in the sweep (corners, ramps); fall back.
    max_radius_m:       ceiling, the builder's own 600 ft detection limit, so a curve is never made gentler than the
                        curves the app is built to flag (at most about 34 mph on paved road).
    min_fit_radius_m:   a fit below this radius is not trusted (the sweep shows the fit is worse than rmin for R < 50 m);
                        fall back to rmin.
    outlier_ratio:      a fit more than this many times rmin is treated as an outlier jump and rejected, not clamped:
                        fall back to rmin, the lower-speed side.
    """

    ratio_lo: float = 1.0
    ratio_hi: float = 3.0
    max_rms_m: float = 3.0
    min_sweep_deg: float = 0.0
    min_points: int = 4
    min_rmin_m: float = 0.0
    max_radius_m: float = 600 * FT
    min_fit_radius_m: float = 0.0
    outlier_ratio: float = math.inf


GUARD_TUNED = GuardParams()
"""The thresholds the separate-split grid search chose, with no extra rules (see guard_tuning.py)."""

GUARD_PRODUCTION = dataclasses.replace(GUARD_TUNED, min_rmin_m=50.0, min_fit_radius_m=50.0, outlier_ratio=2.5, ratio_hi=2.5)
"""Tuned thresholds plus the two production rules added by decision: under 50 m radius (shipped or fitted) keep rmin,
and a fit more than 2.5x rmin is rejected to rmin. Both fall back to the lower-radius, lower-speed side."""

GUARD = GUARD_PRODUCTION


def guard_radius(fit_radius_m, rmin_m, rms_m, n_points, sweep_deg, degenerate=False, p: GuardParams = GUARD):
    """Pure function of the fit's outputs. Returns (radius_m, reason); reason is "fit", "clamped_lo", "clamped_hi",
    "capped_max_radius" or "fallback_<why>" (radius is then rmin_m). Default p is GUARD_PRODUCTION."""
    if rmin_m is None or not np.isfinite(rmin_m) or rmin_m <= 0:
        return None, "fallback_no_rmin"
    if degenerate or fit_radius_m is None or not np.isfinite(fit_radius_m):
        return rmin_m, "fallback_degenerate"
    if rmin_m < p.min_rmin_m:
        return rmin_m, "fallback_small_radius"
    if fit_radius_m < p.min_fit_radius_m:
        return rmin_m, "fallback_small_fit_radius"
    if fit_radius_m > p.outlier_ratio * rmin_m:
        return rmin_m, "fallback_outlier_jump"
    if not np.isfinite(rms_m) or rms_m > p.max_rms_m:
        return rmin_m, "fallback_residual"
    if n_points < p.min_points:
        return rmin_m, "fallback_few_points"
    if not np.isfinite(sweep_deg) or sweep_deg < p.min_sweep_deg:
        return rmin_m, "fallback_small_sweep"
    r, why = fit_radius_m, "fit"
    if r < p.ratio_lo * rmin_m:
        r, why = p.ratio_lo * rmin_m, "clamped_lo"
    elif r > p.ratio_hi * rmin_m:
        r, why = p.ratio_hi * rmin_m, "clamped_hi"
    if r > p.max_radius_m:
        r, why = (p.max_radius_m if rmin_m <= p.max_radius_m else rmin_m), "capped_max_radius"
    return float(r), why


def fit_guarded(xy: np.ndarray, rmin_m: float, p: GuardParams = GUARD, **kw):
    """Guarded radius for a polyline whose shipped (rmin) radius is rmin_m. Returns (radius_m, reason, RadiusFit or None)."""
    f = estimate_radius(xy, **kw)
    if f is None:
        return guard_radius(None, rmin_m, math.nan, 0, math.nan, True, p) + (None,)
    bad = "fit_degenerate_used_profile_radius" in f.flags or "lal_radius_capped" in f.flags
    r, why = guard_radius(f.radius_m, rmin_m, f.rms_m, f.n_points, f.sweep_deg, bad, p)
    return r, why, f


def fit_stretch(chain_xy: np.ndarray, cum: np.ndarray, s_start: float, s_end: float, margin_m: float = 60.0,
                **kw) -> RadiusFit | None:
    """Builder hook: radius for a stretch [s_start, s_end] (metres along the chain) found by the old detector.

    The raw chain vertices from s_start - margin to s_end + margin are handed to estimate_radius, so the
    segmentation sees the tangents/clothoids around the stretch.
    """
    lo, hi = s_start - margin_m, s_end + margin_m
    idx = np.where((cum >= lo) & (cum <= hi))[0]
    if len(idx) == 0:
        return None
    a, b = max(idx[0] - 1, 0), min(idx[-1] + 2, len(chain_xy))
    return estimate_radius(chain_xy[a:b], **kw)


def rmin_stretch_radius(xy: np.ndarray, s_lo: float | None = None, s_hi: float | None = None,
                        thr_m: float = 600 * FT) -> float | None:
    """The shipped estimator (build_curves.chain_kappa -> stretches -> stretch_stats rmin), for comparison.

    Returns rmin (m) of the stretch below thr_m radius that overlaps [s_lo, s_hi] the most (whole line
    when None), or None when nothing is detected. Imports build_curves lazily (needs geopandas etc.).
    """
    import build_curves as bc

    ck = bc.chain_kappa(np.asarray(xy, float))
    if ck is None:
        return None
    s = ck["s"]
    lo = s[0] if s_lo is None else s_lo
    hi = s[-1] if s_hi is None else s_hi
    best, best_ov = None, 0.0
    for i, j in bc.stretches(ck, thr_m):
        ov = min(s[j], hi) - max(s[i], lo)
        if ov > best_ov:
            best, best_ov = (i, j), ov
    if best is None:
        return None
    return bc.stretch_stats(ck, *best)["rmin"]
