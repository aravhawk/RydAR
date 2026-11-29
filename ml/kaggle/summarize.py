#!/usr/bin/env python3
"""Turn a Kaggle run's output folder into docs/results/ws5-surface-model.{md,json}.

    python3 ml/kaggle/summarize.py --run ml/runs/kaggle --out docs/results/ws5-surface-model

Copies numbers from the run's own JSON files (data_report, run_info, e*.<set>.json from
eval_arkansas.py, e*.metrics.json from train_multi.py, corruptions.json). It computes
nothing new except the differences in the corruption table.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

HEADS = ("material", "friction", "uneven")
NAMES = {
    "e1_rscd_noaug": "e1 RSCD, no aug",
    "e2_rscd_strongaug": "e2 RSCD, strong aug",
    "e3_rscd_rtk_strong": "e3 RSCD+RTK, strong aug",
    "e4_rtk_only_strong": "e4 RTK only (material head only)",
}


def load(path: Path):
    return json.loads(path.read_text()) if path.exists() else None


def cell(head: dict | None, key: str, with_ci: bool = True) -> str:
    if not head or not head.get("n"):
        return "n/a"
    text = f"{head[key]:.3f}"
    interval = head.get("ci95", {}).get(key)
    return f"{text} [{interval[0]:.3f}, {interval[1]:.3f}]" if with_ci and interval else text


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--run", type=Path, required=True)
    parser.add_argument("--out", type=Path, default=Path("docs/results/ws5-surface-model"))
    parser.add_argument("--smoke", type=Path, default=Path("docs/results/ws5-smoke-test.json"))
    parser.add_argument("--shipped", type=Path, default=Path("ml/sequence-test.json"))
    parser.add_argument("--kernel", default="")
    args = parser.parse_args()
    run = args.run

    data = load(run / "data_report.json") or {}
    info = load(run / "run_info.json") or {}
    evals: dict[str, dict[str, dict]] = {}
    for name in NAMES:
        for set_name in ("rscd_test_days", "rscd_testseq", "rtk_heldout", "rtk_all"):
            report = load(run / f"{name}.{set_name}.json")
            if report:
                evals.setdefault(name, {})[set_name] = report
    train = {name: load(run / f"{name}.metrics.json") for name in NAMES}
    corruptions = load(run / "corruptions.json")
    shipped = load(args.shipped)
    result = {
        "label": "Research-only RSCD training on a Kaggle T4. Not Arkansas. Not for shipping (RSCD is research-only).",
        "kernel": args.kernel, "run_info": info, "data_report": data,
        "majority_baseline": {s: {h: (lambda c: max(v for k, v in c.items() if k not in ("labeled", "masked")) / c["labeled"] if c and c.get("labeled") else None)(((data.get(s) or {}).get("heads") or {}).get(h)) for h in HEADS} for s in ("rscd_test_days", "rscd_testseq", "rtk_all", "rtk_heldout")},
        "evals": {n: {s: {"frames": r["frames"], "groups": r["groups"], "overall": r["overall"], "by_condition": r.get("by_condition")}
                      for s, r in sets.items()} for n, sets in evals.items()},
        "train_history": {n: [{k: e[k] for k in ("epoch", "loss", "seconds_elapsed")} | {"validation": e.get("validation", {}).get("all")}
                              for e in m["epochs"]] for n, m in train.items() if m},
        "corruptions": corruptions,
        "shipped_model_on_same_testseq": shipped and {h: shipped["heads"][h]["accuracy"] for h in HEADS},
        "smoke_test": load(args.smoke) and "see docs/results/ws5-smoke-test.json",
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.with_suffix(".json").write_text(json.dumps(result, indent=2) + "\n")

    L = ["# WS5: road-surface model generalization, real GPU run", "",
         "> **Research-only.** RSCD is licensed CC BY-NC by its authors (docs/results/ws5-dataset-licenses.md), so these checkpoints "
         "must not ship in the app. **None of this is an Arkansas result**: no labeled Arkansas data exists yet. "
         "Test sets are other *days* in the same Beijing data, other *months* (the 12 official test sequences), and a different country (RTK, Brazil).", ""]
    if info:
        env = info.get("env", {})
        L += ["## Setup", "", f"GPU {env.get('cuda')}, torch {env.get('torch')}, timm {env.get('timm')}, Python {env.get('python')}. "
              f"Kernel: {args.kernel or 'see ml/kaggle/README.md'}. Total {info['timings'].get('total_seconds', 0) // 60} min "
              f"(data prep {info['timings'].get('prepare_seconds', 0) // 60} min). Seed {info['args'].get('seed')}, one training run per experiment.", ""]
    if data:
        L += ["Data (from `data_report.json`):", "",
              f"- RSCD zip {data.get('rscd_zip_bytes'):,} bytes, {data.get('rscd_train_members'):,} train-set images over 62 days; days split "
              f"{len(data['days']['train'])} train / {len(data['days']['val'])} validation / {len(data['days']['test'])} test (split seed {data['day_split_seed']}, "
              f"full-size shares {data['images_by_split_full']}).",
              f"- Sampled (per-class caps {data['caps']}): train {data['rscd_train']['images']:,}, validation {data['rscd_val']['images']:,}, test-days {data['rscd_test_days']['images']:,} images.",
              f"- Official test sequences: {data['rscd_testseq']['sequences']} sequences, {data['rscd_testseq']['patches']:,} patches, dates {', '.join(data['rscd_testseq']['dates'])}; later than every training day: {data['rscd_testseq']['later_than_all_train_days']}.",
              f"- RTK: {data['rtk_all']['images']} images; train {data['rtk_train']['images']}, held-out blocks {data['rtk_heldout']['images']} ({data['rtk_heldout']['groups']} blocks).", ""]
    first_epochs = next((m["args"]["epochs"] for m in train.values() if m), None)
    L += [f"Training: epochs {first_epochs} (e4: RTK is tiny, more epochs), Adam 1e-3, cosine, fp16, batch 128. Checkpoint = best epoch on day-held-out validation (e4: last epoch).", ""]

    def majority(set_name: str, head: str):
        """Accuracy of always guessing the most common class, from data_report.json label counts."""
        counts = (data.get(set_name) or {}).get("heads", {}).get(head)
        if not counts or not counts.get("labeled"):
            return None
        classes = [v for k, v in counts.items() if k not in ("labeled", "masked")]
        return max(classes) / counts["labeled"]

    def table(set_name: str, title: str, note: str, models=NAMES, heads=HEADS):
        rows = [(n, evals[n][set_name]) for n in models if n in evals and set_name in evals[n]]
        if not rows:
            return
        L.extend([f"## {title}", "", note, "", "| Model | Head | n | Accuracy [95% CI] | Always-majority-class accuracy | Macro-F1 [95% CI] | ECE [95% CI] |", "|---|---|---|---|---|---|---|"])
        for n, rep in rows:
            for h in (heads if n != "e4_rtk_only_strong" else ("material",)):
                head = rep["overall"][h]
                base = majority(set_name, h)
                L.append(f"| {NAMES[n]} | {h} | {head.get('n', 0)} | {cell(head, 'accuracy')} | {'n/a' if base is None else f'{base:.3f}'} | {cell(head, 'macro_f1')} | {cell(head, 'ece')} |")
        L.append("")

    table("rscd_test_days", "A. Held-out RSCD days", "Whole capture days never used for training or checkpoint choice. Same country, cars, and cameras as training. CIs resample days.")
    table("rscd_testseq", "B. Official RSCD test sequences", "12 sequences from June to July 2022, after every training day. CIs resample sequences (12, so wide).")
    if shipped:
        L += ["Reference, the shipped model on the same 12 sequences (`ml/sequence-test.json`, argmax accuracy, no CI): "
              + ", ".join(f"{h} {shipped['heads'][h]['accuracy']:.3f}" for h in HEADS)
              + ". It trained on a random 90% of train-set folders, so its leakage differs from these day-split runs; compare with care.", ""]
    table("rtk_all", "C1. Cross-dataset, RSCD (Beijing) to RTK (Brazil), zero-shot", "Models that never saw RTK, scored on all 701 RTK images (material head only; RTK has no friction or unevenness labels). Label source differs (segmentation mask, not a crop label) and RTK is daytime and clear only. CIs resample 50-frame blocks.", heads=("material",))
    table("rtk_heldout", "C2. RTK held-out blocks", "Whole 50-frame blocks held out of RTK training. They share routes with RTK train blocks, so this is weaker than C1. Models e1 and e2 never saw RTK here.", heads=("material",))
    if "e4_rtk_only_strong" in evals:
        L += ["C3 is the reverse direction: e4 trained on RTK only and scored on RSCD, in tables A and B above (material head only; its friction and unevenness heads are untrained and not reported).", ""]

    def condition_table(model: str, set_name: str, column: str, title: str):
        rep = evals.get(model, {}).get(set_name)
        if not rep or column not in (rep.get("by_condition") or {}):
            return
        L.extend([f"### {title}", "", "| Value | frames | material acc | friction acc | uneven acc |", "|---|---|---|---|---|"])
        for value, entry in rep["by_condition"][column].items():
            L.append(f"| {value}{' (small)' if entry['small_sample'] else ''} | {entry['frames']} | " + " | ".join(cell(entry[h], "accuracy", False) for h in HEADS) + " |")
        L.append("")

    L += ["## D. Per-condition breakdown (held-out days)", "",
          "Clock period is the time in the file name (08-16 day, 06-07 and 17-19 dawn/dusk, otherwise night); it is a proxy for light, not a measured light level. Folder is the RSCD class.", ""]
    for model in ("e1_rscd_noaug", "e2_rscd_strongaug"):
        condition_table(model, "rscd_test_days", "clock_period", f"{NAMES[model]}: by clock period")
    condition_table("e2_rscd_strongaug", "rscd_test_days", "folder", "e2: by RSCD class folder")
    condition_table("e2_rscd_strongaug", "rscd_testseq", "clock_period", "e2: official test sequences by clock period")

    if corruptions:
        names = list(corruptions["checkpoints"])
        L += ["## E. Synthetic corruption check", "", f"{corruptions['label']} {corruptions['images']} held-out-day images, one augmenter op at strength {corruptions['strength']}. "
              "Mean of three head accuracies. Models trained with the augmenter are favored by construction.", "",
              "| Condition | " + " | ".join(Path(n).stem for n in names) + " |", "|---|" + "---|" * len(names)]
        for condition in corruptions["checkpoints"][names[0]]:
            L.append(f"| {condition} | " + " | ".join(f"{sum(corruptions['checkpoints'][n][condition].values()) / 3:.3f}" for n in names) + " |")
        L.append("")
    L += ["## F. Training curves (validation mean accuracy over heads, day-held-out validation)", "", "| Epoch | " + " | ".join(NAMES[n] for n in result["train_history"]) + " |",
          "|---|" + "---|" * len(result["train_history"])]
    longest = max((len(v) for v in result["train_history"].values()), default=0)
    for i in range(longest):
        cells = []
        for rows in result["train_history"].values():
            val = rows[i]["validation"] if i < len(rows) else None
            accs = [val[h]["accuracy"] for h in HEADS if val and val.get(h, {}).get("n")] if val else []
            cells.append(f"{sum(accs) / len(accs):.3f}" if accs else "")
        L.append(f"| {i + 1} | " + " | ".join(cells) + " |")
    L += ["", "## Pipeline check", "", "The earlier CPU smoke test (small subset, random-ish splits) is kept only as a pipeline check in docs/results/ws5-smoke-test.md. Its numbers are not model quality.", "",
          "## Reproduce", "", "See ml/kaggle/README.md. Summary: `python3 ml/kaggle/build_script.py`, run the script on a Kaggle T4 with Internet on, download the output, then "
          "`python3 ml/kaggle/summarize.py --run <output folder> --out docs/results/ws5-surface-model`.", ""]
    args.out.with_suffix(".md").write_text("\n".join(L) + "\n")
    print(f"Wrote {args.out}.md and {args.out}.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
