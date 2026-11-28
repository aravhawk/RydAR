#!/usr/bin/env python3
"""Render docs/results/ws2-radius-accuracy.md from docs/results/ws2-radius-accuracy.json (numbers are copied, never typed).

    python3 tools/tests/render_ws2_report.py
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
J = ROOT / "docs" / "results" / "ws2-radius-accuracy.json"
M = ROOT / "docs" / "results" / "ws2-radius-accuracy.md"
NAMES = {"rmin": "old: min Menger radius (shipped)", "plateau": "new: arc-section circle fit", "lal": "new: line-arc-line fit (default)"}


def f(x, nd=1, sign=False):
    if x is None:
        return ""
    return f"{x:+.{nd}f}" if sign else f"{x:.{nd}f}"


def metric_table(methods, keys=("rmin", "plateau", "lal")):
    out = ["| Method | n | Bias % | MAE m | MAPE % | p95 abs % | Speed bias mph | Speed MAE mph | Speed p95 mph | Spoken exact % | Within 2 mph % | Spoken too low % |",
           "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for k in keys:
        m = methods.get(k)
        if not m or not m.get("n"):
            continue
        out.append(f"| {NAMES[k]} | {m['n']} | {f(m['bias_pct'], 1, True)} | {f(m['mae_m'])} | {f(m['mape_pct'])} | {f(m['p95_abs_pct'])} | "
                   f"{f(m['speed_bias_mph'], 2, True)} | {f(m['speed_mae_mph'], 2)} | {f(m['speed_p95_abs_mph'], 1)} | {f(m['spoken_exact_pct'], 0)} | "
                   f"{f(m['spoken_within_2mph_pct'], 0)} | {f(m['spoken_too_low_pct'], 0)} |")
    return out


def compare_table(title, d):
    out = [f"| {title} | n | rmin bias % | lal bias % | rmin MAPE % | lal MAPE % | rmin speed bias mph | lal speed bias mph | rmin speed MAE mph | lal speed MAE mph |",
           "|---|---|---|---|---|---|---|---|---|---|"]
    for k, v in d.items():
        a, b = v.get("rmin", {}), v.get("lal", {})
        if not a.get("n"):
            continue
        out.append(f"| {k} | {a['n']} | {f(a['bias_pct'], 1, True)} | {f(b['bias_pct'], 1, True)} | {f(a['mape_pct'])} | {f(b['mape_pct'])} | "
                   f"{f(a['speed_bias_mph'], 2, True)} | {f(b['speed_bias_mph'], 2, True)} | {f(a['speed_mae_mph'], 2)} | {f(b['speed_mae_mph'], 2)} |")
    return out


def main():
    j = json.loads(J.read_text())
    s, o, r, osm, cmds = j["sensitivity"], j["outliers"], j.get("real_data"), j.get("osm_validation"), j["commands"]
    L = ["# WS2: radius accuracy and advisory-sign validation", "",
         "Every number below is copied from `ws2-radius-accuracy.json` by `tools/tests/render_ws2_report.py`; the command that produced each section is listed at the end.", ""]
    g = s["grid"]
    L += ["## 1. Synthetic sensitivity sweep (ground truth known)", "",
          f"Grid: radii {g['radii']} m, deflection {g['sweeps']} deg, vertex spacing {g['spacings']} m, noise sigma {g['noises']} m (iid Gaussian on x and y, seeded), "
          f"shapes {g['shapes']} (clothoid = clothoid-arc-clothoid with 60 m or R/2 spirals), {g['trials']} trials per noisy cell, 80 m of tangent each side. "
          f"{s['trials']} trials, {s['detected']} detected by the old detector ({s['detect_rate'] * 100:.1f}%); all methods are scored on the same detected trials. "
          "The old method's detection threshold is raised to max(600 ft, 1.5 R) so wide curves still get an old-method estimate (favours the old method).", "",
          "Bias is the mean signed relative error of the radius (negative = too small = too slow). Speed columns use the app formula (paved, tread unsure, spoken = floor of the low end, `Screening.swift` lines 28-55 and 220-226).", ""]
    L += metric_table(s["methods"]) + [""]
    L += ["### Slices", ""] + compare_table("Slice", s["slices"]) + [""]
    for key, title in (("by_R", "True radius (m)"), ("by_noise", "Noise sigma (m)"), ("by_spacing", "Vertex spacing (m)"), ("by_sweep", "Deflection (deg)"), ("by_shape", "Shape")):
        L += [f"### By {title.lower()}", ""] + compare_table(title, s[key]) + [""]
    L += ["## 2. Outlier robustness", "",
          "Arc of 90 deg, 10 m vertex spacing, 1 m noise, two vertices pushed 25 m sideways. MAPE of radius and mean speed error (mph).", "",
          "| True R m | method | n | MAPE % | bias % | speed bias mph | speed MAE mph |", "|---|---|---|---|---|---|---|"]
    for R, d in o.items():
        for k, m in d.items():
            if m.get("n"):
                L.append(f"| {R} | {k} | {m['n']} | {f(m['mape_pct'])} | {f(m['bias_pct'], 1, True)} | {f(m['speed_bias_mph'], 2, True)} | {f(m['speed_mae_mph'], 2)} |")
    L.append("")
    if r:
        L += ["## 3. Real data: every curve in `ios/RydAR/curves.sqlite`", "",
              "No ground truth exists for these curves, so this shows how much the two methods disagree and how often the spoken speed changes, not which one is right. "
              "The database stores only the detected stretch (below 600 ft), resampled every 5 m and rounded to about 1 m, so the fit sees no tangent lead-in here; "
              "building with `--radius-method fit` gives it 60 m of line each side.", "",
              f"Curves in database: {r['curves_in_db']}. Evaluated: {r['curves_evaluated']}. Fit usable: {r['fit_ok']} (failed or degenerate: {r['fit_failed_or_degenerate']}).", "",
              "| Statistic | Value |", "|---|---|"]
        q = r["radius_ratio_fit_over_old"]
        L += [f"| radius ratio fit/old, p05 / p25 / median / p75 / p95 | {q['p05']:.2f} / {q['p25']:.2f} / {q['median']:.2f} / {q['p75']:.2f} / {q['p95']:.2f} |",
              f"| radius difference (ft), median / mean / p05 / p95 | {r['radius_diff_ft']['median']:+.1f} / {r['radius_diff_ft']['mean']:+.1f} / {r['radius_diff_ft']['p05']:+.1f} / {r['radius_diff_ft']['p95']:+.1f} |",
              f"| fit radius larger than old | {r['fit_larger_pct']:.1f}% |",
              f"| fit at least 10% larger / at least 10% smaller | {r['fit_larger_by_10pct_or_more_pct']:.1f}% / {r['fit_smaller_by_10pct_or_more_pct']:.1f}% |",
              f"| spoken speed changes | {r['spoken_speed_changed']} of {r['fit_ok']} ({r['spoken_speed_changed_pct']:.1f}%): {r['spoken_speed_raised']} raised, {r['spoken_speed_lowered']} lowered |",
              f"| spoken speed change mph, mean / median / p05 / p95 / max raise / max drop | {r['spoken_speed_change_mph']['mean']:+.2f} / {r['spoken_speed_change_mph']['median']:+.0f} / {r['spoken_speed_change_mph']['p05']:+.0f} / {r['spoken_speed_change_mph']['p95']:+.0f} / {r['spoken_speed_change_mph']['max_raise']:+d} / {r['spoken_speed_change_mph']['max_drop']:+d} |",
              f"| spoken speed changes by 5 mph or more | {r['spoken_speed_changed_by_5mph_or_more']} |",
              f"| median spoken speed old / new (mph) | {r['spoken_speed_old_vs_new_median_mph']['old']:.0f} / {r['spoken_speed_old_vs_new_median_mph']['new']:.0f} |", "",
              "Radius ratio histogram (fit / old):", "", "| ratio | curves |", "|---|---|"]
        L += [f"| {k} | {v} |" for k, v in r["radius_histogram_ratio"].items()] + [""]
        L += ["| Surface | n | spoken speed changed % | median ratio |", "|---|---|---|---|"]
        L += [f"| {k} | {v['n']} | {v['changed_pct']:.1f} | {v['median_ratio']:.2f} |" for k, v in r["by_surface"].items()] + [""]
    if osm:
        L += ["## 4. Public posted advisory speeds (OpenStreetMap, Arkansas)", "",
              "Source: OpenStreetMap contributors, ODbL. Nodes tagged `maxspeed:advisory`. Volunteer-mapped, not field-verified, mixed sign types (curve, ramp, intersection), distance-only matching, and the database only holds curves under 600 ft radius. "
              "The matched counts are small; read these as indicative, not as validation. Real validation awaits field photos (see `tools/advisory_validation/README.md`).", "",
              "| Subset @ max distance | signs | matched | ambiguous | no curve | method | exact % | within 5 mph % | within 10 mph % | mean error mph | median error mph | mean abs error mph |",
              "|---|---|---|---|---|---|---|---|---|---|---|---|"]
        for k, v in osm.items():
            for name, key in (("old", "old_radius_rmin"), ("new", "new_radius_fit")):
                a = v[key]
                if not a.get("n"):
                    L.append(f"| {k} | {v['signs']} | {v['matched']} | {v['ambiguous']} | {v['no_match']} | {name} | n=0 | | | | | |")
                    continue
                L.append(f"| {k} | {v['signs']} | {v['matched']} | {v['ambiguous']} | {v['no_match']} | {name} (n={a['n']}) | {a['exact_pct']:.0f} | {a['within_5_mph_pct']:.0f} | "
                         f"{a['within_10_mph_pct']:.0f} | {a['mean_signed_error_mph']:+.1f} | {a['median_signed_error_mph']:+.1f} | {a['mean_abs_error_mph']:.1f} |")
        L.append("")
    real = s["slices"]["realistic (noise<=1 m, spacing<=20 m, R 40-250 m)"]
    sparse = s["slices"]["sparse GIS (spacing 40 m, noise<=1 m)"]
    small = s["slices"]["R < 50 m"]
    n3 = s["slices"]["noise 3 m"]
    L += ["## Findings and limits", "",
          f"* In the realistic slice (noise up to 1 m, vertex spacing up to 20 m, radius 40-250 m) the line-arc-line fit cuts radius MAPE from {real['rmin']['mape_pct']:.1f}% to {real['lal']['mape_pct']:.1f}% and moves the mean spoken-speed error from {real['rmin']['speed_bias_mph']:+.2f} mph to {real['lal']['speed_bias_mph']:+.2f} mph. The shipped rmin is biased low ({real['rmin']['bias_pct']:+.1f}% radius), which is the too-slow bias the task suspected.",
          f"* It does not help everywhere. For R below 50 m the fit is worse than rmin (MAPE {small['lal']['mape_pct']:.1f}% vs {small['rmin']['mape_pct']:.1f}%), for 40 m vertex spacing it is slightly worse ({sparse['lal']['mape_pct']:.1f}% vs {sparse['rmin']['mape_pct']:.1f}%), and at 3 m noise the two are about equal on MAPE ({n3['lal']['mape_pct']:.1f}% vs {n3['rmin']['mape_pct']:.1f}%) although the fit is much less biased ({n3['lal']['bias_pct']:+.1f}% vs {n3['rmin']['bias_pct']:+.1f}%). These regimes are probably data-limited (vertices farther apart than the radius, noise comparable to the arc sagitta); this was not separately proven.",
          f"* The plateau-only stage (curvature profile, trapezoid segmentation, circle fit on the plateau) is not usable on its own: MAPE {s['methods']['plateau']['mape_pct']:.1f}%, positive bias {s['methods']['plateau']['bias_pct']:+.1f}%. It is kept as the starting point for the line-arc-line fit. The RANSAC trimming option made no difference in the outlier experiment (rows identical), so no claim is made for it; Huber weighting and spike removal are what is active.",
          f"* The fit is still imperfect with gross outliers: in the outlier experiment it is better than rmin but not accurate (MAPE {o['150']['lal']['mape_pct']:.0f}% at R 150 m vs {o['150']['rmin']['mape_pct']:.0f}%).",
          f"* The builder default is unchanged (rmin). Do not switch it on without a guard: on the {r['curves_evaluated']} database curves the fit changes {r['spoken_speed_changed_pct']:.0f}% of spoken speeds (mean {r['spoken_speed_change_mph']['mean']:+.2f} mph, {r['spoken_speed_lowered']} lowered, {r['spoken_speed_raised']} raised), {r['radius_histogram_ratio']['2.5-1000000000.0']} curves get a radius more than 2.5 times larger, and the largest single raise is {r['spoken_speed_change_mph']['max_raise']:+d} mph. Real-data disagreement has no ground truth, so it cannot say the fit is more right.",
          "* No real field validation exists yet. The public OpenStreetMap advisory nodes match too few curves for any conclusion; the field-photo workflow in tools/advisory_validation/README.md is how to get one.", ""]
    L += ["## Reproduce", ""]
    for k, v in cmds.items():
        L.append(f"* {k}: `{v['command']}` (took {v['seconds']} s)")
    L += ["", "Environment: python3 with numpy, scipy not needed, pytest, Pillow, geopandas (builder import). Tests: `python3 -m pytest tools/tests -q`.", ""]
    M.write_text("\n".join(L))
    print("wrote", M)


if __name__ == "__main__":
    main()
