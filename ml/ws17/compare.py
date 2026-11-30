#!/usr/bin/env python3
"""Compare trained dash-model variants on the same held-out sets.

    python3 ml/ws17/compare.py --runs <dir> [--runs <dir> ...] --out docs/results/ws17-compare.json

Each run directory holds <variant>.<set>.csv prediction files, <variant>.metrics.json and variants.json (written
by ml/ws17/kaggle_run.py). Prints one JSON document: per variant and set, per head accuracy with a 95% CI that
resamples whole groups (sequence, day, or block), plus macro recall, ECE, and the synthetic slices.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from slices import HEADS, Preds, head_numbers  # noqa: E402

SETS = ("rscd_testseq", "rscd_test_days", "rtk_heldout", "rtkq_test", "seasons_test", "cycling_test", "wadverse_test")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--runs", type=Path, action="append", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--no-ci", action="store_true")
    args = parser.parse_args()
    result: dict = {}
    for run in args.runs:
        info = json.loads((run / "variants.json").read_text()) if (run / "variants.json").exists() else {}
        names = {p.name[: -len(".metrics.json")] for p in run.glob("*.metrics.json")}
        names |= {p.name.rsplit(".", 2)[0] for p in run.glob("*.csv") if p.name.rsplit(".", 2)[1] in SETS and not p.name.startswith("manifest.")}
        for name in sorted(names):
            metrics_path = run / f"{name}.metrics.json"
            metrics = json.loads(metrics_path.read_text()) if metrics_path.exists() else {}
            entry = {"meta": info.get(name, {}), "backbone": metrics.get("args", {}).get("backbone"), "params_m": (metrics["params"] / 1e6) if metrics.get("params") else None, "train_seconds": metrics.get("train_seconds"), "best_val_mean_accuracy": metrics.get("best_val_mean_accuracy"), "sets": {}, "synthetic": metrics.get("synthetic", {}), "temperature": metrics.get("calibration", {}).get("temperature")}
            for set_name in SETS:
                path = run / f"{name}.{set_name}.csv"
                if not path.exists():
                    continue
                preds = Preds(path)
                per_head = {}
                for h, head in enumerate(HEADS):
                    numbers = head_numbers(preds, h, ci=not args.no_ci)
                    if numbers["n"]:
                        per_head[head] = numbers
                entry["sets"][set_name] = per_head
            result[name] = entry
            print("done", name, flush=True, file=sys.stderr)
    args.out.write_text(json.dumps(result, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
