"""Failure analysis on the sealed predictions: where the model is wrong, and in which slices.

    python -m bendahead.failures --pred ml/runs/bendahead/sealed/predictions.jsonl.gz \
        --out ml/runs/bendahead/sealed/failures.md

The slices use `meta` fields that the model never sees (stops, lead vehicles,
intersections, guessed junctions, approach speed). A slice where misses are
over-represented is a lead for the "why", to be confirmed by looking at the
listed scenarios in the AV2 map, not a proven cause.
"""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

from .metrics import _tiebreak, auroc, bend_table, mae
from .split import read_jsonl

SLICES = {
    "apex in intersection": lambda r: r["meta"]["in_intersection"],
    "not in intersection": lambda r: not r["meta"]["in_intersection"],
    "came to a stop (<0.5 m/s)": lambda r: r["meta"]["stopped"],
    "lead vehicle >50% of approach": lambda r: r["meta"]["lead_frac"] > 0.5,
    "no lead vehicle": lambda r: r["meta"]["lead_frac"] == 0,
    "reversal (S-bend) after": lambda r: r["meta"]["reversal_after"],
    "junction guessed in path": lambda r: r["meta"]["forks_guessed"] > 0,
    "road known <40 m after entry": lambda r: r["meta"]["road_after_m"] < 40,
    "road known <80 m before entry": lambda r: r["meta"]["road_before_m"] < 80,
    "min radius <20 m": lambda r: r["features"]["scalars"]["min_radius_m"] < 20,
    "min radius 20-50 m": lambda r: 20 <= r["features"]["scalars"]["min_radius_m"] < 50,
    "min radius 50-100 m": lambda r: r["features"]["scalars"]["min_radius_m"] >= 50,
    "turn <45 deg": lambda r: r["features"]["scalars"]["deflection_deg"] < 45,
    "turn 45-90 deg": lambda r: 45 <= r["features"]["scalars"]["deflection_deg"] < 90,
    "turn >=90 deg": lambda r: r["features"]["scalars"]["deflection_deg"] >= 90,
    "approach speed <5 m/s": lambda r: r["meta"]["v_start_mps"] < 5,
    "approach speed 5-10 m/s": lambda r: 5 <= r["meta"]["v_start_mps"] < 10,
    "approach speed >=10 m/s": lambda r: r["meta"]["v_start_mps"] >= 10,
}


def top_bends(table, frac):
    keys = sorted(table, key=lambda k: (-table[k][0], _tiebreak(k)))
    return set(keys[: math.ceil(frac * len(keys))])


def analyze(rows, frac=0.10, n_examples=15):
    tables = {k: bend_table(rows, lambda r, k=k: r["scores"][k]) for k in ("order", "fixed", "order_free")}
    top = {k: top_bends(t, frac) for k, t in tables.items()}
    pos = [r for r in rows if r["label"]["slowdown"]]
    groups = {
        "caught by model only": [r for r in pos if r["bend_key"] in top["order"] and r["bend_key"] not in top["fixed"]],
        "caught by fixed rule only": [r for r in pos if r["bend_key"] in top["fixed"] and r["bend_key"] not in top["order"]],
        "missed by both": [r for r in pos if r["bend_key"] not in top["order"] and r["bend_key"] not in top["fixed"]],
    }
    false_alarm_bends = [k for k in top["order"] if tables["order"][k][1] == 0]
    model_misses = [r for r in pos if r["bend_key"] not in top["order"]]
    slices = []
    for name, fn in SLICES.items():
        sub = [r for r in rows if fn(r)]
        if not sub:
            continue
        lab = [r["label"]["slowdown"] for r in sub]
        share_pos = sum(1 for r in pos if fn(r)) / max(1, len(pos))
        share_miss = sum(1 for r in model_misses if fn(r)) / max(1, len(model_misses))
        slices.append({
            "slice": name, "passes": len(sub), "slowdown_rate": sum(lab) / len(sub),
            "auroc": {k: auroc(lab, [r["scores"][k] for r in sub]) for k in ("order", "fixed", "order_free")},
            "where_mae_m": {k: mae([r["label"]["onset_m"] for r in sub], [r["scores"][f"{k}_where_m"] for r in sub])
                            for k in ("order", "fixed", "order_free")},
            "share_of_slowdowns": share_pos, "share_of_model_misses": share_miss,
            "miss_lift": share_miss / share_pos if share_pos else float("nan"),
        })

    def brief(r):
        return {"example_id": r["example_id"], "bend_key": r["bend_key"], "model": round(r["scores"]["order"], 4),
                "fixed": round(r["scores"]["fixed"], 3), "drop_mps": r["label"]["drop_mps"],
                "min_radius_m": r["features"]["scalars"]["min_radius_m"], "deflection_deg": r["features"]["scalars"]["deflection_deg"],
                **{k: r["meta"][k] for k in ("in_intersection", "stopped", "lead_frac", "reversal_after", "forks_guessed", "v_start_mps")}}

    neg = [r for r in rows if not r["label"]["slowdown"]]
    return {
        "groups": {k: len(v) for k, v in groups.items()},
        "slowdown_passes": len(pos),
        "model_false_alarm_bends": len(false_alarm_bends),
        "model_top_bends": len(top["order"]),
        "slices": slices,
        "worst_missed": [brief(r) for r in sorted(pos, key=lambda r: r["scores"]["order"])[:n_examples]],
        "worst_false_alarms": [brief(r) for r in sorted(neg, key=lambda r: -r["scores"]["order"])[:n_examples]],
        "fixed_only_catches": [brief(r) for r in sorted(groups["caught by fixed rule only"], key=lambda r: r["scores"]["order"])[:n_examples]],
    }


def _f(x, nd=3):
    return "n/a" if x is None or (isinstance(x, float) and math.isnan(x)) else f"{x:.{nd}f}"


def to_markdown(a, title):
    L = [f"# {title}", "", f"Slowdown passes: {a['slowdown_passes']}. "
         f"Model top-10% bends with no observed slowdown: {a['model_false_alarm_bends']} of {a['model_top_bends']}.", ""]
    L += ["| Slowdown passes | Count |", "|---|---:|"] + [f"| {k} | {v} |" for k, v in a["groups"].items()] + [""]
    L += ["## Slices (meta fields the model never sees)", "",
          "Miss lift = share of model misses in the slice / share of all slowdowns in the slice. Above 1 means the model misses this slice more than its size predicts.", "",
          "| Slice | Passes | Slowdown rate | AUROC model | AUROC fixed | AUROC ablation | Where MAE model (m) | Where MAE fixed (m) | Miss lift |",
          "|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for s in a["slices"]:
        L.append(f"| {s['slice']} | {s['passes']} | {_f(s['slowdown_rate'])} | {_f(s['auroc']['order'])} | {_f(s['auroc']['fixed'])} | "
                 f"{_f(s['auroc']['order_free'])} | {_f(s['where_mae_m']['order'], 1)} | {_f(s['where_mae_m']['fixed'], 1)} | {_f(s['miss_lift'], 2)} |")
    for key, label in (("worst_missed", "Slowdowns the model ranked lowest"), ("worst_false_alarms", "Non-slowdowns the model ranked highest"),
                       ("fixed_only_catches", "Slowdowns the fixed rule caught and the model did not")):
        L += ["", f"## {label}", "", "```json"] + [json.dumps(r) for r in a[key]] + ["```"]
    L.append("")
    return "\n".join(L)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--pred", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args(argv)
    rows = list(read_jsonl(a.pred))
    parts = [to_markdown(analyze(rows), "BendAhead failure analysis: both sealed cities")]
    result = {"pooled": analyze(rows)}
    for city in sorted({r["city"] for r in rows}):
        sub = [r for r in rows if r["city"] == city]
        result[city] = analyze(sub)
        parts.append(to_markdown(result[city], f"Failure analysis: {city}"))
    a.out.write_text("\n".join(parts))
    a.out.with_suffix(".json").write_text(json.dumps(result, indent=2) + "\n")
    print(parts[0])


if __name__ == "__main__":
    main()
