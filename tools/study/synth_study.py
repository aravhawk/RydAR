#!/usr/bin/env python3
"""Synthetic study data with a known, injected effect. For validating the analysis only.

THIS IS NOT STUDY DATA. Every number it produces comes from the assumptions below, which are
design assumptions and not measurements. Use it to check that analyze_study.py recovers an
effect it was told about, and to plan sample size.

Model, per pass:
  over_w   = driver_offset + trip_effect + curve_effect + noise      speed over advisory at the warning point
  trigger  = over_w > 0                                              the app only warns when over the advisory
  entry_0  = advisory + over_w - decel_curve - 0.2*max(over_w, 0) + noise    muted
  entry_1  = entry_0 - tau_d * trigger                               warnings on: extra slowing, warned passes only
tau_d is the driver's own effect: tau plus a normal draw with sd sd_tau, so drivers respond differently.
The truth file reports tau (the population effect, which is what an interval should cover) and the average of
the drawn drivers' effects (the sample effect). Conditions are assigned with the app's own blocks-of-two SplitMix64 rule.

Usage:
    python3 tools/study/synth_study.py --out DIR --tau 3 --drivers 12 --trips 24 --seed 1
Writes DIR/driver_XX.csv (app export format) and DIR/truth.json.
"""
import argparse
import json
import os
import sys
import uuid

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from assignment import M64, assign_randomized, splitmix64  # noqa: E402
from analyze_study import COLUMNS  # noqa: E402

DEFAULTS = {
    "tau": 3.0, "drivers": 12, "trips": 24, "passes_per_trip": 6, "curves": 60,
    "sd_driver": 4.0, "sd_trip": 1.5, "sd_curve": 3.0, "sd_noise": 3.0, "mean_over": 5.0,
    "sd_tau": 1.5,
}


def simulate(seed=1, **overrides):
    """Returns (list of per-driver row lists in export column order, truth dict)."""
    p = {**DEFAULTS, **overrides}
    rng = np.random.default_rng(seed)
    advisory = rng.integers(15, 46, p["curves"])
    radius = rng.uniform(60, 400, p["curves"])
    curve_effect = rng.normal(0, p["sd_curve"], p["curves"])
    decel = rng.normal(4.0, 1.0, p["curves"])
    drivers, effects_all, triggers, driver_taus = [], [], [], []
    for d in range(p["drivers"]):
        offset = rng.normal(p["mean_over"], p["sd_driver"])
        tau_d = p["tau"] + rng.normal(0, p["sd_tau"])
        driver_taus.append(tau_d)
        prior, rows = [], []
        for _ in range(p["trips"]):
            trip_seed = int(rng.integers(0, 2 ** 63)) * 2 + int(rng.integers(0, 2))
            condition = assign_randomized(prior, trip_seed)
            prior.append(condition)
            trip_id = str(uuid.UUID(int=int(rng.integers(0, 2 ** 62)) << 64 | int(rng.integers(0, 2 ** 62))))
            trip_effect = rng.normal(0, p["sd_trip"])
            for c in rng.choice(p["curves"], p["passes_per_trip"], replace=False):
                over_w = offset + trip_effect + curve_effect[c] + rng.normal(0, p["sd_noise"])
                trigger = over_w > 0
                noise_e = rng.normal(0, p["sd_noise"])
                entry_muted = advisory[c] + over_w - decel[c] - 0.2 * max(over_w, 0) + noise_e
                effect = -tau_d * trigger
                entry = entry_muted + (effect if condition == "on" else 0.0)
                min_speed = entry - 3.0 + rng.normal(0, 1.0)
                effects_all.append(effect)
                triggers.append(bool(trigger))
                rows.append({
                    "pass_id": str(uuid.UUID(int=int(rng.integers(0, 2 ** 62)) << 64 | int(rng.integers(0, 2 ** 62)))),
                    "trip_id": trip_id, "curve_id": f"curve-{c:03d}", "condition": condition,
                    "assignment_method": "randomized", "assignment_seed": trip_seed, "driver_mode": "adult",
                    "hour_utc": "2027-01-01T12:00:00Z", "warning_triggered": int(trigger),
                    "entry_speed_mph": round(max(entry, 1.0), 2), "min_speed_mph": round(max(min_speed, 1.0), 2),
                    "warning_speed_mph": round(advisory[c] + over_w, 2) if trigger else "",
                    "warning_distance_m": round(float(rng.uniform(80, 180)), 1) if trigger else "",
                    "warning_gps_accuracy_m": 5.0 if trigger else "", "entry_gps_accuracy_m": 5.0,
                    "advisory_mph": int(advisory[c]), "radius_ft": round(float(radius[c])), "surface": "paved",
                })
        drivers.append(rows)
    truth = {
        "synthetic": True, "parameters": {**p, "seed": seed},
        "oracle_effect_entry_over_advisory_warned": -p["tau"],
        "oracle_effect_warning_to_entry_reduction": p["tau"],
        "oracle_effect_entry_over_advisory_all": -p["tau"] * float(np.mean(triggers)),
        "sample_mean_driver_tau": float(np.mean(driver_taus)),
        "warning_trigger_rate": float(np.mean(triggers)),
    }
    return drivers, truth


def write(drivers, truth, out_dir):
    import csv
    os.makedirs(out_dir, exist_ok=True)
    paths = []
    for i, rows in enumerate(drivers):
        path = os.path.join(out_dir, f"driver_{i:02d}.csv")
        with open(path, "w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=COLUMNS, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
        paths.append(path)
    with open(os.path.join(out_dir, "truth.json"), "w") as handle:
        json.dump(truth, handle, indent=2, sort_keys=True)
    return paths


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True)
    parser.add_argument("--seed", type=int, default=1)
    for key, value in DEFAULTS.items():
        parser.add_argument(f"--{key.replace('_', '-')}", type=type(value), default=value)
    args = parser.parse_args(argv)
    overrides = {k: getattr(args, k) for k in DEFAULTS}
    drivers, truth = simulate(args.seed, **overrides)
    paths = write(drivers, truth, args.out)
    print(f"wrote {len(paths)} synthetic driver files and truth.json to {args.out}")


if __name__ == "__main__":
    sys.exit(main())
