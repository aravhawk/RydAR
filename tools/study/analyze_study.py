#!/usr/bin/env python3
"""Analyze RydAR pilot-study exports: curve entry speed with warnings on versus muted.

Usage:
    python3 tools/study/analyze_study.py driver1.csv driver2.csv --out out_dir [--label "..."]

Every input CSV is one driver's export (the file is the driver; the app has no account or driver id).
Passes are de-duplicated by pass_id, so re-exporting the same phone is harmless.

Estimand: effect of warnings = mean(on) - mean(muted). A negative effect on speed over the advisory
means warnings slowed drivers. Estimates:
  * within-curve (curve and driver fixed effects): residualize outcome and treatment against curve and
    driver, then one slope. Curves driven under only one condition carry no information and drop out.
    Driver effects belong in the model because conditions are balanced inside each driver.
  * paired curves: mean of per-curve (on - muted) differences, each curve weighted equally.
  * unadjusted difference in means, for reference.
Uncertainty:
  * cluster-robust (CR1) standard errors with t quantiles, clustered by trip and by driver.
  * cluster bootstrap (percentile), resampling drivers (default) or trips.
  * permutation p-value that reshuffles randomized trips' conditions within a driver.
Only numpy is required. matplotlib is optional and only draws the plots.
"""
import argparse
import csv
import json
import math
import os
import sys

import numpy as np

COLUMNS = [
    "pass_id", "trip_id", "curve_id", "condition", "assignment_method", "assignment_seed",
    "driver_mode", "hour_utc", "warning_triggered", "entry_speed_mph", "min_speed_mph",
    "warning_speed_mph", "warning_distance_m", "warning_gps_accuracy_m", "entry_gps_accuracy_m",
    "advisory_mph", "radius_ft", "surface",
]
NUMERIC = [
    "entry_speed_mph", "min_speed_mph", "warning_speed_mph", "warning_distance_m",
    "warning_gps_accuracy_m", "entry_gps_accuracy_m", "advisory_mph", "radius_ft",
]


# ----------------------------------------------------------------------------- data

def load(paths, max_gps_accuracy=None):
    """Reads exports. Returns a dict of numpy arrays, one entry per de-duplicated pass."""
    rows, seen = [], set()
    for driver, path in enumerate(paths):
        with open(path, newline="") as handle:
            reader = csv.DictReader(handle)
            missing = [c for c in COLUMNS if c not in (reader.fieldnames or [])]
            if missing:
                raise SystemExit(f"{path}: missing columns {missing}")
            for row in reader:
                if row["pass_id"] in seen:
                    continue
                seen.add(row["pass_id"])
                row["driver"] = driver
                rows.append(row)
    return build(rows, max_gps_accuracy)


def build(rows, max_gps_accuracy=None):
    """Turns row dicts (CSV strings or numbers, plus a driver index) into numpy arrays."""
    if not rows:
        raise SystemExit("no rows")
    data = {"driver": np.array([r["driver"] for r in rows])}
    for name in NUMERIC:
        data[name] = np.array([float(r[name]) if str(r[name]) != "" else np.nan for r in rows])
    data["warning_triggered"] = np.array([str(r["warning_triggered"]) == "1" for r in rows])
    data["muted"] = np.array([r["condition"] == "muted" for r in rows])
    data["randomized"] = np.array([r["assignment_method"] == "randomized" for r in rows])
    data["curve"] = _codes([r["curve_id"] for r in rows])
    data["trip"] = _codes([r["trip_id"] for r in rows])
    data["driver_mode"] = np.array([r["driver_mode"] for r in rows])
    if max_gps_accuracy is not None:
        acc = data["entry_gps_accuracy_m"]
        keep = np.isnan(acc) | (acc <= max_gps_accuracy)
        data = {k: v[keep] for k, v in data.items()}
    return data


def _codes(values):
    index = {}
    return np.array([index.setdefault(v, len(index)) for v in values])


def outcomes(d):
    """Outcome name -> (values, mask of rows that have it, description)."""
    entry, adv = d["entry_speed_mph"], d["advisory_mph"]
    trig = d["warning_triggered"]
    return {
        "entry_over_advisory_all": (
            entry - adv, ~np.isnan(entry),
            "entry speed minus advisory (mph), all passes with an entry speed (intent to treat)"),
        "entry_over_advisory_warned": (
            entry - adv, ~np.isnan(entry) & trig,
            "entry speed minus advisory (mph), passes where a warning was triggered (played or muted)"),
        "warning_to_entry_reduction": (
            d["warning_speed_mph"] - entry, ~np.isnan(entry) & ~np.isnan(d["warning_speed_mph"]) & trig,
            "speed at warning point minus entry speed (mph); larger is more slowing"),
        "min_over_advisory_warned": (
            d["min_speed_mph"] - adv, ~np.isnan(d["min_speed_mph"]) & trig,
            "slowest speed in the curve minus advisory (mph), warned passes"),
    }


# ----------------------------------------------------------------------------- estimators

def _demean(x, groups, sizes):
    return x - (np.bincount(groups, x, len(sizes)) / sizes)[groups]


def fe_fit(y, t, curve, driver=None):
    """Slope of y on t with curve fixed effects and, when given, driver fixed effects.

    Demeans y and t by curve and by driver in turn until they stop moving (Frisch-Waugh).
    Returns beta, residualized t, residualized y, and the number of fixed-effect parameters
    that carry information (curves seen under both conditions, plus drivers minus one).
    """
    n_curves = curve.max() + 1
    count = np.bincount(curve, minlength=n_curves).astype(float)
    sizes = np.maximum(count, 1)
    t_mean = np.bincount(curve, t, n_curves) / sizes
    informative = int(((t_mean > 1e-12) & (t_mean < 1 - 1e-12) & (count >= 2)).sum())
    tt, yy = _demean(t, curve, sizes), _demean(y, curve, sizes)
    if driver is not None and driver.max() > 0:
        d_sizes = np.maximum(np.bincount(driver).astype(float), 1)
        for _ in range(200):
            before = tt.copy()
            tt, yy = _demean(tt, driver, d_sizes), _demean(yy, driver, d_sizes)
            tt, yy = _demean(tt, curve, sizes), _demean(yy, curve, sizes)
            if np.abs(tt - before).max() < 1e-12:
                break
        informative += int(driver.max())
    den = float((tt * tt).sum())
    beta = float((tt * yy).sum() / den) if den > 1e-12 else float("nan")
    return beta, tt, yy, informative


def paired_curve_diff(y, t, curve):
    """Mean over curves with both conditions of (mean on - mean muted). Returns value and curve count."""
    n_curves = curve.max() + 1
    n_on = np.bincount(curve, t == 1, n_curves).astype(float)
    n_muted = np.bincount(curve, t == 0, n_curves).astype(float)
    sum_on = np.bincount(curve, np.where(t == 1, y, 0.0), n_curves)
    sum_muted = np.bincount(curve, np.where(t == 0, y, 0.0), n_curves)
    both = (n_on > 0) & (n_muted > 0)
    if not both.any():
        return float("nan"), 0
    diff = sum_on[both] / n_on[both] - sum_muted[both] / n_muted[both]
    return float(diff.mean()), int(both.sum())


def cr1_interval(tt, yy, beta, cluster, informative, level=0.95):
    """CR1 cluster-robust CI for the within-curve slope, using t with G-1 degrees of freedom."""
    den = float((tt * tt).sum())
    resid = yy - beta * tt
    _, inverse = np.unique(cluster, return_inverse=True)
    scores = np.bincount(inverse, tt * resid)
    groups = len(scores)
    n = len(tt)
    if groups < 2 or den <= 0:
        return float("nan"), float("nan"), float("nan"), groups
    dof_fix = (groups / (groups - 1)) * ((n - 1) / max(n - (informative + 1), 1))
    se = math.sqrt(float((scores ** 2).sum()) * dof_fix) / den
    crit = t_quantile(0.5 + level / 2, groups - 1)
    return beta - crit * se, beta + crit * se, se, groups


def t_quantile(p, dof):
    """Quantile of Student's t by bisection on the regularized incomplete beta function."""
    lo, hi = 0.0, 1000.0
    for _ in range(100):
        mid = (lo + hi) / 2
        if _t_cdf(mid, dof) < p:
            lo = mid
        else:
            hi = mid
    return (lo + hi) / 2


def _t_cdf(x, dof):
    if x == 0:
        return 0.5
    tail = 0.5 * _betainc(dof / 2, 0.5, dof / (dof + x * x))
    return 1 - tail if x > 0 else tail


def _betainc(a, b, x):
    if x <= 0:
        return 0.0
    if x >= 1:
        return 1.0
    front = math.exp(math.lgamma(a + b) - math.lgamma(a) - math.lgamma(b) + a * math.log(x) + b * math.log1p(-x))
    if x < (a + 1) / (a + b + 2):
        return front * _betacf(a, b, x) / a
    return 1 - front * _betacf(b, a, 1 - x) / b


def _betacf(a, b, x):
    tiny = 1e-300
    c, d = 1.0, 1 - (a + b) * x / (a + 1)
    d = 1 / (d if abs(d) > tiny else tiny)
    h = d
    for m in range(1, 300):
        m2 = 2 * m
        aa = m * (b - m) * x / ((a + m2 - 1) * (a + m2))
        d = 1 + aa * d
        d = 1 / (d if abs(d) > tiny else tiny)
        c = 1 + aa / c
        c = c if abs(c) > tiny else tiny
        h *= d * c
        aa = -(a + m) * (a + b + m) * x / ((a + m2) * (a + m2 + 1))
        d = 1 + aa * d
        d = 1 / (d if abs(d) > tiny else tiny)
        c = 1 + aa / c
        c = c if abs(c) > tiny else tiny
        delta = d * c
        h *= delta
        if abs(delta - 1) < 1e-12:
            break
    return h


def cluster_bootstrap(cluster, boot, rng, statistic):
    """Percentile interval of statistic(row_indices) over resampled clusters."""
    ids = np.unique(cluster)
    members = [np.flatnonzero(cluster == c) for c in ids]
    draws = np.empty(boot)
    for i in range(boot):
        pick = rng.integers(0, len(ids), len(ids))
        rows = np.concatenate([members[j] for j in pick])
        draws[i] = statistic(rows)
    draws = draws[~np.isnan(draws)]
    if len(draws) < 10:
        return float("nan"), float("nan"), draws
    return float(np.percentile(draws, 2.5)), float(np.percentile(draws, 97.5)), draws


def permutation_p(y, t, curve, trip, driver, randomized, perms, rng):
    """Two-sided p for the within-curve slope; reshuffles whole trips' conditions within each driver."""
    if not randomized.all():
        return float("nan")
    observed = fe_fit(y, t, curve, driver)[0]
    if np.isnan(observed):
        return float("nan")
    trips = np.unique(trip)
    trip_driver = {tr: driver[np.flatnonzero(trip == tr)[0]] for tr in trips}
    trip_cond = {tr: t[np.flatnonzero(trip == tr)[0]] for tr in trips}
    by_driver = {}
    for tr in trips:
        by_driver.setdefault(trip_driver[tr], []).append(tr)
    rows_of = {tr: np.flatnonzero(trip == tr) for tr in trips}
    hits, done = 0, 0
    for _ in range(perms):
        shuffled = np.empty(len(t))
        for group in by_driver.values():
            labels = rng.permutation([trip_cond[tr] for tr in group])
            for tr, label in zip(group, labels):
                shuffled[rows_of[tr]] = label
        value = fe_fit(y, shuffled, curve, driver)[0]
        if np.isnan(value):
            continue
        done += 1
        hits += abs(value) >= abs(observed) - 1e-12
    return (hits + 1) / (done + 1)


def analyze_outcome(d, values, mask, boot, perms, cluster_by, seed):
    """All estimates for one outcome. t is 1 when warnings were on, so effects are on minus muted."""
    rng = np.random.default_rng(seed)
    y = values[mask].astype(float)
    t = (~d["muted"][mask]).astype(float)  # 1 = warnings on
    curve = _codes(list(d["curve"][mask]))
    trip, driver = _codes(list(d["trip"][mask])), _codes(list(d["driver"][mask]))
    randomized = d["randomized"][mask]
    out = {
        "n_passes": int(len(y)), "n_on": int(t.sum()), "n_muted": int((1 - t).sum()),
        "n_trips": int(len(np.unique(trip))), "n_drivers": int(len(np.unique(driver))),
        "n_curves": int(curve.max() + 1) if len(y) else 0,
    }
    if len(y) < 4 or t.min() == t.max():
        out["error"] = "need passes under both conditions"
        return out
    out["mean_on"], out["mean_muted"] = float(y[t == 1].mean()), float(y[t == 0].mean())
    out["unadjusted_diff"] = out["mean_on"] - out["mean_muted"]
    beta, tt, yy, informative = fe_fit(y, t, curve, driver)
    out["within_curve_effect"] = beta
    out["informative_curves"] = informative
    paired, paired_curves = paired_curve_diff(y, t, curve)
    out["paired_curve_effect"] = paired
    out["paired_curves"] = paired_curves
    if informative:
        for label, cl in (("trip", trip), ("driver", driver)):
            lo, hi, se, groups = cr1_interval(tt, yy, beta, cl, informative)
            out[f"within_curve_cr1_{label}"] = {"lo": lo, "hi": hi, "se": se, "clusters": groups}
        cluster = trip if cluster_by == "trip" else driver
        lo, hi, draws = cluster_bootstrap(
            cluster, boot, rng,
            lambda r: fe_fit(y[r], t[r], _recode(curve[r]), _recode(driver[r]))[0])
        out["within_curve_bootstrap"] = {"lo": lo, "hi": hi, "cluster": cluster_by, "draws": int(len(draws))}
        out["_draws"] = draws
        lo, hi, _ = cluster_bootstrap(
            cluster, boot, rng, lambda r: paired_curve_diff(y[r], t[r], _recode(curve[r]))[0])
        out["paired_curve_bootstrap"] = {"lo": lo, "hi": hi, "cluster": cluster_by}
        resid_sd = float(np.std(yy - beta * tt, ddof=1)) if len(y) > 2 else float("nan")
        out["effect_size_within_curve_sd"] = beta / resid_sd if resid_sd > 0 else float("nan")
        out["permutation_p"] = permutation_p(y, t, curve, trip, driver, randomized, perms, rng)
    lo, hi, _ = cluster_bootstrap(
        trip if cluster_by == "trip" else driver, boot, rng,
        lambda r: float(y[r][t[r] == 1].mean() - y[r][t[r] == 0].mean()) if 0 < t[r].sum() < len(r) else float("nan"))
    out["unadjusted_bootstrap"] = {"lo": lo, "hi": hi}
    pooled = math.sqrt((y[t == 1].var(ddof=1) + y[t == 0].var(ddof=1)) / 2) if min(t.sum(), (1 - t).sum()) > 1 else float("nan")
    out["effect_size_unadjusted_cohens_d"] = out["unadjusted_diff"] / pooled if pooled > 0 else float("nan")
    return out


def _recode(curve):
    return np.unique(curve, return_inverse=True)[1]


def balance(d):
    """Randomization check: pre-treatment quantities should look alike in both arms."""
    trig = d["warning_triggered"]
    rows = {}
    for name in ("warning_speed_mph", "warning_distance_m", "advisory_mph", "radius_ft"):
        v = d[name]
        a, b = v[trig & ~d["muted"] & ~np.isnan(v)], v[trig & d["muted"] & ~np.isnan(v)]
        rows[name] = {
            "on_mean": float(a.mean()) if len(a) else None, "muted_mean": float(b.mean()) if len(b) else None,
            "on_n": int(len(a)), "muted_n": int(len(b)),
        }
    rate = lambda m: float(trig[m].mean()) if m.any() else None
    rows["warning_trigger_rate"] = {"on": rate(~d["muted"]), "muted": rate(d["muted"])}
    return rows


def run(paths, out_dir, label, boot=2000, perms=2000, cluster_by="driver", seed=1, max_gps_accuracy=None, plots=True):
    d = load(paths, max_gps_accuracy)
    summary = {
        "label": label, "inputs": [os.path.basename(p) for p in paths],
        "passes": int(len(d["curve"])), "drivers": int(len(np.unique(d["driver"]))),
        "trips": int(len(np.unique(d["trip"]))), "curves": int(len(np.unique(d["curve"]))),
        "passes_on": int((~d["muted"]).sum()), "passes_muted": int(d["muted"].sum()),
        "passes_with_warning": int(d["warning_triggered"].sum()),
        "driver_modes": sorted(set(d["driver_mode"])),
        "bootstrap_draws": boot, "permutations": perms, "cluster_by": cluster_by, "seed": seed,
    }
    results = {}
    draws = {}
    for i, (name, (values, mask, text)) in enumerate(outcomes(d).items()):
        res = analyze_outcome(d, values, mask, boot, perms, cluster_by, seed + i)
        res["description"] = text
        draws[name] = res.pop("_draws", None)
        results[name] = res
    report = {"summary": summary, "balance": balance(d), "results": results}
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "study_results.json"), "w") as handle:
        json.dump(report, handle, indent=2, sort_keys=True, default=_json_default)
    figures = _plots(d, results, draws, out_dir) if plots else []
    with open(os.path.join(out_dir, "study_report.md"), "w") as handle:
        handle.write(markdown(report, figures))
    return report


def _json_default(value):
    if isinstance(value, (np.floating, np.integer)):
        return value.item()
    raise TypeError(type(value))


def _fmt(x, places=2):
    return "n/a" if x is None or (isinstance(x, float) and math.isnan(x)) else f"{x:.{places}f}"


def _ci(block):
    return f"[{_fmt(block['lo'])}, {_fmt(block['hi'])}]" if block else "n/a"


def markdown(report, figures):
    s = report["summary"]
    lines = ["# RydAR pilot study: warnings on versus muted", ""]
    if s["label"]:
        lines += [f"> **{s['label']}**", ""]
    lines += [
        f"Inputs: {', '.join(s['inputs'])}. {s['passes']} passes, {s['drivers']} drivers, {s['trips']} trips, "
        f"{s['curves']} curves. Passes with warnings on: {s['passes_on']}; muted: {s['passes_muted']}; "
        f"passes where a warning was triggered (played or muted): {s['passes_with_warning']}.",
        "",
        "Effect = mean(warnings on) minus mean(muted), in mph. Intervals are 95%. "
        f"Bootstrap: {s['bootstrap_draws']} draws, clusters = {s['cluster_by']}; seed {s['seed']}.",
        "",
        "| outcome | n on / muted | within-curve effect | CR1 CI (trip) | CR1 CI (driver) | bootstrap CI | paired-curve effect (curves) | unadjusted | effect size | perm. p |",
        "|---|---|---|---|---|---|---|---|---|---|",
    ]
    for name, r in report["results"].items():
        if "error" in r:
            lines.append(f"| {name} | {r['n_on']} / {r['n_muted']} | {r['error']} |  |  |  |  |  |  |  |")
            continue
        lines.append(
            f"| {name} | {r['n_on']} / {r['n_muted']} | {_fmt(r.get('within_curve_effect'))} "
            f"| {_ci(r.get('within_curve_cr1_trip'))} ({r.get('within_curve_cr1_trip', {}).get('clusters', 'n/a')} trips) "
            f"| {_ci(r.get('within_curve_cr1_driver'))} ({r.get('within_curve_cr1_driver', {}).get('clusters', 'n/a')} drivers) "
            f"| {_ci(r.get('within_curve_bootstrap'))} "
            f"| {_fmt(r.get('paired_curve_effect'))} ({r.get('paired_curves', 0)}) "
            f"| {_fmt(r.get('unadjusted_diff'))} {_ci(r.get('unadjusted_bootstrap'))} "
            f"| {_fmt(r.get('effect_size_within_curve_sd'))} sd | {_fmt(r.get('permutation_p'), 3)} |")
    lines += ["", "Outcome definitions:", ""]
    for name, r in report["results"].items():
        lines.append(f"- **{name}**: {r['description']}.")
    lines += [
        "",
        "Reading the table: the primary comparison is the within-curve effect on the warned passes. "
        "A warning is triggered by speed at the warning point, which is before the driver can react, so "
        "comparing warned passes across arms keeps the arms comparable. The all-passes row is the "
        "intent-to-treat effect and is diluted by passes where nothing was triggered. "
        "Effect size is the within-curve effect divided by the residual standard deviation of the "
        "within-curve model; the unadjusted Cohen's d is in the JSON.",
        "",
        "Drivers are the independent units, because drivers respond differently. With fewer than about 20 "
        "drivers the driver-clustered intervals are still the right ones but are rough. Trip-clustered "
        "intervals treat each driver's response as fixed and are too narrow when drivers differ "
        "(docs/results/ws6-analysis-validation.json shows how much).",
        "",
        "## Randomization check (warned passes, pre-treatment quantities)",
        "",
        "| quantity | on | muted |",
        "|---|---|---|",
    ]
    for name, b in report["balance"].items():
        if name == "warning_trigger_rate":
            lines.append(f"| {name} | {_fmt(b['on'], 3)} | {_fmt(b['muted'], 3)} |")
        else:
            lines.append(f"| {name} (n {b['on_n']} / {b['muted_n']}) | {_fmt(b['on_mean'])} | {_fmt(b['muted_mean'])} |")
    if figures:
        lines += ["", "## Figures", ""] + [f"![{f}]({f})" for f in figures]
    return "\n".join(lines) + "\n"


def _plots(d, results, draws, out_dir):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        return []
    names = []
    values, mask, _ = outcomes(d)["entry_over_advisory_warned"]
    on, muted = d["muted"][mask] == 0, d["muted"][mask] == 1
    y = values[mask]
    fig, ax = plt.subplots(figsize=(5, 4))
    ax.boxplot([y[on], y[muted]], showfliers=False)
    ax.set_xticks([1, 2], ["warnings on", "muted"])
    rng = np.random.default_rng(0)
    for i, group in enumerate((y[on], y[muted]), start=1):
        ax.scatter(i + rng.uniform(-0.12, 0.12, len(group)), group, s=5, alpha=0.25, color="k")
    ax.axhline(0, color="gray", lw=0.8, ls="--")
    ax.set_ylabel("entry speed minus advisory (mph)")
    ax.set_title("Warned passes")
    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "fig_entry_by_condition.png"), dpi=130)
    plt.close(fig)
    names.append("fig_entry_by_condition.png")

    curve = d["curve"][mask]
    t = (~d["muted"][mask]).astype(float)
    pairs = []
    for c in np.unique(curve):
        m = curve == c
        if (t[m] == 1).any() and (t[m] == 0).any():
            pairs.append((y[m][t[m] == 0].mean(), y[m][t[m] == 1].mean()))
    if pairs:
        fig, ax = plt.subplots(figsize=(5, 4))
        for a, b in pairs:
            ax.plot([0, 1], [a, b], color="tab:blue", alpha=0.35, marker="o", ms=3)
        ax.set_xticks([0, 1], ["muted", "warnings on"])
        ax.set_ylabel("mean entry speed minus advisory (mph)")
        ax.set_title(f"Per-curve means ({len(pairs)} curves with both conditions)")
        fig.tight_layout()
        fig.savefig(os.path.join(out_dir, "fig_paired_curves.png"), dpi=130)
        plt.close(fig)
        names.append("fig_paired_curves.png")

    draw = draws.get("entry_over_advisory_warned")
    res = results.get("entry_over_advisory_warned", {})
    if draw is not None and len(draw):
        fig, ax = plt.subplots(figsize=(5, 4))
        ax.hist(draw, bins=40, color="tab:gray")
        ax.axvline(res["within_curve_effect"], color="tab:red", label="estimate")
        ax.axvline(0, color="k", lw=0.8, ls="--")
        ax.set_xlabel("within-curve effect (mph)")
        ax.set_title("Cluster bootstrap distribution")
        ax.legend()
        fig.tight_layout()
        fig.savefig(os.path.join(out_dir, "fig_bootstrap.png"), dpi=130)
        plt.close(fig)
        names.append("fig_bootstrap.png")
    return names


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("csv", nargs="+", help="one exported study CSV per driver")
    parser.add_argument("--out", required=True, help="output directory")
    parser.add_argument("--label", default="", help="banner for the report, for example SYNTHETIC DATA")
    parser.add_argument("--boot", type=int, default=2000)
    parser.add_argument("--perms", type=int, default=2000)
    parser.add_argument("--cluster", choices=["trip", "driver"], default="driver", help="bootstrap resampling unit")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--max-gps-accuracy", type=float, default=None, help="drop passes whose entry GPS accuracy (m) is worse")
    parser.add_argument("--no-plots", action="store_true")
    args = parser.parse_args(argv)
    report = run(args.csv, args.out, args.label, args.boot, args.perms, args.cluster, args.seed,
                 args.max_gps_accuracy, plots=not args.no_plots)
    print(json.dumps(report["summary"], indent=2))
    print(f"wrote {args.out}/study_report.md and study_results.json")


if __name__ == "__main__":
    sys.exit(main())
