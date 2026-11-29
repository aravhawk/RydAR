#!/usr/bin/env python3
"""Choose the fit_guarded thresholds on a tuning split that is separate from the reported sweep.

    python3 tools/tests/guard_tuning.py            # about 3-5 minutes, writes docs/results/ws2-guard-tuning.json

The tuning split (sensitivity_eval.TUNE) uses different radii, deflections, vertex spacings and noise levels than the
reported grid (sensitivity_eval.FULL) and a different seed namespace, so the reported numbers are not tuned on.
Objective: mean absolute error of the spoken speed (mph, paved, app formula) over all detected tuning trials;
ties go to the setting that moves speeds less from the shipped rmin. max_radius_m is fixed at 600 ft (the builder's own
detection limit), not tuned.
"""
from __future__ import annotations

import itertools
import json
import sys
import time
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

import radius_fit as rf  # noqa: E402
import sensitivity_eval as se  # noqa: E402

OUT = HERE.parent.parent / "docs" / "results" / "ws2-guard-tuning.json"
GRID = dict(ratio_lo=[0.6, 0.8, 1.0], ratio_hi=[1.2, 1.5, 2.0, 3.0], max_rms_m=[1.0, 2.0, 3.0, 5.0, 1e9],
            min_sweep_deg=[0.0, 10.0, 20.0, 30.0], min_points=[4, 6, 8], min_rmin_m=[0.0, 25.0, 40.0, 50.0, 60.0])


def spoken(r_m):
    return np.array([rf.advisory_speed_mph(x / rf.FT, "paved") for x in r_m])


def main():
    t0 = time.time()
    recs = [r for r in se.sweep(se.TUNE, seed_tag="tune") if r["rmin"] is not None and r["lal"] is not None and r["lal_diag"] is not None]
    R = np.array([r["R"] for r in recs], float)
    rmin = np.array([r["rmin"] for r in recs])
    fit = np.array([r["lal"] for r in recs])
    d = [r["lal_diag"] for r in recs]
    rms = np.array([x["rms"] for x in d]); n = np.array([x["n"] for x in d]); sw = np.array([x["sweep"] for x in d]); bad = np.array([x["bad"] for x in d])
    v_true, v_rmin, v_fit = spoken(R), spoken(rmin), spoken(fit)
    cache = {}

    def speeds(r):
        return np.array([cache.setdefault(round(float(x), 3), rf.advisory_speed_mph(x / rf.FT, "paved")) for x in r])

    best = None
    for combo in itertools.product(*GRID.values()):
        p = rf.GuardParams(**dict(zip(GRID, combo)))
        out = np.array([rf.guard_radius(fit[i], rmin[i], rms[i], n[i], sw[i], bad[i], p)[0] for i in range(len(recs))])
        v = speeds(out)
        score = (float(np.mean(np.abs(v - v_true))), float(np.mean(np.abs(v - v_rmin))))
        if best is None or score < best[0]:
            best = (score, p)
    p = best[1]
    out = np.array([rf.guard_radius(fit[i], rmin[i], rms[i], n[i], sw[i], bad[i], p)[0] for i in range(len(recs))])
    v = speeds(out)
    res = dict(split="tune", trials=len(recs), grid=se.TUNE, search_space=GRID, chosen=dict(best[1].__dict__),
               tune_split_speed_mae_mph=dict(rmin=float(np.mean(np.abs(v_rmin - v_true))), fit=float(np.mean(np.abs(v_fit - v_true))),
                                            fit_guarded=best[0][0]),
               tune_split_speed_bias_mph=dict(rmin=float(np.mean(v_rmin - v_true)), fit=float(np.mean(v_fit - v_true)), fit_guarded=float(np.mean(v - v_true))),
               seconds=round(time.time() - t0), command="python3 tools/tests/guard_tuning.py",
               in_code_defaults_match=dict(rf.GUARD_TUNED.__dict__) == dict(p.__dict__))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(res, indent=1, sort_keys=True))
    print(json.dumps(res, indent=1))


if __name__ == "__main__":
    main()
