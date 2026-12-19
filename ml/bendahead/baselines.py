"""Fixed-geometry rules, tuned on train cities only.

Each rule scores a bend from single-curve summaries (radius, turn angle, length).
None of them sees the order of the geometry. The best rule on the train cities
is frozen and becomes the baseline, and the fallback ranking if the model loses.
"""

from __future__ import annotations

import math

from .geometry import physics_advisory_mps
from .metrics import bend_table, catch_at, mae

WEIGHTS = (0.25, 0.5, 1.0, 2.0)


def _s(r):
    return r["features"]["scalars"]


def rule_family():
    rules = {
        "min_radius": lambda r: -math.log(_s(r)["min_radius_m"]),
        "physics_advisory": lambda r: -physics_advisory_mps(_s(r)["min_radius_m"]),
        "deflection": lambda r: math.log(_s(r)["deflection_deg"]),
        "mean_radius": lambda r: -math.log(_s(r)["mean_radius_m"]),
        "turn_per_length": lambda r: _s(r)["deflection_deg"] / max(1.0, _s(r)["length_m"]),
    }
    for w in WEIGHTS:
        rules[f"radius_plus_deflection_w{w}"] = (lambda w: lambda r: -math.log(_s(r)["min_radius_m"]) + w * math.log(_s(r)["deflection_deg"]))(w)
        rules[f"radius_plus_length_w{w}"] = (lambda w: lambda r: -math.log(_s(r)["min_radius_m"]) + w * math.log(max(1.0, _s(r)["length_m"])))(w)
    return rules


def tune_whether(rows, frac):
    """Pick the rule with the highest catch@frac on these (train-city) rows."""
    scores = {}
    for name, fn in rule_family().items():
        scores[name] = catch_at(bend_table(rows, fn), frac)
    best = max(sorted(scores), key=lambda k: scores[k])
    return best, scores


def where_rules():
    rules = {}
    for v in range(6, 21):
        for a10 in range(5, 31, 5):
            a = a10 / 10
            rules[f"physics_vref{v}_a{a}"] = (lambda v, a: lambda r: min(60.0, max(0.0, (v * v - physics_advisory_mps(_s(r)["min_radius_m"]) ** 2) / (2 * a))))(v, a)
    return rules


def tune_where(rows):
    """Best of a constant (train median) and a physics braking distance, by train MAE."""
    pos = [r for r in rows if r["label"]["onset_m"] is not None]
    if not pos:
        return {"name": "constant", "value": 0.0}, {}
    onsets = sorted(r["label"]["onset_m"] for r in pos)
    med = onsets[len(onsets) // 2]
    truth = [r["label"]["onset_m"] for r in pos]
    results = {"constant": mae(truth, [med] * len(pos))}
    for name, fn in where_rules().items():
        results[name] = mae(truth, [fn(r) for r in pos])
    best = min(sorted(results), key=lambda k: results[k])
    spec = {"name": "constant", "value": med} if best == "constant" else {"name": best}
    return spec, results


def where_predictor(spec):
    if spec["name"] == "constant":
        return lambda r, v=spec["value"]: v
    return where_rules()[spec["name"]]
