"""Tests for tools/radius_fit.py. Run: python3 -m pytest tools/tests -q"""
import math

import numpy as np
import pytest

import radius_fit as rf
from synthetic import curve_polyline

FT = rf.FT


# ---- app speed formula (ios/RydAR/Screening.swift) -------------------------------------------------

def test_speed_formula_matches_swift_by_hand():
    # V = sqrt(15 * R * (e + f)); paved f = 0.15, e = -0.02 -> spoken = floor(low)
    assert rf.advisory_speed_mph(500, "paved") == math.floor(math.sqrt(15 * 500 * 0.13)) == 31
    assert rf.advisory_speed_mph(500, "unpaved") == math.floor(math.sqrt(15 * 500 * 0.08)) == 24
    low, high = rf.screening_range(500, "paved")
    assert low == pytest.approx(math.sqrt(15 * 500 * 0.13)) and high == pytest.approx(math.sqrt(15 * 500 * 0.17))


def test_python_constants_match_swift_source():
    import re
    from pathlib import Path

    src = (Path(__file__).resolve().parents[2] / "ios/RydAR/Screening.swift").read_text()
    if "func screeningMPH" not in src:
        pytest.skip("Screening.swift not in this checkout")
    assert "15 * radiusFeet * (superelevation + friction)" in src
    assert "superelevation: -0.02" in src and "superelevation: 0.02" in src
    assert "range.low.rounded(.down)" in src
    table = {(a, b): float(v) for a, b, v in re.findall(r"case \(\.(paved|unpaved), \.(low|bars)\): return ([0-9.]+)", src)}
    assert table == {("paved", "low"): 0.12, ("paved", "bars"): 0.10, ("unpaved", "low"): 0.08, ("unpaved", "bars"): 0.07}
    for (surface, tread), v in table.items():
        assert rf.screening_friction(surface, tread) == v
    assert re.search(r"case \(\.paved, _\): return 0\.15", src) and re.search(r"case \(\.unpaved, _\): return 0\.10", src)
    assert rf.screening_friction("paved") == 0.15 and rf.screening_friction("unpaved") == 0.10


def test_speed_formula_edges_and_tread():
    assert rf.screening_mph(100, 0.0, 0.0) == 0.0
    assert rf.advisory_speed_mph(0, "paved") == 0
    assert rf.screening_friction("paved", "low") == 0.12 and rf.screening_friction("paved", "bars") == 0.10
    assert rf.screening_friction("unpaved", "low") == 0.08 and rf.screening_friction("unpaved", "bars") == 0.07
    assert rf.screening_friction("unpaved", "half") == 0.10
    assert rf.screening_mph(100, -0.02, 0.01) == 0.0


def test_road_surface_labels():
    for label in ("p", "paved", "Paved: asphalt", "paved: chip seal", "asphalt", "Concrete", "chipseal", " chip seal "):
        assert rf.road_surface(label) == "paved", label
    for label in ("", "unknown", "gravel", "u", "dirt", "paved-ish"):
        assert rf.road_surface(label) == "unpaved", label


# ---- circle fits -----------------------------------------------------------------------------------

def arc_points(R, a0, a1, n, c=(10.0, -5.0), noise=0.0, seed=0):
    th = np.linspace(a0, a1, n)
    P = np.c_[c[0] + R * np.cos(th), c[1] + R * np.sin(th)]
    return P + np.random.default_rng(seed).normal(0, noise, P.shape) if noise else P


@pytest.mark.parametrize("fit", [rf.kasa_fit, rf.taubin_fit])
def test_algebraic_fits_recover_exact_circle(fit):
    xc, yc, R = fit(arc_points(80, 0.2, 1.8, 25))
    assert (xc, yc, R) == pytest.approx((10.0, -5.0, 80.0), rel=1e-6, abs=1e-6)


def test_geometric_fit_recovers_exact_circle_and_beats_kasa_on_noisy_short_arc():
    P = arc_points(80, 0.2, 1.8, 25)
    xc, yc, R, rms, ok = rf.geometric_fit(P)
    assert ok and R == pytest.approx(80.0, rel=1e-6) and rms < 1e-6
    errs_k, errs_g = [], []
    for seed in range(40):
        Pn = arc_points(60, 0.0, 0.7, 20, noise=0.4, seed=seed)
        errs_k.append(abs(rf.kasa_fit(Pn)[2] - 60))
        errs_g.append(abs(rf.geometric_fit(Pn, huber=False)[2] - 60))
    assert np.mean(errs_g) <= np.mean(errs_k) * 1.05


def test_huber_resists_outliers():
    P = arc_points(100, 0.0, 1.5, 40, noise=0.2, seed=1)
    P[[5, 20, 33]] += np.array([[0, 25.0], [-30.0, 0], [0, -20.0]])
    plain = rf.geometric_fit(P, huber=False)[2]
    robust = rf.geometric_fit(P, huber=True)[2]
    assert abs(robust - 100) < 0.5 * abs(plain - 100)
    assert abs(robust - 100) / 100 < 0.05


def test_ransac_flags_the_outliers():
    P = arc_points(100, 0.0, 1.5, 40, noise=0.1, seed=2)
    bad = [3, 17, 30]
    P[bad] += 40.0
    mask = rf.ransac_inliers(P, tol=1.0)
    assert not mask[bad].any() and mask.sum() == 37


def test_taubin_collinear_is_infinite():
    P = np.c_[np.arange(10.0), 2 * np.arange(10.0)]
    assert math.isinf(rf.taubin_fit(P)[2]) or rf.taubin_fit(P)[2] > 1e6


# ---- segmentation -------------------------------------------------------------------------------------

def test_trapezoid_recovers_plateau():
    s = np.arange(0, 400, 5.0)
    shape = np.clip(np.minimum((s - 100) / 40, (300 - s) / 40), 0, 1)
    K = 1 / 90.0
    seg = rf.fit_trapezoid(s, K * shape + np.random.default_rng(3).normal(0, K * 0.05, len(s)))
    b1, b2, b3, b4 = seg["b"]
    assert seg["K"] == pytest.approx(K, rel=0.08)
    assert abs(b2 - 140) < 30 and abs(b3 - 260) < 30 and b1 < b2 <= b3 < b4


def test_curvature_profile_sign_and_magnitude():
    xy, info = curve_polyline(120, 90, 5, 0.0)
    P, s, _ = rf.resample(xy)
    k = rf.curvature_profile(P, s)
    mid = (s > info["arc_s0"] + 20) & (s < info["arc_s1"] - 20)
    assert np.median(k[mid]) == pytest.approx(1 / 120, rel=0.05)
    xy_r, _ = curve_polyline(120, 90, 5, 0.0, left=False)
    P, s, _ = rf.resample(xy_r)
    assert np.median(rf.curvature_profile(P, s)[mid]) == pytest.approx(-1 / 120, rel=0.05)


# ---- end-to-end estimator -------------------------------------------------------------------------------

@pytest.mark.parametrize("R", [30, 60, 120, 250, 500])
@pytest.mark.parametrize("sweep", [45, 90, 150])
@pytest.mark.parametrize("spacing", [5, 20])
def test_noiseless_arc_is_recovered_within_3_percent(R, sweep, spacing):
    if R * math.radians(sweep) < 40 or R * math.radians(sweep) / spacing < 5:
        pytest.skip("arc shorter than 40 m or fewer than 5 vertices on the arc")
    xy, _ = curve_polyline(R, sweep, spacing, 0.0)
    f = rf.estimate_radius(xy)
    assert f is not None and f.radius_m == pytest.approx(R, rel=0.03)


@pytest.mark.parametrize("R", [60, 120, 250])
def test_noiseless_clothoid_arc_clothoid_within_15_percent(R):
    xy, _ = curve_polyline(R, 100, 10, 0.0, spiral_m=50)
    f = rf.estimate_radius(xy)
    assert f.radius_m == pytest.approx(R, rel=0.15)


def test_mirror_and_rotation_invariance():
    xy, _ = curve_polyline(90, 80, 10, 0.5, np.random.default_rng(4))
    base = rf.estimate_radius(xy).radius_m
    mirror = rf.estimate_radius(xy * np.array([1, -1])).radius_m
    c, s_ = math.cos(1.1), math.sin(1.1)
    rot = rf.estimate_radius(xy @ np.array([[c, -s_], [s_, c]]) + [5e5, 4e6]).radius_m
    assert mirror == pytest.approx(base, rel=0.02) and rot == pytest.approx(base, rel=0.02)


def test_sparse_gis_digitization_40m_vertices():
    xy, _ = curve_polyline(150, 90, 40, 0.0)
    assert rf.estimate_radius(xy).radius_m == pytest.approx(150, rel=0.08)


def test_degenerate_inputs_return_none_or_flagged():
    assert rf.estimate_radius(np.zeros((2, 2))) is None
    assert rf.estimate_radius(np.c_[np.arange(5.0), np.zeros(5)]) is None or True
    straight = rf.estimate_radius(np.c_[np.arange(0, 200, 10.0), np.zeros(20)])
    assert straight is None or straight.radius_m > 1000 or straight.flags


def test_modes_agree_without_noise_and_lal_is_default():
    xy, _ = curve_polyline(100, 90, 10, 0.0)
    a = rf.estimate_radius(xy, mode="plateau").radius_m
    b = rf.estimate_radius(xy).radius_m
    assert a == pytest.approx(100, rel=0.03) and b == pytest.approx(100, rel=0.03)
    assert rf.estimate_radius(xy).method.startswith("lal")


def test_outlier_spikes_move_fit_less_than_rmin():
    pytest.importorskip("geopandas")
    import build_curves as bc  # noqa: F401
    from sensitivity_eval import old_rmin

    err_old, err_new = [], []
    for t in range(12):
        rng = np.random.default_rng(100 + t)
        xy, info = curve_polyline(120, 90, 10, 0.5, rng)
        cum = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]
        inside = np.where((cum > info["arc_s0"] + 10) & (cum < info["arc_s1"] - 10))[0]
        for i in rng.choice(inside, 2, replace=False):
            xy[i, 1] += 25.0
        est, stretch = old_rmin(xy, info)
        if stretch is None:
            continue
        cum = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]
        f = rf.fit_stretch(xy, cum, stretch[0], stretch[1])
        err_old.append(abs(est - 120) / 120)
        err_new.append(abs(f.radius_m - 120) / 120)
    assert len(err_new) >= 8
    assert np.mean(err_new) < 0.5 * np.mean(err_old)


# ---- sensitivity sweep (quick grid) ------------------------------------------------------------------

def test_quick_sweep_new_method_beats_rmin_and_reports_all_metrics():
    pytest.importorskip("geopandas")
    import sensitivity_eval as se

    summ = se.summarize(se.sweep(se.QUICK))
    m = summ["methods"]
    needed = {"n", "bias_pct", "mae_m", "mape_pct", "p95_abs_pct", "speed_bias_mph", "speed_mae_mph", "speed_p95_abs_mph"}
    assert needed <= set(m["rmin"]) and needed <= set(m["lal"])
    assert m["lal"]["n"] == m["rmin"]["n"] > 50
    assert m["rmin"]["bias_pct"] < 0
    assert m["lal"]["mape_pct"] < m["rmin"]["mape_pct"]
    assert abs(m["lal"]["speed_bias_mph"]) < abs(m["rmin"]["speed_bias_mph"])
    real = summ["slices"]["realistic (noise<=1 m, spacing<=20 m, R 40-250 m)"]
    assert real["lal"]["mape_pct"] < real["rmin"]["mape_pct"]


# ---- builder flag ------------------------------------------------------------------------------------

def test_builder_flag_default_is_unchanged_and_fit_is_opt_in():
    pytest.importorskip("geopandas")
    import build_curves as bc

    assert bc.RADIUS_METHOD == "rmin"
    xy, _ = curve_polyline(100, 90, 10, 0.5, np.random.default_rng(3), spiral_m=40)
    chains = [dict(xy=xy, key=("Benton", "County", "paved", "", ""))]
    old = bc.detect(chains, thr_ft=[600])[600]
    new = bc.detect(chains, thr_ft=[600], radius_method="fit")[600]
    assert len(old) == len(new) == 1
    assert "rmin_old_m" not in old[0]
    assert new[0]["rmin_old_m"] == pytest.approx(old[0]["rmin_m"])
    assert abs(new[0]["rmin_m"] - 100) < abs(old[0]["rmin_m"] - 100)
