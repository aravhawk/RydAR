#!/usr/bin/env python3
"""Collect the smoke-test outputs into docs/results/ws5-smoke-test.{md,json}.

    python3 ml/summarize_smoke.py --runs ml/runs/smoke --out docs/results/ws5-smoke-test

Reads only files ml/smoke_test.sh wrote. It adds no number of its own: every
value in the tables is copied from a run's metrics or evaluation JSON.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

RUNS = (
    ("r1_rscd_noaug", "RSCD only, no augmentation"),
    ("r2_rscd_strongaug", "RSCD only, strong augmentation"),
    ("r3_rscd_rtk_strongaug", "RSCD + RTK (balanced sampling), strong augmentation"),
)


def load(path: Path):
    return json.loads(path.read_text()) if path.exists() else None


def f(value, digits=3):
    return "n/a" if value is None else f"{value:.{digits}f}"


def ci(entry, key):
    interval = (entry or {}).get("ci95", {}).get(key)
    return f"[{interval[0]:.3f}, {interval[1]:.3f}]" if interval else ""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--runs", type=Path, default=Path("ml/runs/smoke"))
    parser.add_argument("--out", type=Path, default=Path("docs/results/ws5-smoke-test"))
    args = parser.parse_args()
    runs_dir = args.runs

    result = {
        "label": "SMOKE TEST. Small RSCD subset, 5 epochs, CPU. Not model quality. Not Arkansas.",
        "data_summary": load(runs_dir / "data_summary.json"),
        "fetch_rscd": {k: v for k, v in (load(runs_dir / "fetch_rscd.json") or {}).items() if k != "per_class"},
        "unit_tests": (runs_dir / "unittest.txt").read_text().split() if (runs_dir / "unittest.txt").exists() else None,
        "timings": (runs_dir / "timings.txt").read_text().splitlines() if (runs_dir / "timings.txt").exists() else None,
        "coreml_check": load(runs_dir / "coreml_check.json"),
        "corruptions": load(runs_dir / "corruptions.json"),
        "runs": {},
    }
    for name, title in RUNS:
        metrics = load(runs_dir / f"{name}.metrics.json")
        if not metrics:
            continue
        last = metrics["epochs"][-1]
        result["runs"][name] = {
            "title": title,
            "train_images": metrics["train"],
            "validation_images": metrics["validation"],
            "epochs": metrics["args"]["epochs"],
            "device": metrics["device"],
            "train_seconds": metrics["train_seconds"],
            "loss_per_epoch": [e["loss"] for e in metrics["epochs"]],
            "last_epoch_validation_by_dataset": {k: v for k, v in last["validation"].items() if k != "all"},
            "last_epoch_zero_shot_or_eval_only_rtk": last.get("eval_only", {}).get("rtk"),
            "rtk_heldout_checkpoint_eval": load(runs_dir / f"{name}.eval.json"),
            "rtk_all_zero_shot_checkpoint_eval": load(runs_dir / f"{name}.rtk_all.eval.json"),
        }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.with_suffix(".json").write_text(json.dumps(result, indent=2) + "\n")

    lines = ["# WS5 pipeline check: smoke-test results (not model quality)", "",
             "> **These are smoke-test numbers.** The point is to show that the pipeline (dataset registry, masked "
             "loss, augmentation, training, Arkansas-format evaluation, Core ML conversion) runs end to end. "
             "Each run trains a tiny subset for 5 epochs on a CPU. None of it is Arkansas accuracy, and none of it "
             "predicts what a full run on a Mac would reach. RTK is Brazilian daytime imagery, not Arkansas.", ""]
    for name, run in result["runs"].items():
        lines += [f"## {name}: {run['title']}", "",
                  f"Train images {run['train_images']}, validation images {run['validation_images']}, "
                  f"{run['epochs']} epochs on {run['device']}, {run['train_seconds']} s.", ""]
        lines += ["Last-epoch validation (RSCD cut is random inside a class folder and can leak between neighboring "
                  "frames, so it is optimistic; RTK cut is whole 50-frame blocks):", "",
                  "| Dataset | material acc | friction acc | uneven acc |", "|---|---|---|---|"]
        for dataset, heads in run["last_epoch_validation_by_dataset"].items():
            lines.append(f"| {dataset} | " + " | ".join(
                f"{f(heads[h].get('accuracy'))} (n={heads[h].get('n', 0)})" for h in ("material", "friction", "uneven")) + " |")
        for key, label in (("rtk_heldout_checkpoint_eval", "RTK held-out blocks (the same 151 frames for every run)"),
                           ("rtk_all_zero_shot_checkpoint_eval", "All 701 RTK frames, model never saw RTK (zero-shot)")):
            report = run.get(key)
            if not report:
                continue
            entry = report["overall"]["material"]
            lines += ["", f"{label}, material head, saved checkpoint, `eval_arkansas.py`: n={entry['n']}, "
                      f"accuracy {f(entry['accuracy'])} {ci(entry, 'accuracy')}, macro-F1 {f(entry['macro_f1'])} "
                      f"{ci(entry, 'macro_f1')}, ECE {f(entry['ece'])} {ci(entry, 'ece')}. "
                      f"Groups: {report['groups']}."]
        lines.append("")
    corruptions = result["corruptions"]
    if corruptions:
        names = list(corruptions["checkpoints"])
        lines += ["## Synthetic corruption check (r1 vs r2)", "",
                  f"{corruptions['label']} {corruptions['images']} held-out RSCD images, one ml/augment.py op at strength "
                  f"{corruptions['strength']}, seed {corruptions['seed']}. Mean of the three head accuracies. "
                  "r2 trained with the same augmenter, so it is favored by construction.", "",
                  "| Condition | " + " | ".join(Path(n).stem for n in names) + " | r2 minus r1 |", "|---|" + "---|" * (len(names) + 1)]
        for condition in corruptions["checkpoints"][names[0]]:
            means = [sum(corruptions["checkpoints"][n][condition].values()) / 3 for n in names]
            lines.append(f"| {condition} | " + " | ".join(f"{m:.3f}" for m in means) + f" | {means[-1] - means[0]:+.3f} |")
        lines.append("")
    check = result["coreml_check"]
    if check:
        lines += ["## Core ML conversion", "", "Structure check of the converted package (`ml/check_coreml.py`): "
                  f"{json.dumps(check['structure'])}. Numeric parity: {check['numeric_parity']}", ""]
    first = next(iter(result["runs"].values()), None)
    metrics = load(runs_dir / f"{next(iter(result['runs']), 'none')}.metrics.json") or {}
    lines += ["## Reading these numbers", "",
              "- RSCD validation is a random cut inside each class folder; neighboring frames can sit on both sides, so it overstates accuracy on new roads.",
              "- The RTK held-out frames are whole 50-frame blocks, but they come from the same few drives as the RTK frames r3 trained on. r3's high score there says the pipeline learns RTK. It is not evidence about other roads.",
              "- r1 and r2 never saw RTK, so their RTK numbers are a cross-dataset check (a different country, camera, and label source). The RTK label here is derived from a segmentation mask inside the phone's crop (see `index_rtk`), not a human crop label.",
              "- Only the material head can be scored on RTK; it has no friction or unevenness labels.",
              "- 5 epochs on 4,050 images is far too short for strong augmentation to pay off; r2 gives up clean accuracy it might recover with a full run. That is untested here.",
              "- Intervals are cluster-bootstrap over groups; with 4 groups they are very wide.", "",
              "## Environment and reproduction", "",
              f"torch {metrics.get('torch', '?')} on {metrics.get('platform', '?')}.", "",
              "```bash",
              "python3 -m venv .venv && source .venv/bin/activate && pip install -r ml/requirements.txt",
              "DEVICE=cpu EPOCHS=5 bash ml/smoke_test.sh            # fetches data, trains r1-r3, evaluates, converts",
              "python3 ml/summarize_smoke.py                        # rewrites docs/results/ws5-smoke-test.md and .json",
              "python3 ml/augment_grid.py --images ml/data/rscd --out docs/results/ws5-augmentation-grid.png --rows 3",
              "```", "",
              "Per-run commands are in `ml/smoke_test.sh`. Per-dataset licenses are in `docs/results/ws5-dataset-licenses.md`.", ""]
    args.out.with_suffix(".md").write_text("\n".join(lines) + "\n")
    print(f"Wrote {args.out}.md and {args.out}.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
