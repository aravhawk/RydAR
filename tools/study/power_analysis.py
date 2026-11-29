#!/usr/bin/env python3
"""Simulation-based power for the pilot study, with a closed-form cross-check.

The variance components in synth_study.py are design ASSUMPTIONS, not measurements. Replace them with
estimates from the first real exports (analyze_study.py reports the residual spread) and re-run.

Primary outcome: entry speed minus advisory on passes where a warning was triggered, effect = on minus muted,
analysed with curve and driver fixed effects and driver-clustered CR1 t intervals (the population effect, so
drivers are the independent units). A simulated study "detects"
the effect when the 95% interval excludes zero on the correct side.

Usage:
    python3 tools/study/power_analysis.py --sims 200 --out docs/results/ws6-power.json
"""
import argparse
import json
import math
import os
import sys
import time

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import analyze_study as an  # noqa: E402
import synth_study as syn  # noqa: E402


def estimate(seed, tau, **params):
    drivers, _ = syn.simulate(seed, tau=tau, **params)
    rows = [dict(r, driver=i) for i, rs in enumerate(drivers) for r in rs]
    d = an.build(rows)
    values, mask, _ = an.outcomes(d)["entry_over_advisory_warned"]
    y, t = values[mask], (~d["muted"][mask]).astype(float)
    curve = an._codes(list(d["curve"][mask]))
    trip, driver = an._codes(list(d["trip"][mask])), an._codes(list(d["driver"][mask]))
    beta, tt, yy, informative = an.fe_fit(y, t, curve, driver)
    lo, hi, se, _ = an.cr1_interval(tt, yy, beta, driver, informative)
    return beta, lo, hi, se, tt, yy, trip, int(mask.sum())


def components(seed=7, **params):
    """Residual sd and intra-trip correlation of the within-curve model, from one large zero-effect draw."""
    beta, _, _, _, tt, yy, trip, n = estimate(seed, 0.0, drivers=40, trips=40, **params)
    resid = yy - beta * tt
    _, inverse = np.unique(trip, return_inverse=True)
    sizes = np.bincount(inverse).astype(float)
    means = np.bincount(inverse, resid) / sizes
    groups, m = len(sizes), n / len(sizes)
    msb = float((sizes * means ** 2).sum() / (groups - 1))
    msw = float(((resid - means[inverse]) ** 2).sum() / (n - groups))
    rho = max(0.0, (msb - msw) / (msb + (m - 1) * msw))
    return float(np.std(resid, ddof=1)), rho, m


def power_grid(sims, drivers_grid, trips_grid, taus, **params):
    cells = []
    for tau in taus:
        for drivers in drivers_grid:
            for trips in trips_grid:
                hits, widths = 0, []
                for i in range(sims):
                    beta, lo, hi, _, _, _, _, _ = estimate(5000 + i, tau, drivers=drivers, trips=trips, **params)
                    hits += hi < 0
                    widths.append(hi - lo)
                cells.append({
                    "tau_mph": tau, "drivers": drivers, "trips_per_driver": trips,
                    "warned_passes_expected": None, "power": hits / sims,
                    "mean_interval_width_mph": float(np.mean(widths)),
                })
    return cells


def closed_form_power(delta, sigma, rho, m, passes, drivers, sd_tau):
    """Normal-shift approximation. Var(effect) = 4 sigma^2 DEFF / N + sd_tau^2 / G, tested with t on G-1 df."""
    deff = 1 + (m - 1) * rho
    se = math.sqrt(4 * sigma ** 2 * deff / passes + sd_tau ** 2 / drivers)
    shift = delta / se - an.t_quantile(0.975, drivers - 1)
    return 0.5 * (1 + math.erf(shift / math.sqrt(2)))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sims", type=int, default=200)
    parser.add_argument("--out", default=None)
    args = parser.parse_args(argv)
    start = time.time()
    sigma, rho, m = components()
    cells = power_grid(args.sims, (5, 10, 20, 30), (10, 20), (1.0, 2.0, 3.0))
    trigger_rate = syn.simulate(1)[1]["warning_trigger_rate"]
    for cell in cells:
        cell["warned_passes_expected"] = round(cell["drivers"] * cell["trips_per_driver"] * syn.DEFAULTS["passes_per_trip"] * trigger_rate)
    for cell in cells:
        cell["closed_form_power"] = closed_form_power(
            cell["tau_mph"], sigma, rho, m, cell["warned_passes_expected"], cell["drivers"], syn.DEFAULTS["sd_tau"])
    report = {
        "synthetic": True,
        "assumptions": syn.DEFAULTS,
        "sims_per_cell": args.sims,
        "residual_sd_mph": sigma, "intra_trip_correlation": rho, "passes_per_trip_warned": m,
        "cells": cells,
        "seconds": round(time.time() - start, 1),
        "command": f"python3 tools/study/power_analysis.py --sims {args.sims}",
    }
    text = json.dumps(report, indent=2, sort_keys=True)
    if args.out:
        os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
        with open(args.out, "w") as handle:
            handle.write(text + "\n")
    print(text)


if __name__ == "__main__":
    sys.exit(main())
