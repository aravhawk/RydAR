#!/usr/bin/env python3
"""Error analysis tables from prediction CSVs written by ml/ws17/predict.py.

    python3 ml/ws17/analyze.py --preds <dir> --out docs/results/ws17-error-analysis [--findings notes.md]

Expected files in --preds: <model>.<set>.csv for set in rscd_testseq, rtk_all, and optionally
synthetic/<model>.<op|clean>.csv. Writes <out>.md and <out>.json.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import sys
from pathlib import Path as _P

sys.path.insert(0, str(_P(__file__).resolve().parent))

import numpy as np

from slices import CLASSES, HEADS, TRAINED, Preds, aurc, head_numbers, risk_coverage  # noqa: F401

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from datasets import _bucket  # noqa: E402
from metrics import confusion  # noqa: E402

MODELS = {
    "shipped": "shipped RoadSurface.mlpackage (as deployed)",
    "shipped-exactnorm": "shipped weights, exact per-channel normalization",
    "e1_rscd_noaug": "e1 RSCD, no aug (20 ep)",
    "e2_rscd_strongaug": "e2 RSCD, strong aug (20 ep)",
    "e3_rscd_rtk_strong": "e3 RSCD+RTK, strong aug (20 ep)",
    "e4_rtk_only_strong": "e4 RTK only (material head only)",
}
SET_TITLES = {
    "rscd_testseq": "RSCD official test sequences (Beijing, 12 sequences, June-July 2022)",
    "rtk_all": "RTK (Brazil, all 701 images)",
}
OPS = ("fog", "rain_streaks", "glare", "low_light", "motion_blur", "jpeg", "white_balance", "rolling_exposure", "dash_crop")


def fmt(value, digits=3) -> str:
    return "n/a" if value is None or (isinstance(value, float) and np.isnan(value)) else f"{value:.{digits}f}"


def rtk_mask(p: Preds, model: str) -> np.ndarray:
    """e3 and e4 trained on 75 percent of RTK blocks, so they are scored on the held-out blocks only."""
    if model not in ("e3_rscd_rtk_strong", "e4_rtk_only_strong"):
        return np.ones(p.n, dtype=bool)
    return np.array([_bucket(f"rtk:{g}", 17) < 0.25 for g in p.groups])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preds", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--findings", type=Path, default=None, help="markdown inserted at the top")
    args = parser.parse_args()
    result: dict = {"headline": {}, "slices": {}, "synthetic": {}, "risk_coverage": {}, "confusion": {}}
    md: list[str] = []
    loaded: dict[tuple[str, str], Preds] = {}
    for set_name in SET_TITLES:
        for model in MODELS:
            path = args.preds / f"{model}.{set_name}.csv"
            if path.exists():
                loaded[(model, set_name)] = Preds(path)

    md.append("## 1. Headline numbers on the two cleared-or-fair test sets\n")
    md.append("Accuracy is argmax over the model's three class lists, on rows whose label is not masked. 95% CIs resample whole groups (sequences for RSCD, 50-frame blocks for RTK). Material head only exists for RTK. e3 and e4 are scored on RTK held-out blocks only (they trained on the other blocks); on RTK all 701 for the others.\n")
    for set_name, title in SET_TITLES.items():
        md.append(f"### {title}\n")
        md.append("| Model | Head | n | Accuracy [95% CI] | Majority-class accuracy | Macro recall | ECE | AURC |")
        md.append("|---|---|---|---|---|---|---|---|")
        for model, label in MODELS.items():
            p = loaded.get((model, set_name))
            if p is None:
                continue
            mask = rtk_mask(p, model) if set_name == "rtk_all" else None
            for h, head in enumerate(HEADS):
                if model.startswith("e4") and h > 0:
                    continue
                r = head_numbers(p, h, mask, ci=True)
                if not r["n"]:
                    continue
                result["headline"].setdefault(set_name, {}).setdefault(model, {})[head] = r
                ci = r["ci95"]["accuracy"]
                md.append(f"| {label} | {head} | {r['n']} | {fmt(r['accuracy'])} [{fmt(ci[0])}, {fmt(ci[1])}] | {fmt(r['majority_baseline'])} | {fmt(r['macro_recall'])} | {fmt(r['ece'])} | {fmt(r['aurc'])} |")
        md.append("")

    md.append("## 2. Per-class confusion (rows are truth, columns are predicted)\n")
    for set_name, model in (("rscd_testseq", "shipped"), ("rscd_testseq", "e2_rscd_strongaug"), ("rtk_all", "shipped"), ("rtk_all", "e2_rscd_strongaug")):
        p = loaded.get((model, set_name))
        if p is None:
            continue
        md.append(f"### {MODELS[model]} on {set_name}\n")
        for h, head in enumerate(HEADS):
            keep = p.truth[h] >= 0
            if not keep.any():
                continue
            m = confusion(p.truth[h][keep], p.probs[h][keep].argmax(axis=1), len(CLASSES[h]))
            used = [i for i in range(len(CLASSES[h])) if m[i].sum() or m[:, i].sum()]
            result["confusion"].setdefault(set_name, {}).setdefault(model, {})[head] = {"classes": [CLASSES[h][i] for i in used], "matrix": m[np.ix_(used, used)].tolist()}
            md.append(f"**{head}**\n")
            md.append("| truth \\\\ predicted | " + " | ".join(CLASSES[h][i] for i in used) + " | recall |")
            md.append("|---|" + "---|" * (len(used) + 1))
            for i in used:
                total = m[i].sum()
                md.append(f"| {CLASSES[h][i]} | " + " | ".join(str(m[i, j]) for j in used) + f" | {fmt(m[i, i] / total) if total else 'n/a'} |")
            md.append("")

    md.append("## 2b. The three calls that change what the app does\n")
    md.append("The model can only make the app more cautious: unpaved lowers a paved file, water or snow/ice moves the warning earlier, severe unevenness on paved moves it earlier. These are the calls that matter. Recall is how many real events the model caught; false alarm rate is how often a clean road got the call. The phone additionally needs 4 of 6 frames and a confidence of 0.7 (material) or 0.8 (water, snow, severe); the thresholded rows apply that confidence to single patches only, so they are an upper bound on recall of the gated app.\n")
    md.append("| Set | Model | Call | threshold | real events | recall | false-alarm rate | precision |")
    md.append("|---|---|---|---|---|---|---|---|")
    ACTIONS = (("unpaved", 0, [1], 0.7), ("water or snow/ice", 1, [2, 3], 0.8), ("severe unevenness", 2, [2], 0.8))
    for (model, set_name), p in sorted(loaded.items()):
        if model not in ("shipped", "shipped-exactnorm", "e1_rscd_noaug", "e2_rscd_strongaug"):
            continue
        for call, h, positives, thr in ACTIONS:
            keep = p.truth[h] >= 0
            if not keep.any():
                continue
            truth = np.isin(p.truth[h][keep], positives)
            if not truth.any():
                continue
            probs = p.probs[h][keep]
            for label, thresh in (("argmax", None), (f">= {thr}", thr)):
                score = probs[:, positives].sum(axis=1)
                fired = (np.isin(probs.argmax(axis=1), positives)) if thresh is None else (np.isin(probs.argmax(axis=1), positives) & (probs.max(axis=1) >= thresh))
                tp, fp = int((fired & truth).sum()), int((fired & ~truth).sum())
                recall, far = tp / truth.sum(), fp / max(1, (~truth).sum())
                prec = tp / (tp + fp) if tp + fp else None
                result.setdefault("actions", {}).setdefault(set_name, {}).setdefault(model, {}).setdefault(call, {})[label] = {"events": int(truth.sum()), "recall": recall, "false_alarm_rate": far, "precision": prec}
                md.append(f"| {set_name} | {MODELS[model]} | {call} | {label} | {int(truth.sum())} | {fmt(recall)} | {fmt(far)} | {fmt(prec)} |")
    md.append("")

    md.append("## 3. Slices on the RSCD test sequences\n")
    md.append("Clock period comes from the time stamp in the file name (a proxy for light, not a measurement). Patch position is where the 240x360 patch sat in the 1920x1080 frame: far rows start at y=200, near rows at y=560 (near is closer to the hood and to what the phone's lower-center crop sees). It is the closest real proxy for crop and mount angle in this data. Sequence slices show how much one drive moves the number.\n")
    for model in ("shipped", "shipped-exactnorm", "e2_rscd_strongaug"):
        p = loaded.get((model, "rscd_testseq"))
        if p is None:
            continue
        for slice_name, values in (
            ("clock_period", p.column("clock_period")),
            ("patch_position", p.patch_position()),
            ("sequence", np.array(p.groups)),
            ("day", p.column("day")),
        ):
            md.append(f"### {MODELS[model]}: by {slice_name}\n")
            md.append("| Value | rows | material | friction | uneven |")
            md.append("|---|---|---|---|---|")
            for value in sorted(set(values)):
                mask = values == value
                cells = [head_numbers(p, h, mask) for h in range(3)]
                result["slices"].setdefault(model, {}).setdefault(slice_name, {})[value] = {HEADS[h]: cells[h] for h in range(3)}
                md.append(f"| {value} | {int(mask.sum())} | " + " | ".join(f"{fmt(c['accuracy'])} (n {c['n']})" if c["n"] else "n/a" for c in cells) + " |")
            md.append("")
        for head_name, h in (("friction", 1),):
            md.append(f"### {MODELS[model]}: by true class (wet versus dry and the rest)\n")
            md.append("| Head | True class | rows | recall |")
            md.append("|---|---|---|---|")
            for hh, head in enumerate(HEADS):
                keep = p.truth[hh] >= 0
                for i, cname in enumerate(CLASSES[hh]):
                    sel = keep & (p.truth[hh] == i)
                    if sel.any():
                        md.append(f"| {head} | {cname} | {int(sel.sum())} | {fmt(float((p.probs[hh][sel].argmax(1) == i).mean()))} |")
            md.append("")
            break

    md.append("## 4. SYNTHETIC robustness slices (not a road test)\n")
    md.append("The images are 1,200 random test-sequence patches with one ml/augment.py op applied at strength 0.7. These are simulated camera effects, not weather the cameras recorded. Cells are the mean of the three head accuracies; the clean column uses the same 1,200 patches. Models trained with ml/augment.py (e2, e3) are favored by construction.\n")
    syn_dir = args.preds / "synthetic"
    syn_models = [m for m in MODELS if (syn_dir / f"{m}.clean.csv").exists()]
    if syn_models:
        md.append("| Condition | " + " | ".join(MODELS[m] for m in syn_models) + " |")
        md.append("|---|" + "---|" * len(syn_models))
        for cond in ("clean", *OPS):
            cells = []
            for m in syn_models:
                path = syn_dir / f"{m}.{cond}.csv"
                if not path.exists():
                    cells.append("n/a")
                    continue
                p = Preds(path)
                accs = [head_numbers(p, h)["accuracy"] for h in range(3)]
                result["synthetic"].setdefault(m, {})[cond] = dict(zip(HEADS, accs))
                cells.append(f"{fmt(float(np.mean(accs)))}")
            md.append(f"| {cond} | " + " | ".join(cells) + " |")
        md.append("")
        md.append("Per-head accuracy drop (clean minus corrupted, points) for the shipped model, as deployed:\n")
        md.append("| Condition | material | friction | uneven |")
        md.append("|---|---|---|---|")
        base = result["synthetic"].get("shipped", {}).get("clean")
        for cond in OPS:
            cur = result["synthetic"].get("shipped", {}).get(cond)
            if base and cur:
                md.append(f"| {cond} | " + " | ".join(f"{100 * (base[h] - cur[h]):+.1f}" for h in HEADS) + " |")
        md.append("")

    md.append("## 5. Risk-coverage: accuracy if the model abstains on its least confident calls\n")
    md.append("Rows are kept in order of max-softmax confidence. Coverage 100 is plain argmax. Higher accuracy at lower coverage means confidence carries information that an abstain output can use.\n")
    md.append("| Set | Model | Head | cov 100 | cov 90 | cov 80 | cov 70 | cov 50 |")
    md.append("|---|---|---|---|---|---|---|---|")
    for (model, set_name), p in sorted(loaded.items()):
        if model not in ("shipped", "e2_rscd_strongaug"):
            continue
        for h, head in enumerate(HEADS):
            if not (p.truth[h] >= 0).any():
                continue
            rc = risk_coverage(p, h)
            result["risk_coverage"].setdefault(set_name, {}).setdefault(model, {})[head] = rc
            md.append(f"| {set_name} | {MODELS[model]} | {head} | " + " | ".join(fmt(rc[k]["accuracy"]) for k in ("100", "90", "80", "70", "50")) + " |")
    md.append("")

    head_text = "# WS17 error analysis: the shipped dash model and e1-e4\n\n"
    if args.findings:
        head_text += args.findings.read_text() + "\n"
    args.out.with_suffix(".md").write_text(head_text + "\n".join(md) + "\n")
    args.out.with_suffix(".json").write_text(json.dumps(result, indent=1) + "\n")
    print("wrote", args.out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
