"""Train BendNet and its order-free ablation, and tune the fixed rules. Train cities only.

    python -m bendahead.train --examples ml/data/bendahead/examples --out ml/runs/bendahead

Writes `frozen.json` (everything the sealed evaluation will use, with hashes) and
one weights file per variant and seed. Sealed cities are never opened here.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import time
from pathlib import Path

from . import baselines, split
from .metrics import average_precision, bend_table, catch_at, mae
from .model import BendNet

VARIANTS = {
    "order": lambda r: r["features"]["profile"],
    "order_free": lambda r: r["features"]["profile_order_free"],
}
GRID = [{"hidden": h, "l2": l2} for h in (8, 16) for l2 in (1e-4, 1e-3)]
FIXED = {"epochs": 40, "lr": 3e-3, "where_weight": 0.5, "batch": 64, "patience": 6}


def _data(rows, featurize):
    return [(featurize(r), r["label"]["slowdown"], r["label"]["onset_m"]) for r in rows]


def _val_scores(net, rows, featurize, frac):
    preds = [net.predict(featurize(r)) for r in rows]
    p = {r["example_id"]: pr[0] for r, pr in zip(rows, preds)}
    labels = [r["label"]["slowdown"] for r in rows]
    return {
        "catch": catch_at(bend_table(rows, lambda r: p[r["example_id"]]), frac),
        "ap": average_precision(labels, [pr[0] for pr in preds]),
        "where_mae": mae([r["label"]["onset_m"] for r in rows], [pr[1] for pr in preds]),
    }


def train_variant(name, tr, va, seeds, frac, log, grid=GRID, fixed=FIXED):
    featurize = VARIANTS[name]
    dtr, labels_va = _data(tr, featurize), [r["label"]["slowdown"] for r in va]
    feats_va = [featurize(r) for r in va]

    def ap_of(net):
        return average_precision(labels_va, [net.predict(x)[0] for x in feats_va])

    search = []
    for cfg in grid:
        t0 = time.time()
        net = BendNet(len(dtr[0][0]), cfg["hidden"], seeds[0])
        info = net.fit(dtr, epochs=fixed["epochs"], lr=fixed["lr"], l2=cfg["l2"], where_weight=fixed["where_weight"],
                       batch=fixed["batch"], seed=seeds[0], val_score=ap_of, patience=fixed["patience"])
        sc = _val_scores(net, va, featurize, frac)
        search.append({"config": cfg, **info, "val": sc, "seconds": round(time.time() - t0, 1)})
        log(f"[{name}] search {cfg}: val catch {sc['catch']:.4f} ap {sc['ap']:.4f} ({search[-1]['seconds']} s)")
    best_cfg = max(search, key=lambda s: (s["val"]["catch"], s["val"]["ap"]))["config"]
    models = []
    for seed in seeds:
        net = BendNet(len(dtr[0][0]), best_cfg["hidden"], seed)
        info = net.fit(dtr, epochs=fixed["epochs"], lr=fixed["lr"], l2=best_cfg["l2"], where_weight=fixed["where_weight"],
                       batch=fixed["batch"], seed=seed, val_score=ap_of, patience=fixed["patience"])
        sc = _val_scores(net, va, featurize, frac)
        log(f"[{name}] seed {seed}: val catch {sc['catch']:.4f} ap {sc['ap']:.4f} epoch {info['best_epoch']}")
        models.append((seed, net, {**info, "val": sc}))
    return best_cfg, search, models


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--examples", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--lock-path", type=Path, default=None)
    ap.add_argument("--quick", action="store_true", help="one config, fewer epochs: smoke tests only")
    a = ap.parse_args(argv)
    run(a.examples, a.out, a.lock_path, quick=a.quick)


def run(examples, out, lock_path=None, quick=False):
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    lock = split.verify_lock(examples, lock_path)
    m = split.manifest()
    frac = m["headline"]["review_fraction"]
    seeds = m["seeds"]["model"]
    logf = open(out / "train.log", "w")

    def log(msg):
        print(msg, flush=True)
        logf.write(msg + "\n")

    data = split.load_train(examples)
    tr, va = data["train"], data["val"]
    if not tr or not va:
        raise SystemExit(f"need train and validation rows, got {len(tr)} and {len(va)}")
    log(f"train passes {len(tr)}, validation passes {len(va)}")

    all_train_cities = tr + va
    rule, rule_scores = baselines.tune_whether(all_train_cities, frac)
    where_spec, where_scores = baselines.tune_where(all_train_cities)
    log(f"fixed rule: {rule} (train-city catch {rule_scores[rule]:.4f}); where rule: {where_spec['name']}")

    grid, fixed = GRID, FIXED
    if quick:
        grid, fixed = [GRID[1]], {**FIXED, "epochs": 8, "patience": 3}
    frozen = {
        "manifest_sha256": lock["manifest_sha256"],
        "lock_sha256": hashlib.sha256(json.dumps(lock, sort_keys=True).encode()).hexdigest(),
        "fixed_rule": {"name": rule, "train_city_catch": rule_scores},
        "where_rule": {"spec": where_spec, "train_city_mae": where_scores},
        "training": fixed, "quick": quick,
        "variants": {},
    }
    for name in VARIANTS:
        cfg, search, models = train_variant(name, tr, va, seeds, frac, log, grid, fixed)
        files = []
        for seed, net, info in models:
            p = out / f"bendnet_{name}_seed{seed}.json"
            p.write_text(json.dumps(net.to_dict(variant=name, seed=seed, config=cfg)) + "\n")
            files.append({"seed": seed, "path": p.name, "sha256": net.sha256(), "params": net.n_params, **info})
        frozen["variants"][name] = {"config": cfg, "search": search, "models": files}
    body = json.dumps(frozen, indent=2, sort_keys=True)
    (out / "frozen.json").write_text(body + "\n")
    log(f"frozen.json sha256 {hashlib.sha256(body.encode()).hexdigest()}")
    logf.close()
    return frozen


if __name__ == "__main__":
    main()
