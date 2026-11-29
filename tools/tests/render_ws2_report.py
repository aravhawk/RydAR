#!/usr/bin/env python3
"""Render docs/results/ws2-radius-accuracy.md from the .json next to it (numbers are copied, never typed).

    python3 tools/tests/render_ws2_report.py
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "docs" / "results"
J = RES / "ws2-radius-accuracy.json"
M = RES / "ws2-radius-accuracy.md"
NAMES = {"rmin": "old: min Menger radius (shipped)", "plateau": "new: arc-section circle fit", "lal": "new: line-arc-line fit (fit)",
         "fit_guarded": "new: guarded, production rules (fit_guarded)",
         "fit_guarded_tuned": "new: guarded, tuned thresholds only"}
ORDER = ("rmin", "plateau", "lal", "fit_guarded", "fit_guarded_tuned")


def f(x, nd=1, sign=False):
    if x is None:
        return ""
    return f"{x:+.{nd}f}" if sign else f"{x:.{nd}f}"


def metric_table(methods):
    out = ["| Method | n | Bias % | MAE m | MAPE % | p95 abs % | Speed bias mph | Speed MAE mph | Speed p95 mph | Spoken exact % | Within 2 mph % | Spoken too low % |",
           "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for k in ORDER:
        m = methods.get(k)
        if not m or not m.get("n"):
            continue
        out.append(f"| {NAMES[k]} | {m['n']} | {f(m['bias_pct'], 1, True)} | {f(m['mae_m'])} | {f(m['mape_pct'])} | {f(m['p95_abs_pct'])} | "
                   f"{f(m['speed_bias_mph'], 2, True)} | {f(m['speed_mae_mph'], 2)} | {f(m['speed_p95_abs_mph'], 1)} | {f(m['spoken_exact_pct'], 0)} | "
                   f"{f(m['spoken_within_2mph_pct'], 0)} | {f(m['spoken_too_low_pct'], 0)} |")
    return out


def compare_table(title, d):
    out = [f"| {title} | n | MAPE % rmin / fit / guarded | p95 abs % rmin / fit / guarded | Radius bias % rmin / fit / guarded | Speed bias mph rmin / fit / guarded | Speed MAE mph rmin / fit / guarded |",
           "|---|---|---|---|---|---|---|"]
    for k, v in d.items():
        a, b, c = v.get("rmin", {}), v.get("lal", {}), v.get("fit_guarded", {})
        if not a.get("n") or not c.get("n"):
            continue
        tri = lambda key, nd, s=False: " / ".join(f(x[key], nd, s) for x in (a, b, c))  # noqa: E731
        out.append(f"| {k} | {a['n']} | {tri('mape_pct', 1)} | {tri('p95_abs_pct', 0)} | {tri('bias_pct', 1, True)} | {tri('speed_bias_mph', 2, True)} | {tri('speed_mae_mph', 2)} |")
    return out


def real_table(title, d):
    q = d["radius_ratio_new_over_old"]
    sc = d["spoken_speed_change_mph"]
    return [f"| {title} | {d['n']} | {q['median']:.2f} ({q['p05']:.2f}-{q['p95']:.2f}) | {q['min']:.2f} / {q['max']:.2f} | "
            f"{d['spoken_speed_changed_pct']:.1f}% ({d['spoken_speed_changed_pct_population_weighted']:.1f}% weighted) | {d['spoken_speed_raised']} / {d['spoken_speed_lowered']} | "
            f"{sc['mean']:+.2f} | {sc['max_raise']:+d} / {sc['max_drop']:+d} | {d['spoken_speed_changed_by_5mph_or_more']} / {d['spoken_speed_changed_by_10mph_or_more']} | "
            f"{d['max_spoken_speed_new_mph']} vs {d['max_spoken_speed_old_mph']} |"]


def main():
    j = json.loads(J.read_text())
    s, o, cmds = j["sensitivity"], j["outliers"], j["commands"]
    rs, osm, nz = j.get("real_data_stratified"), j.get("osm_validation"), j.get("nz_cas_validation")
    rf_ = j.get("real_data_full")
    tune = json.loads((RES / "ws2-guard-tuning.json").read_text()) if (RES / "ws2-guard-tuning.json").exists() else None
    g = s["grid"]
    L = ["# WS2: radius accuracy and advisory-sign validation", "",
         "Every number below is copied from `ws2-radius-accuracy.json` (and `ws2-guard-tuning.json`) by `tools/tests/render_ws2_report.py`; the command that produced each section is listed at the end. "
         "Three estimators are compared: `rmin` (shipped), `fit` (line-arc-line fit, unguarded) and `fit_guarded` (the fit passed through the production guard, section 3).", ""]
    L += ["## 1. Synthetic sensitivity sweep (ground truth known)", "",
          f"Grid: radii {g['radii']} m, deflection {g['sweeps']} deg, vertex spacing {g['spacings']} m, noise sigma {g['noises']} m (iid Gaussian on x and y, seeded), "
          f"shapes {g['shapes']} (clothoid = clothoid-arc-clothoid with 60 m or R/2 spirals), {g['trials']} trials per noisy cell, 80 m of tangent each side. "
          f"{s['trials']} trials, {s['detected']} detected by the old detector ({s['detect_rate'] * 100:.1f}%); all methods are scored on the same detected trials. "
          "The old method's detection threshold is raised to max(600 ft, 1.5 R) so wide curves still get an old-method estimate (favours the old method). "
          "The guard's 600 ft radius ceiling clips every true radius above 183 m, so over the whole grid the guarded numbers are penalised for curves the app never flags; "
          "the production-domain slices (R <= 183 m) are the ones that apply.", "",
          "Bias is the mean signed relative error of the radius (negative = too small = too slow). Speed columns use the app formula (paved, tread unsure, spoken = floor of the low end, `Screening.swift` lines 28-55 and 220-226).", ""]
    L += metric_table(s["methods"]) + [""]
    L += ["### Slices (rmin / fit / fit_guarded)", ""] + compare_table("Slice", s["slices"]) + [""]
    for key, title in (("by_R", "True radius (m)"), ("by_noise", "Noise sigma (m)"), ("by_spacing", "Vertex spacing (m)"), ("by_sweep", "Deflection (deg)"), ("by_shape", "Shape")):
        L += [f"### By {title.lower()}", ""] + compare_table(title, s[key]) + [""]
    L += ["## 2. Outlier robustness (unguarded fit)", "",
          "Arc of 90 deg, 10 m vertex spacing, 1 m noise, two vertices pushed 25 m sideways. MAPE of radius and mean speed error (mph).", "",
          "| True R m | method | n | MAPE % | bias % | speed bias mph | speed MAE mph |", "|---|---|---|---|---|---|---|"]
    for R, d in o.items():
        for k, m in d.items():
            if m.get("n"):
                L.append(f"| {R} | {k} | {m['n']} | {f(m['mape_pct'])} | {f(m['bias_pct'], 1, True)} | {f(m['speed_bias_mph'], 2, True)} | {f(m['speed_mae_mph'], 2)} |")
    L.append("")
    if tune:
        c = tune["chosen"]
        c = tune["chosen"]
        L += ["## 3. The guarded estimator", "",
              "`fit_guarded` takes the line-arc-line fit and the shipped rmin radius for the same stretch and returns the fit unless a guard trips. "
              "Production rules (added by decision, direction explained): (a) if the shipped rmin radius or the fitted radius is under 50 m, keep rmin, because in the sweep the fit is worse than rmin below 50 m; "
              "(b) if the fit is more than 2.5 times rmin, treat it as an outlier jump and keep rmin rather than clamping. Both fall back to the lower-radius, lower-speed side, so the rules can only cancel a raise, never add one. "
              "Tuned rules: fall back to rmin when the fit is degenerate, its RMS residual is too high, or it has too few vertices; clamp the radius to [ratio_lo, ratio_hi] times rmin; never exceed 600 ft (the builder's detection limit, at most about 34 mph spoken on paved road).", "",
              f"The tuned thresholds were chosen by grid search ({len(tune['search_space']['ratio_lo']) * len(tune['search_space']['ratio_hi']) * len(tune['search_space']['max_rms_m']) * len(tune['search_space']['min_sweep_deg']) * len(tune['search_space']['min_points']) * len(tune['search_space']['min_rmin_m'])} combinations) on a separate seeded split "
              f"({tune['trials']} detected trials; radii {tune['grid']['radii']}, deflections {tune['grid']['sweeps']}, spacings {tune['grid']['spacings']}, noise {tune['grid']['noises']}), none of whose values appear in the reported grid in section 1. "
              "Objective: mean absolute spoken-speed error. Chosen: " + ", ".join(f"{k} = {v:g}" for k, v in c.items()) + ". "
              f"On the tuning split itself the speed MAE is rmin {tune['tune_split_speed_mae_mph']['rmin']:.2f}, fit {tune['tune_split_speed_mae_mph']['fit']:.2f}, tuned guard {tune['tune_split_speed_mae_mph']['fit_guarded']:.2f} mph "
              "(in-sample, not the results). `fit_guarded` is the tuned thresholds plus the two production rules (ratio_hi lowered to 2.5, small-radius floor 50 m); `fit_guarded_tuned` is the tuned thresholds alone, evaluated alongside. The 50 m and 2.5x values were set by decision, not tuned.",
              "", "The tuned ratio_lo = 1.0 makes the guard one-sided: relative to the shipped rmin it can raise a spoken speed but never lower it. That follows from rmin being biased low on the synthetic sweep. Raising speeds is the less conservative direction, so it is a decision for a human, not a given.", ""]
    if rf_:
        L += ["## 4. Real data: curves in `ios/RydAR/curves.sqlite`", "",
              "No ground truth exists for these curves, so this shows how much the estimators disagree with the shipped radius and how often the spoken speed changes, not which is right. "
              "The database stores only the detected stretch (below 600 ft), resampled every 5 m and rounded to about 1 m, so the fit sees no tangent lead-in here; "
              "building with `--radius-method fit_guarded` gives it 60 m of line each side.", ""]
    if rf_:
        L += ["### Unguarded vs guarded, all curves", "",
              f"All {rf_['curves_evaluated']} curves, {rf_['usable']} with a usable result. Speed columns are changes versus the shipped spoken speed.", "",
              "| Estimator | n | radius ratio median (p05-p95) | ratio min / max | spoken speed changed | raised / lowered | mean change mph | max raise / max drop mph | changed by >=5 / >=10 mph | max spoken speed new vs old |",
              "|---|---|---|---|---|---|---|---|---|---|"]
        for k, name in (("fit", "fit (unguarded)"), ("fit_guarded", "fit_guarded (production)"), ("fit_guarded_tuned", "fit_guarded_tuned")):
            L += real_table(name, rf_[k])
        L += ["", "Why the production guard stepped in (count of curves): " + ", ".join(f"{k} {v}" for k, v in sorted(rf_["guard_reasons"].items(), key=lambda kv: -kv[1])) + ".", ""]
    if rs:
        L += ["### Unguarded vs guarded, stratified sample", "",
              f"Sample: {rs['sampling']}; {rs['curves_evaluated']} curves drawn from {rs['curves_in_db']}, {rs['usable']} with a usable result (the full-database run above covers every curve; the sample is a cross-check, and its unguarded row can be compared with the full run). "
              "Speed columns are changes versus the shipped spoken speed.", "",
              "| Estimator | n | radius ratio median (p05-p95) | ratio min / max | spoken speed changed | raised / lowered | mean change mph | max raise / max drop mph | changed by >=5 / >=10 mph | max spoken speed new vs old |",
              "|---|---|---|---|---|---|---|---|---|---|"]
        for k, name in (("fit", "fit (unguarded)"), ("fit_guarded", "fit_guarded (production)"), ("fit_guarded_tuned", "fit_guarded_tuned")):
            L += real_table(name, rs[k])
        L += ["", "Why the guard stepped in (fit_guarded, count of curves): " + ", ".join(f"{k} {v}" for k, v in sorted(rs["guard_reasons"].items(), key=lambda kv: -kv[1])) + ".", ""]
    if nz:
        L += ["## 5. Real posted advisory speeds (New Zealand, from Kaggle)", "",
              "Ground truth: the NZTA Crash Analysis System, field `advisorySpeed` (km/h), the advisory posted where each crash happened, with the crash location. "
              "Dataset `maryamrahmani/crash-analysis-system-cas-data-new-zealand` on Kaggle, licence CC BY 4.0 (file `Crash_Analysis_System_(CAS)_data_may_2026.csv`, not committed). Geometry: OpenStreetMap (ODbL). "
              f"{nz['cas_rows_with_advisory_open_road_no_intersection']} open-road non-intersection crash rows carry an advisory speed; {nz['distinct_sites_after_150m_dedup']} distinct sites after merging crashes within 150 m on the same road and advisory; "
              f"{nz['sites_sampled']} sampled (seed {nz['seed']}); {nz['sites_evaluated']} evaluated; dropped: " + ", ".join(f"{k} {v}" for k, v in nz["dropped"].items()) + ". "
              "Per-site results are in `ws2-nz-cas-sites.csv`. Posted km/h was converted to mph; RydAR's speed is the app's spoken speed for each radius. "
              "The curve is the stretch (builder detector, 1700 ft threshold) nearest the crash point on the OSM road; the crash is somewhere along the curve, not at its apex.", ""]
        for scope, title in (("all", "All evaluated sites"), ("production_domain_rmin_le_600ft", "Production domain: shipped radius at most 600 ft")):
            if scope not in nz:
                continue
            L += [f"### {title}", "", "| Method | n | mean error mph | median error mph | MAE mph | p95 abs mph | within 5 mph % | within 10 mph % | RydAR below posted % | Pearson r | MAE reduction vs rmin, mph (95% CI) |",
                  "|---|---|---|---|---|---|---|---|---|---|---|"]
            for k in ("rmin", "fit", "fit_guarded", "fit_guarded_tuned"):
                m = nz[scope][k]
                red = m.get("mae_reduction_vs_rmin_mph")
                L.append(f"| {k} | {m['n']} | {m['mean_signed_error_mph']:+.1f} | {m['median_signed_error_mph']:+.1f} | {m['mean_abs_error_mph']:.1f} | {m['p95_abs_error_mph']:.1f} | {m['within_5_mph_pct']:.0f} | {m['within_10_mph_pct']:.0f} | "
                         f"{m['rydar_lower_than_posted_pct']:.0f} | {m['pearson_r_with_posted']:.2f} | " + (f"{red['mean']:.2f} ({red['ci95_low']:.2f} to {red['ci95_high']:.2f})" if red else "") + " |")
            L.append("")
        L += ["Guard reasons on these sites: " + ", ".join(f"{k} {v}" for k, v in nz["guard_reasons"].items()) + " (capped_max_radius is common because many NZ highway curves are wider than 600 ft, outside what the app flags).", ""]
    if osm:
        L += ["## 6. Public posted advisory speeds (OpenStreetMap, Arkansas)", "",
              "Source: OpenStreetMap contributors, ODbL. Nodes tagged `maxspeed:advisory`. Volunteer-mapped, not field-verified, mixed sign types (curve, ramp, intersection), distance-only matching, and the database only holds curves under 600 ft radius. "
              "The matched counts are small; read these as indicative, not as validation. Real Arkansas validation awaits field photos (see `tools/advisory_validation/README.md`).", "",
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
    sl = s["slices"]
    real = sl["realistic (noise<=1 m, spacing<=20 m, R 40-250 m)"]
    prod = sl["production domain, realistic (R 40-183 m, noise<=1 m, spacing<=20 m)"]
    prod_all = sl["production domain (R <= 600 ft = 183 m)"]
    small, sparse, n3 = sl["R < 50 m"], sl["sparse GIS (spacing 40 m, noise<=1 m)"], sl["noise 3 m"]
    L += ["## Findings and limits", "",
          f"* Synthetic, production domain with realistic geometry (R 40-183 m, noise up to 1 m, spacing up to 20 m, n={prod['rmin']['n']}): radius MAPE rmin {prod['rmin']['mape_pct']:.1f}%, fit {prod['lal']['mape_pct']:.1f}%, fit_guarded {prod['fit_guarded']['mape_pct']:.1f}%; "
          f"spoken-speed bias {prod['rmin']['speed_bias_mph']:+.2f} / {prod['lal']['speed_bias_mph']:+.2f} / {prod['fit_guarded']['speed_bias_mph']:+.2f} mph; speed MAE {prod['rmin']['speed_mae_mph']:.2f} / {prod['lal']['speed_mae_mph']:.2f} / {prod['fit_guarded']['speed_mae_mph']:.2f} mph. The shipped rmin is biased low ({prod['rmin']['bias_pct']:+.1f}% radius).",
          f"* The guard costs little where the app operates: over the whole production domain speed MAE is rmin {prod_all['rmin']['speed_mae_mph']:.2f}, fit {prod_all['lal']['speed_mae_mph']:.2f}, fit_guarded {prod_all['fit_guarded']['speed_mae_mph']:.2f} mph. Over the full grid it looks worse than the unguarded fit only because of the 600 ft ceiling (section 1 note).",
          f"* The regimes where the fit is weak remain weak after guarding. R < 50 m: MAPE rmin {small['rmin']['mape_pct']:.1f}%, fit {small['lal']['mape_pct']:.1f}%, guarded {small['fit_guarded']['mape_pct']:.1f}%. 40 m vertex spacing: {sparse['rmin']['mape_pct']:.1f}% / {sparse['lal']['mape_pct']:.1f}% / {sparse['fit_guarded']['mape_pct']:.1f}%. 3 m noise: {n3['rmin']['mape_pct']:.1f}% / {n3['lal']['mape_pct']:.1f}% / {n3['fit_guarded']['mape_pct']:.1f}%. The tuned small-radius floor came out as zero: with the speed-MAE objective the search did not choose to fall back to rmin for small radii, even though MAPE is worse there.",
          f"* The plateau-only stage is not usable alone (MAPE {s['methods']['plateau']['mape_pct']:.1f}%); it initialises the line-arc-line fit. RANSAC trimming made no difference in the outlier experiment, so no claim is made for it.",
          ]
    if rs:
        gq, ga, gc = rs["fit_guarded"], rs["fit"], rs["fit_guarded_tuned"]
        L.append(f"* On {rs['curves_evaluated']} stratified real curves the unguarded fit changes {ga['spoken_speed_changed_pct']:.0f}% of spoken speeds with a largest raise of {ga['spoken_speed_change_mph']['max_raise']:+d} mph; "
                 f"fit_guarded changes {gq['spoken_speed_changed_pct']:.0f}% (all in one direction: {gq['spoken_speed_raised']} raised, {gq['spoken_speed_lowered']} lowered), largest raise {gq['spoken_speed_change_mph']['max_raise']:+d} mph, "
                 f"radius ratio never above {gq['radius_ratio_new_over_old']['max']:.2f}, highest spoken speed {gq['max_spoken_speed_new_mph']} mph (shipped {gq['max_spoken_speed_old_mph']}); the tuned-only variant's largest raise is {gc['spoken_speed_change_mph']['max_raise']:+d} mph.")
    if rf_:
        fq, fa, fc = rf_["fit_guarded"], rf_["fit"], rf_["fit_guarded_tuned"]
        L.append(f"* On the full database ({rf_['curves_evaluated']} curves, {rf_['usable']} usable) the unguarded fit changes {fa['spoken_speed_changed_pct']:.0f}% of spoken speeds (raised {fa['spoken_speed_raised']}, lowered {fa['spoken_speed_lowered']}, largest raise {fa['spoken_speed_change_mph']['max_raise']:+d} mph, highest spoken speed {fa['max_spoken_speed_new_mph']} mph against {fa['max_spoken_speed_old_mph']} shipped). "
                 f"fit_guarded changes {fq['spoken_speed_changed']} ({fq['spoken_speed_changed_pct']:.1f}%): {fq['spoken_speed_raised']} raised, {fq['spoken_speed_lowered']} lowered, largest raise {fq['spoken_speed_change_mph']['max_raise']:+d} mph, {fq['spoken_speed_changed_by_5mph_or_more']} by 5 mph or more, "
                 f"radius ratio to rmin at most {fq['radius_ratio_new_over_old']['max']:.3f}, highest spoken speed {fq['max_spoken_speed_new_mph']} mph (shipped {fq['max_spoken_speed_old_mph']}). The tuned-only variant changes {fc['spoken_speed_changed_pct']:.1f}% with a largest raise of {fc['spoken_speed_change_mph']['max_raise']:+d} mph.")
    if nz:
        a_ = nz["all"]
        L.append(f"* Against real posted advisories (NZ, {a_['rmin']['n']} sites) every method sits well below the sign: mean error rmin {a_['rmin']['mean_signed_error_mph']:+.1f}, fit {a_['fit']['mean_signed_error_mph']:+.1f}, fit_guarded {a_['fit_guarded']['mean_signed_error_mph']:+.1f} mph. "
                 f"The fit methods are closer than rmin (MAE {a_['rmin']['mean_abs_error_mph']:.1f} to {a_['fit']['mean_abs_error_mph']:.1f} / {a_['fit_guarded']['mean_abs_error_mph']:.1f}; paired reduction for fit_guarded {a_['fit_guarded']['mae_reduction_vs_rmin_mph']['mean']:.2f} mph, 95% CI {a_['fit_guarded']['mae_reduction_vs_rmin_mph']['ci95_low']:.2f} to {a_['fit_guarded']['mae_reduction_vs_rmin_mph']['ci95_high']:.2f}), "
                 "but a large offset remains for every method. RydAR's formula (adverse superelevation e = -0.02, wet-pavement friction 0.15) is deliberately conservative relative to ball-bank advisory speeds, which probably explains much of it; this check cannot separate formula conservatism from radius error.")
    L += ["* The builder default is unchanged (rmin). `--radius-method fit_guarded` is available for evaluation; because the guard only raises speeds, a human should decide whether that direction is acceptable before any shipped data uses it.",
          "* No Arkansas field validation exists yet; the OSM Arkansas nodes match too few curves, and the NZ result is a different country, road authority and geometry source (OSM rather than state GIS).",
          "* Kaggle datasets searched, and why only one was used: see `ws2-kaggle-search.md`.", ""]
    L += ["## Reproduce", ""]
    for k, v in cmds.items():
        if k == "real_data":
            continue
        L.append(f"* {k}: `{v['command']}` (took {v['seconds']} s)")
    L += ["* guard_tuning: `python3 tools/tests/guard_tuning.py` (writes ws2-guard-tuning.json)",
          "", "Environment: python3 with numpy, pytest, Pillow, pandas, pyproj, shapely, geopandas (builder import). Tests: `python3 -m pytest tools/tests -q`.", ""]
    M.write_text("\n".join(L))
    print("wrote", M)


if __name__ == "__main__":
    main()
