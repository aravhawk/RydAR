"""The one sealed evaluation: Pittsburgh and Washington, D.C.

    python -m bendahead.evaluate --examples ml/data/bendahead/examples \
        --run ml/runs/bendahead --out ml/runs/bendahead/sealed --unseal

Reads only what `train.py` froze. Records each unsealing in `seal_log.jsonl`.
A second unsealing with a different frozen run is refused unless
`--reuse-seal`, and then every table says the seal was reused, because those
numbers are no longer clean held-out results.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import time
from pathlib import Path

from . import baselines, split
from .metrics import auroc, average_precision, bend_table, bootstrap_catch_diff, bootstrap_mae_diff, brier, catch_at, mae
from .model import BendNet, predict_many
from .train import VARIANTS

HERE = Path(__file__).resolve().parent
SEAL_LOG = HERE / "seal_log.jsonl"
TARGET_PP = 10.0


def load_frozen(run: Path):
    run = Path(run)
    body = (run / "frozen.json").read_text()
    frozen = json.loads(body)
    nets = {}
    for name, v in frozen["variants"].items():
        nets[name] = []
        for f in v["models"]:
            net = BendNet.from_dict(json.loads((run / f["path"]).read_text()))
            if net.sha256() != f["sha256"]:
                raise RuntimeError(f"{f['path']} does not match frozen.json")
            nets[name].append(net)
    return frozen, nets, hashlib.sha256(body.rstrip("\n").encode()).hexdigest()


def check_seal(frozen_sha, seal_log: Path, reuse: bool):
    prior = []
    if seal_log.exists():
        prior = [json.loads(line) for line in seal_log.read_text().splitlines() if line.strip()]
    other = [p for p in prior if p["frozen_sha256"] != frozen_sha]
    if other and not reuse:
        raise SystemExit(
            f"the sealed cities were already opened for a different frozen run ({other[0]['frozen_sha256'][:12]}). "
            "Numbers from a second model are not clean held-out results. Pass --reuse-seal to run anyway; "
            "the report will say so.")
    return bool(other)


def score_rows(rows, frozen, nets):
    rule = baselines.rule_family()[frozen["fixed_rule"]["name"]]
    where_fixed = baselines.where_predictor(frozen["where_rule"]["spec"])
    preds = {}
    for name, featurize in VARIANTS.items():
        X = [featurize(r) for r in rows]
        preds[name] = [predict_many(n, X) for n in nets[name]]
    out = []
    for i, r in enumerate(rows):
        s = {"fixed": rule(r), "fixed_where_m": where_fixed(r)}
        for name, per_seed in preds.items():
            ps = [p[0][i] for p in per_seed]
            s[name] = sum(ps) / len(ps)
            s[f"{name}_where_m"] = sum(p[1][i] for p in per_seed) / len(per_seed)
            s[f"{name}_seeds"] = ps
        out.append({**r, "scores": s})
    return out


def city_report(rows, frac, seed, draws):
    labels = [r["label"]["slowdown"] for r in rows]
    tables = {k: bend_table(rows, lambda r, k=k: r["scores"][k]) for k in ("order", "order_free", "fixed")}
    catch = {k: catch_at(t, frac) for k, t in tables.items()}
    n_seeds = len(rows[0]["scores"]["order_seeds"]) if rows else 0
    per_seed = {
        name: [catch_at(bend_table(rows, lambda r, i=i, name=name: r["scores"][f"{name}_seeds"][i]), frac) for i in range(n_seeds)]
        for name in ("order", "order_free")
    }
    onset = [r["label"]["onset_m"] for r in rows]
    where = {k: mae(onset, [r["scores"][f"{k}_where_m"] for r in rows]) for k in ("order", "order_free", "fixed")}
    pw = lambda k: (lambda r: r["scores"][f"{k}_where_m"])
    return {
        "bends": len(tables["fixed"]),
        "passes": len(rows),
        "slowdown_passes": sum(labels),
        "slowdown_rate": sum(labels) / len(rows) if rows else float("nan"),
        "catch_at_top": {k: 100 * v for k, v in catch.items()},
        "catch_per_seed": {k: [100 * x for x in v] for k, v in per_seed.items()},
        "catch_diff_ci_pp": {
            "model_minus_fixed": [100 * x for x in bootstrap_catch_diff(tables["order"], tables["fixed"], frac, seed, draws)],
            "model_minus_ablation": [100 * x for x in bootstrap_catch_diff(tables["order"], tables["order_free"], frac, seed, draws)],
        },
        "auroc": {k: auroc(labels, [r["scores"][k] for r in rows]) for k in ("order", "order_free", "fixed")},
        "average_precision": {k: average_precision(labels, [r["scores"][k] for r in rows]) for k in ("order", "order_free", "fixed")},
        "brier": {k: brier(labels, [r["scores"][k] for r in rows]) for k in ("order", "order_free")},
        "where_mae_m": where,
        "where_diff_ci_m": {
            "model_minus_fixed": list(bootstrap_mae_diff(rows, pw("order"), pw("fixed"), seed, draws)),
            "model_minus_ablation": list(bootstrap_mae_diff(rows, pw("order"), pw("order_free"), seed, draws)),
        },
    }


def _f(x, nd=1):
    return "n/a" if x is None or (isinstance(x, float) and math.isnan(x)) else f"{x:.{nd}f}"


def verdict(pooled):
    c = pooled["catch_at_top"]
    gain = c["order"] - c["fixed"]
    lo_f, hi_f = pooled["catch_diff_ci_pp"]["model_minus_fixed"]
    lo_a, hi_a = pooled["catch_diff_ci_pp"]["model_minus_ablation"]
    lines = [
        f"Reviewing the top 10% of sealed-city bends by model rank catches {_f(c['order'])}% of observed slowdowns, "
        f"versus {_f(c['fixed'])}% for the best fixed rule ({gain:+.1f} percentage points, 95% bootstrap interval "
        f"{lo_f:+.1f} to {hi_f:+.1f}). The target was +{TARGET_PP:.0f} points; it was {'met' if gain >= TARGET_PP else 'not met'}.",
    ]
    if lo_f > 0:
        lines.append("The model beats the fixed rule on the sealed cities.")
    elif hi_f < 0:
        lines.append("The model loses to the fixed rule. Ship the fixed ranking fallback (FALLBACK_SPEC.md) and not the model.")
    else:
        lines.append("The model does not separate from the fixed rule (interval includes 0). Ship the fixed ranking fallback (FALLBACK_SPEC.md).")
    if lo_a > 0:
        lines.append(f"Order matters: the same model without order catches {_f(c['order_free'])}% "
                     f"(model minus ablation {lo_a:+.1f} to {hi_a:+.1f} points).")
    else:
        lines.append(f"Order did not help on the sealed cities: the order-free ablation catches {_f(c['order_free'])}% "
                     f"(model minus ablation {lo_a:+.1f} to {hi_a:+.1f} points). The Slowdown Horizon thesis is not supported by this test.")
    return lines


def to_markdown(report):
    L = ["# BendAhead sealed evaluation", ""]
    if report["seal_reused"]:
        L += ["**SEAL REUSED: the sealed cities were opened before for a different frozen run. These are not clean held-out numbers.**", ""]
    if report["quick"]:
        L += ["**Quick training run (smoke settings). Not a result.**", ""]
    L += [f"Frozen run `{report['frozen_sha256'][:12]}`, fixed rule `{report['fixed_rule']}`, where rule `{report['where_rule']}`.", ""]
    L += report["verdict"] + [""]
    L += ["## Whether: catch of observed slowdowns at the top 10% of bends", "",
          "| City | Bends | Passes | Slowdown passes | Model | Fixed rule | Ablation (no order) | Model - fixed, 95% CI (pp) | Model - ablation, 95% CI (pp) |",
          "|---|---:|---:|---:|---:|---:|---:|---|---|"]
    for city, r in report["cities"].items():
        c, d = r["catch_at_top"], r["catch_diff_ci_pp"]
        L.append(f"| {city} | {r['bends']} | {r['passes']} | {r['slowdown_passes']} | {_f(c['order'])}% | {_f(c['fixed'])}% | {_f(c['order_free'])}% | "
                 f"{d['model_minus_fixed'][0]:+.1f} to {d['model_minus_fixed'][1]:+.1f} | {d['model_minus_ablation'][0]:+.1f} to {d['model_minus_ablation'][1]:+.1f} |")
    L += ["", "## Whether: pass-level ranking", "",
          "| City | AUROC model | AUROC fixed | AUROC ablation | AP model | AP fixed | AP ablation | Brier model | Brier ablation |",
          "|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for city, r in report["cities"].items():
        a, p, b = r["auroc"], r["average_precision"], r["brier"]
        L.append(f"| {city} | {_f(a['order'], 3)} | {_f(a['fixed'], 3)} | {_f(a['order_free'], 3)} | {_f(p['order'], 3)} | {_f(p['fixed'], 3)} | "
                 f"{_f(p['order_free'], 3)} | {_f(b['order'], 3)} | {_f(b['order_free'], 3)} |")
    L += ["", "## Where: onset distance error on slowdown passes (meters before entry, lower is better)", "",
          "| City | MAE model | MAE fixed | MAE ablation | Model - fixed, 95% CI | Model - ablation, 95% CI |", "|---|---:|---:|---:|---|---|"]
    for city, r in report["cities"].items():
        w, d = r["where_mae_m"], r["where_diff_ci_m"]
        L.append(f"| {city} | {_f(w['order'])} | {_f(w['fixed'])} | {_f(w['order_free'])} | "
                 f"{_f(d['model_minus_fixed'][0])} to {_f(d['model_minus_fixed'][1])} | {_f(d['model_minus_ablation'][0])} to {_f(d['model_minus_ablation'][1])} |")
    L += ["", "## Per-seed catch (model, ablation)", ""]
    for city, r in report["cities"].items():
        L.append(f"- {city}: model {', '.join(_f(x) for x in r['catch_per_seed']['order'])}; "
                 f"ablation {', '.join(_f(x) for x in r['catch_per_seed']['order_free'])}")
    L += ["", "The model ranks bends only. It does not set an advisory speed and does not suppress, delay, or silence a warning.", ""]
    return "\n".join(L)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--examples", type=Path, required=True)
    ap.add_argument("--run", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--unseal", action="store_true", help="required: confirms this is the final evaluation")
    ap.add_argument("--reuse-seal", action="store_true")
    ap.add_argument("--lock-path", type=Path, default=None)
    ap.add_argument("--seal-log", type=Path, default=SEAL_LOG)
    a = ap.parse_args(argv)
    if not a.unseal:
        raise SystemExit("refusing to read sealed cities without --unseal")
    run(a.examples, a.run, a.out, a.lock_path, a.seal_log, a.reuse_seal)


def run(examples, run_dir, out, lock_path=None, seal_log=SEAL_LOG, reuse_seal=False):
    out = Path(out)
    lock = split.verify_lock(examples, lock_path)
    frozen, nets, frozen_sha = load_frozen(run_dir)
    if frozen["manifest_sha256"] != lock["manifest_sha256"]:
        raise SystemExit("frozen run was trained on a different split manifest")
    reused = check_seal(frozen_sha, Path(seal_log), reuse_seal)
    m = split.manifest()
    frac, seed, draws = m["headline"]["review_fraction"], m["seeds"]["bootstrap"], m["seeds"]["bootstrap_draws"]
    Path(seal_log).parent.mkdir(parents=True, exist_ok=True)
    with open(seal_log, "a") as f:
        f.write(json.dumps({"frozen_sha256": frozen_sha, "opened_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                            "reused": reused}) + "\n")
    scored, cities = [], {}
    for city in m["sealed_cities"]:
        rows = score_rows(split.load_sealed(examples, city, unseal=True), frozen, nets)
        scored.extend(rows)
        if rows:
            cities[city] = city_report(rows, frac, seed, draws)
    pooled = city_report(scored, frac, seed, draws)
    cities["pooled (both sealed cities)"] = pooled
    report = {
        "frozen_sha256": frozen_sha, "seal_reused": reused, "quick": frozen.get("quick", False),
        "fixed_rule": frozen["fixed_rule"]["name"], "where_rule": frozen["where_rule"]["spec"]["name"],
        "cities": cities, "verdict": verdict(pooled),
    }
    out.mkdir(parents=True, exist_ok=True)
    (out / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    (out / "results.md").write_text(to_markdown(report))
    split.write_jsonl(out / "predictions.jsonl.gz", scored)
    print(to_markdown(report))
    return report


if __name__ == "__main__":
    main()
