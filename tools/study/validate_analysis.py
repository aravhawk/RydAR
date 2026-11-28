#!/usr/bin/env python3
"""Checks the analysis against synthetic data with a known effect. Not a study result.

Draws many synthetic datasets (synth_study.py), runs analyze_study.py's estimators on each, and
reports bias, 95% interval coverage of the injected effect, and the rejection rate at zero effect.

Usage:
    python3 tools/study/validate_analysis.py --sims 200 --boot 300 --out docs/results/ws6-analysis-validation.json
"""
import argparse
import json
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import analyze_study as an  # noqa: E402
import synth_study as syn  # noqa: E402

OUTCOMES = {
    "entry_over_advisory_warned": "oracle_effect_entry_over_advisory_warned",
    "entry_over_advisory_all": "oracle_effect_entry_over_advisory_all",
    "warning_to_entry_reduction": "oracle_effect_warning_to_entry_reduction",
}
METHODS = {
    "within_curve_cr1_trip": "cr1 trip-clustered t interval",
    "within_curve_cr1_driver": "cr1 driver-clustered t interval",
    "within_curve_bootstrap": "driver-cluster bootstrap percentile interval",
}


def one(seed, tau, boot, **params):
    drivers, truth = syn.simulate(seed, tau=tau, **params)
    rows = [dict(r, driver=i) for i, rs in enumerate(drivers) for r in rs]
    d = an.build(rows)
    found = {}
    for name, (values, mask, _) in an.outcomes(d).items():
        if name in OUTCOMES:
            found[name] = (an.analyze_outcome(d, values, mask, boot, 0, "driver", seed), truth[OUTCOMES[name]])
    return found


def validate(sims, boot, taus=(0.0, 3.0), seed0=1000, **params):
    report = {"sims": sims, "bootstrap_draws": boot, "synthetic": True, "parameters": {**syn.DEFAULTS, **params}, "by_tau": {}}
    for tau in taus:
        stats = {}
        for i in range(sims):
            for name, (res, truth) in one(seed0 + i, tau, boot, **params).items():
                s = stats.setdefault(name, {"err": [], "cover": {m: [] for m in METHODS}, "reject": {m: [] for m in METHODS}, "width": {m: [] for m in METHODS}})
                s["err"].append(res["within_curve_effect"] - truth)
                for m in METHODS:
                    block = res[m]
                    s["cover"][m].append(block["lo"] <= truth <= block["hi"])
                    s["reject"][m].append(not (block["lo"] <= 0 <= block["hi"]))
                    s["width"][m].append(block["hi"] - block["lo"])
        report["by_tau"][str(tau)] = {
            name: {
                "bias_mph": float(np.mean(s["err"])), "rmse_mph": float(np.sqrt(np.mean(np.square(s["err"])))),
                "coverage_95": {m: float(np.mean(s["cover"][m])) for m in METHODS},
                "rejects_zero": {m: float(np.mean(s["reject"][m])) for m in METHODS},
                "mean_interval_width_mph": {m: float(np.mean(s["width"][m])) for m in METHODS},
            } for name, s in stats.items()
        }
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sims", type=int, default=200)
    parser.add_argument("--boot", type=int, default=300)
    parser.add_argument("--out", default=None)
    args = parser.parse_args(argv)
    start = time.time()
    report = validate(args.sims, args.boot)
    report["seconds"] = round(time.time() - start, 1)
    report["command"] = f"python3 tools/study/validate_analysis.py --sims {args.sims} --boot {args.boot}"
    text = json.dumps(report, indent=2, sort_keys=True)
    if args.out:
        os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
        with open(args.out, "w") as handle:
            handle.write(text + "\n")
    print(text)


if __name__ == "__main__":
    sys.exit(main())
