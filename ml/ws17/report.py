#!/usr/bin/env python3
"""Turn ml/ws17/compare.py output into the WS17 comparison tables.

    python3 ml/ws17/report.py --compare a.json --compare b.json --cost cost.json --out docs/results/ws17-dash-model

Writes <out>.md and <out>.json. Selection rule (fixed before reading the table): among models small enough for
the phone (at most 10 M parameters), the score is the mean of three numbers: the RSCD official test sequences
(mean of the three heads), the RSCD held-out test days (same), and the cleared test sets (mean of RTK held-out
blocks, RTK-Q material, RTK-Q unevenness (a quality proxy), Seasons material, Loudoun gravel material, and the
weather-adverse dry-versus-wet friction). Ties are not broken by hand.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import numpy as np  # noqa: E402

RSCD_SEQ = [("rscd_testseq", h) for h in ("material", "friction", "uneven")]
RSCD_DAYS = [("rscd_test_days", h) for h in ("material", "friction", "uneven")]
CLEARED = [("rtk_heldout", "material"), ("rtkq_test", "material"), ("rtkq_test", "uneven"), ("seasons_test", "material"), ("cycling_test", "material"), ("wadverse_test", "friction")]
MAX_PARAMS_M = 10.0
BASELINES = {"shipped": "shipped RoadSurface.mlpackage, as deployed", "shipped-exactnorm": "shipped weights, exact per-channel normalization"}
DATA = {
    "RSCD": "RSCD only",
    "MIXED": "RSCD + RTK, RTK-Q, Seasons, Loudoun, weather-adverse",
    "CLEARED": "RTK, RTK-Q, Seasons, Loudoun, weather-adverse (no RSCD)",
}
SYNTH_OPS = ("rain_streaks", "fog", "glare", "low_light", "motion_blur", "jpeg", "white_balance", "rolling_exposure", "dash_crop")


def acc(entry, key):
    cell = entry["sets"].get(key[0], {}).get(key[1])
    return cell["accuracy"] if cell else None


def mean(values):
    values = [v for v in values if v is not None]
    return float(np.mean(values)) if values else None


def f3(value):
    return "n/a" if value is None else f"{value:.3f}"


def cell(entry, key, ci=True):
    c = entry["sets"].get(key[0], {}).get(key[1])
    if not c:
        return "n/a"
    out = f"{c['accuracy']:.3f}"
    if ci and "ci95" in c:
        low, high = c["ci95"]["accuracy"]
        out += f" [{low:.2f}, {high:.2f}]"
    return out


def recall(entry, set_name, head, index):
    c = entry["sets"].get(set_name, {}).get(head)
    if not c or not c.get("recall") or index >= len(c["recall"]):
        return None
    return c["recall"][index]


def synthetic_summary(entry):
    out = {}
    for set_name in ("rscd_testseq",):
        syn = entry.get("synthetic", {}).get(set_name)
        if not syn:
            continue
        for head in ("material", "friction", "uneven"):
            clean = syn["clean"][head]["accuracy"]
            by_op = {op: syn[op][head]["accuracy"] for op in SYNTH_OPS if op in syn}
            worst_op = min(by_op, key=by_op.get)
            out[head] = {"clean": clean, "mean_ops": float(np.mean(list(by_op.values()))), "worst": by_op[worst_op], "worst_op": worst_op}
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--compare", type=Path, action="append", required=True)
    parser.add_argument("--cost", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import kaggle_run

    catalog = kaggle_run.variants(Path("cache"))
    cost = {c["backbone"]: c for c in json.loads(args.cost.read_text())}
    models: dict[str, dict] = {}
    for path in args.compare:
        models |= json.loads(path.read_text())

    rows = []
    for name, entry in models.items():
        meta = catalog.get(name, {})
        license_tag = meta.get("license", "BASELINE")
        trained_on_rscd = license_tag == "RSCD"
        backbone = None
        if name in BASELINES:
            data, status = "RSCD only (trained by WS5)", "CC BY-NC, needs author permission for shipping"
        else:
            note = meta.get("note", "")
            data = DATA["CLEARED"] if not trained_on_rscd else (DATA["RSCD"] if name.startswith("r1") else DATA["MIXED"])
            status = "CC BY-NC, needs author permission for shipping" if trained_on_rscd else "cleared data only"
        args_ = entry.get("args") or {}
        info = {"name": name, "data": data, "license": status, "trained_on_rscd": trained_on_rscd, "note": meta.get("note", BASELINES.get(name, ""))}
        info["rscd_seq"] = {h: acc(entry, ("rscd_testseq", h)) for h in ("material", "friction", "uneven")}
        info["rscd_days"] = {h: acc(entry, ("rscd_test_days", h)) for h in ("material", "friction", "uneven")}
        info["cleared"] = {f"{s}:{h}": acc(entry, (s, h)) for s, h in CLEARED}
        info["score_rscd_seq"] = mean(acc(entry, k) for k in RSCD_SEQ)
        info["score_rscd_days"] = mean(acc(entry, k) for k in RSCD_DAYS)
        info["score_cleared"] = mean(acc(entry, k) for k in CLEARED)
        parts = [info["score_rscd_seq"], info["score_rscd_days"], info["score_cleared"]]
        info["score"] = mean(parts) if all(p is not None for p in parts) else None
        info["params_m"] = entry.get("params_m")
        info["synthetic"] = synthetic_summary(entry)
        info["recalls"] = {
            "water_testseq": recall(entry, "rscd_testseq", "friction", 2),
            "water_days": recall(entry, "rscd_test_days", "friction", 2),
            "snow_ice_days": recall(entry, "rscd_test_days", "friction", 3),
            "severe_testseq": recall(entry, "rscd_testseq", "uneven", 2),
            "unpaved": {s: recall(entry, s, "material", 1) for s in ("rtk_heldout", "rtkq_test", "seasons_test", "cycling_test", "rscd_testseq")},
        }
        info["ece"] = {f"{s}:{h}": entry["sets"][s][h]["ece"] for s, h in RSCD_SEQ + CLEARED if entry["sets"].get(s, {}).get(h)}
        info["temperature"] = entry.get("temperature")
        info["train_seconds"] = entry.get("train_seconds")
        info["_entry"] = entry
        rows.append(info)

    def small(r):
        return r["name"] not in BASELINES and r["params_m"] is not None and r["params_m"] <= MAX_PARAMS_M
    eligible = [r for r in rows if small(r) and r["score"] is not None]
    best_overall = max(eligible, key=lambda r: r["score"])
    best_cleared = max((r for r in eligible if not r["trained_on_rscd"]), key=lambda r: r["score"])
    shipped = next((r for r in rows if r["name"] == "shipped-exactnorm"), None)

    md = []
    md.append("### Selection\n")
    md.append(f"Eligible: at most {MAX_PARAMS_M:.0f} M parameters, so the EfficientNetV2-S teachers (20.5 M) are comparisons, not candidates. Score is the mean of three numbers, fixed before reading the table: RSCD test sequences, RSCD held-out test days, and the cleared test sets (listed under the tables).\n")
    md.append(f"- **Best overall:** `{best_overall['name']}` ({best_overall['note']}), score {best_overall['score']:.3f}. Trained with RSCD: CC BY-NC, needs author permission for shipping.")
    md.append(f"- **Best cleared-only:** `{best_cleared['name']}` ({best_cleared['note']}), score {best_cleared['score']:.3f}. No RSCD in training, pretraining, or distillation.")
    md.append(f"- **Gap:** {best_overall['score'] - best_cleared['score']:.3f} in score; RSCD sequences {best_overall['score_rscd_seq'] - best_cleared['score_rscd_seq']:+.3f}, RSCD days {best_overall['score_rscd_days'] - best_cleared['score_rscd_days']:+.3f}, cleared sets {best_overall['score_cleared'] - best_cleared['score_cleared']:+.3f}.\n")

    def head_cols(r, keys, entry):
        return " | ".join(cell(entry, k) for k in keys)

    md.append("### Table 1: RSCD held-out data (material / friction / unevenness)\n")
    md.append("RSCD is the home dataset of every RSCD-trained variant, so these columns favor them. The 12 test sequences are official RSCD test data (June-July 2022, never trained on); the test days are 9 held-out capture days. 95% CIs resample whole sequences or days.\n")
    md.append("| Variant | Data | License status | Seq material | Seq friction | Seq uneven | Days material | Days friction | Days uneven |")
    md.append("|---|---|---|---|---|---|---|---|---|")
    for r in rows:
        e = r["_entry"]
        md.append(f"| {r['name']} | {r['data']} | {r['license']} | {head_cols(r, RSCD_SEQ, e)} | {head_cols(r, RSCD_DAYS, e)} |")
    md.append("")
    md.append("### Table 2: cleared test sets (never trained on; split by block or sequence)\n")
    md.append("RTK-Q unevenness is a quality-class proxy (good, regular, bad), not ride roughness. Weather-adverse friction is dry versus wet only (67 frames, 7 sequences), so its CI is wide.\n")
    md.append("| Variant | RTK held-out material | RTK-Q material | RTK-Q uneven (proxy) | Seasons material | Loudoun material | Weather-adverse dry/wet |")
    md.append("|---|---|---|---|---|---|---|")
    for r in rows:
        md.append(f"| {r['name']} | {head_cols(r, CLEARED, r['_entry'])} |")
    md.append("")
    md.append("### Table 3: the one table\n")
    md.append("| Variant | Data | License status | RSCD seq (mat/fric/uneven) | Cleared sets (mean of 6) | Score | Worst SYNTHETIC condition (mat/fric/uneven, RSCD seq) | Params M | Core ML MB | CPU ms (1 thread) |")
    md.append("|---|---|---|---|---|---|---|---|---|---|")
    for r in rows:
        back = r["_entry"].get("backbone") or ("mobilenetv4_conv_small.e2400_r224_in1k" if r["name"] in BASELINES else "")
        c = cost.get(back, {})
        r["cost"] = c
        s = r["synthetic"]
        worst = "n/a" if not s else " / ".join(f"{s[h]['worst']:.2f}" for h in ("material", "friction", "uneven"))
        seq = " / ".join(f3(r["rscd_seq"][h]) for h in ("material", "friction", "uneven"))
        md.append(f"| {r['name']} | {r['data']} | {r['license']} | {seq} | {f3(r['score_cleared'])} | {f3(r['score'])} | {worst} | {c.get('params_m', 'n/a') if r['params_m'] is None else round(r['params_m'], 2)} | {c.get('coreml_fp16_mb', 'n/a')} | {c.get('cpu_ms_1thread_median', 'n/a')} |")
    md.append("")
    md.append("### Table 4: the classes the app acts on (recall)\n")
    md.append("| Variant | water (seq) | water (days) | snow/ice (days) | severe (seq) | unpaved RTK held-out | unpaved RTK-Q | unpaved Seasons | unpaved Loudoun |")
    md.append("|---|---|---|---|---|---|---|---|---|")
    for r in rows:
        q = r["recalls"]
        md.append(f"| {r['name']} | {f3(q['water_testseq'])} | {f3(q['water_days'])} | {f3(q['snow_ice_days'])} | {f3(q['severe_testseq'])} | {f3(q['unpaved']['rtk_heldout'])} | {f3(q['unpaved']['rtkq_test'])} | {f3(q['unpaved']['seasons_test'])} | {f3(q['unpaved']['cycling_test'])} |")
    md.append("")
    md.append("### Table 5: SYNTHETIC camera conditions on the RSCD sequences (accuracy; ops from ml/augment.py at strength 0.7)\n")
    md.append("| Variant | Head | Clean | Mean of 9 ops | Worst op | Worst accuracy |")
    md.append("|---|---|---|---|---|---|")
    for r in rows:
        for h, v in r["synthetic"].items():
            md.append(f"| {r['name']} | {h} | {v['clean']:.3f} | {v['mean_ops']:.3f} | {v['worst_op']} | {v['worst']:.3f} |")
    md.append("")

    out = args.out
    out.with_suffix(".md").write_text("\n".join(md) + "\n")
    for r in rows:
        r.pop("_entry")
    out.with_suffix(".json").write_text(json.dumps({"best_overall": best_overall["name"], "best_cleared_only": best_cleared["name"], "gap": best_overall["score"] - best_cleared["score"], "max_params_m": MAX_PARAMS_M, "variants": rows}, indent=1) + "\n")
    print("best overall", best_overall["name"], round(best_overall["score"], 4), "best cleared", best_cleared["name"], round(best_cleared["score"], 4))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
