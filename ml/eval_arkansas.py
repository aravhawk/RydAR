#!/usr/bin/env python3
"""Score a three-head checkpoint on a labeled Arkansas test set.

The test set is a labels.csv in the format ml/labeling/ exports (see
ml/labeling/README.md): image, material, friction, uneven, and optional
group, lighting, weather, camera, road, video, t_sec, lat, lon. Heads left
blank or unknown are skipped for that frame. Images are full frames; they get
the same lower-center crop the phone uses before the network sees them.

Per head: accuracy, macro-F1, expected calibration error (ECE, 15 bins),
confusion matrix, 95 percent cluster-bootstrap intervals (resampling whole
videos or groups, not single frames), and the same numbers for each value of
each condition column (lighting, weather, camera, road).

    python3 ml/eval_arkansas.py --labels ml/data/arkansas/labels.csv \
        --checkpoint ml/runs/multi.pt --out docs/results/arkansas-eval

Writes <out>.md, <out>.json, and <out>.predictions.csv (the prefix is used as given). To score saved
probabilities without a checkpoint, pass --predictions FILE (the CSV written
above). Never train on the frames you score; keep the test drives separate.
"""

from __future__ import annotations

import argparse
import csv
import json
import sys
from pathlib import Path

import numpy as np

import datasets
from labels import HEAD_CLASSES, HEAD_NAMES
from metrics import head_report

CONDITIONS = ("lighting", "weather", "camera", "road")


def sibling(prefix: Path, extension: str) -> Path:
    """prefix + extension. Path.with_suffix would eat a dot inside the prefix name."""
    return prefix.parent / (prefix.name + extension)


def run_checkpoint(checkpoint: Path, samples, device_name: str, batch: int, size: int, transform=None) -> np.ndarray:
    """Return (n, 3 heads concatenated) softmax probabilities, in head order."""
    import torch
    from PIL import Image
    from roadnet import IMAGENET_MEAN, IMAGENET_STD, RoadNet
    from train_multi import pick_device

    device = pick_device(device_name)
    blob = torch.load(checkpoint, map_location="cpu")
    model = RoadNet(pretrained=False)
    model.load_state_dict(blob["state_dict"])
    model.eval().to(device)
    mean = torch.tensor(blob.get("mean", IMAGENET_MEAN)).view(1, 3, 1, 1)
    std = torch.tensor(blob.get("std", IMAGENET_STD)).view(1, 3, 1, 1)

    def load(sample):
        image = Image.open(sample.path).convert("RGB")
        if sample.crop is not None:
            w, h = image.size
            left, top, right, bottom = sample.crop
            image = image.crop((int(left * w), int(top * h), int(right * w), int(bottom * h)))
        image = image.resize((size, size), Image.BILINEAR)
        if transform is not None:
            image = transform(image)
        return torch.from_numpy(np.asarray(image, dtype=np.float32) / 255.0).permute(2, 0, 1)

    out = []
    with torch.no_grad():
        for start in range(0, len(samples), batch):
            x = torch.stack([load(s) for s in samples[start : start + batch]])
            heads = model(((x - mean) / std).to(device))
            out.append(torch.cat([h.softmax(dim=1) for h in heads], dim=1).cpu().numpy())
    return np.concatenate(out)


def split_heads(flat: np.ndarray) -> list[np.ndarray]:
    sizes = [len(c) for c in HEAD_CLASSES]
    edges = np.cumsum([0, *sizes])
    return [flat[:, edges[i] : edges[i + 1]] for i in range(3)]


def write_predictions(path: Path, samples, flat: np.ndarray) -> None:
    columns = [f"p_{HEAD_NAMES[h]}_{name}" for h in range(3) for name in HEAD_CLASSES[h]]
    with path.open("w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["image", *columns])
        for sample, row in zip(samples, flat):
            writer.writerow([sample.path, *[f"{v:.6f}" for v in row]])


def read_predictions(path: Path, samples) -> np.ndarray:
    with path.open(newline="") as handle:
        rows = {row["image"]: row for row in csv.DictReader(handle)}
    columns = [f"p_{HEAD_NAMES[h]}_{name}" for h in range(3) for name in HEAD_CLASSES[h]]
    missing = [s.path for s in samples if s.path not in rows]
    if missing:
        raise SystemExit(f"{len(missing)} labeled images have no predictions, first: {missing[0]}")
    return np.array([[float(rows[s.path][c]) for c in columns] for s in samples])


def evaluate(samples, flat: np.ndarray, resamples: int, cond_resamples: int, min_n: int, seed: int, conditions=CONDITIONS) -> dict:
    probs = split_heads(flat)
    truth = np.array([s.target for s in samples])
    groups = [s.group for s in samples]
    report = {
        "frames": len(samples),
        "groups": len({g for g in groups if g}),
        "overall": {
            HEAD_NAMES[h]: head_report(truth[:, h], probs[h], HEAD_CLASSES[h], groups, resamples, seed) for h in range(3)
        },
        "by_condition": {},
        "min_n_for_condition_claims": min_n,
    }
    for column in conditions:
        values = sorted({s.meta.get(column) for s in samples if s.meta.get(column)})
        if not values:
            continue
        report["by_condition"][column] = {}
        for value in values:
            keep = np.array([s.meta.get(column) == value for s in samples])
            entry = {"frames": int(keep.sum()), "small_sample": bool(keep.sum() < min_n)}
            for h in range(3):
                entry[HEAD_NAMES[h]] = head_report(
                    truth[keep][:, h], probs[h][keep], HEAD_CLASSES[h], [g for g, k in zip(groups, keep) if k], cond_resamples, seed
                )
            report["by_condition"][column][value] = entry
    return report


def fmt(value, ci=None) -> str:
    if value is None or (isinstance(value, float) and value != value):
        return "n/a"
    text = f"{value:.3f}"
    return f"{text} [{ci[0]:.3f}, {ci[1]:.3f}]" if ci else text


def to_markdown(report: dict, title: str, meta: dict) -> str:
    lines = [f"# {title}", ""]
    for key, value in meta.items():
        lines.append(f"- {key}: {value}")
    lines += ["", f"Frames: {report['frames']}. Groups (videos or drives): {report['groups']}. "
              "Intervals are 95% cluster-bootstrap over groups.", ""]
    if report["frames"] < 300 or report["groups"] < 5:
        lines += ["> Small test set: fewer than 300 frames or fewer than 5 groups. "
                  "The intervals are wide and the point numbers should not be quoted as a general result.", ""]
    lines += ["## Overall", "", "| Head | n | Accuracy [95% CI] | Macro-F1 [95% CI] | ECE [95% CI] |", "|---|---|---|---|---|"]
    for name, head in report["overall"].items():
        if not head.get("n"):
            lines.append(f"| {name} | 0 | n/a | n/a | n/a |")
            continue
        ci = head.get("ci95", {})
        lines.append(f"| {name} | {head['n']} | {fmt(head['accuracy'], ci.get('accuracy'))} | "
                     f"{fmt(head['macro_f1'], ci.get('macro_f1'))} | {fmt(head['ece'], ci.get('ece'))} |")
    lines += ["", "Macro-F1 averages over classes with at least one true example. ECE is the gap between "
              "confidence and accuracy (lower is better; 0 is perfectly calibrated).", "", "## Confusion matrices", ""]
    for name, head in report["overall"].items():
        if not head.get("n"):
            continue
        classes = head["classes"]
        lines += [f"### {name} (rows are truth, columns are prediction)", "",
                  "| truth \\ pred | " + " | ".join(classes) + " | support | F1 |", "|---|" + "---|" * (len(classes) + 2)]
        for i, row in enumerate(head["confusion_rows_truth_cols_pred"]):
            lines.append(f"| {classes[i]} | " + " | ".join(str(v) for v in row) + f" | {head['support'][i]} | {head['per_class_f1'][i]:.3f} |")
        lines.append("")
    if report["by_condition"]:
        lines += ["## By condition", "", "Rows with fewer than "
                  f"{report['min_n_for_condition_claims']} frames are marked small and are not evidence of anything.", ""]
        for column, values in report["by_condition"].items():
            lines += [f"### {column}", "", "| Value | frames | material acc | friction acc | uneven acc | material F1 | friction F1 | uneven F1 |",
                      "|---|---|---|---|---|---|---|---|"]
            for value, entry in values.items():
                cells = [fmt(entry[h].get("accuracy"), entry[h].get("ci95", {}).get("accuracy")) if entry[h].get("n") else "n/a" for h in HEAD_NAMES]
                f1s = [fmt(entry[h].get("macro_f1")) if entry[h].get("n") else "n/a" for h in HEAD_NAMES]
                flag = " (small)" if entry["small_sample"] else ""
                lines.append(f"| {value}{flag} | {entry['frames']} | " + " | ".join(cells) + " | " + " | ".join(f1s) + " |")
            lines.append("")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--labels", type=Path, required=True, help="labels.csv or its folder")
    parser.add_argument("--checkpoint", type=Path)
    parser.add_argument("--predictions", type=Path, help="CSV written by an earlier run, instead of a checkpoint")
    parser.add_argument("--out", type=Path, required=True, help="output prefix; writes .md .json .predictions.csv")
    parser.add_argument("--title", default="Arkansas test set evaluation")
    parser.add_argument("--resamples", type=int, default=1000)
    parser.add_argument("--cond-resamples", type=int, default=200)
    parser.add_argument("--min-condition-n", type=int, default=30)
    parser.add_argument("--conditions", default=",".join(CONDITIONS), help="comma-separated manifest columns for the per-condition breakdown")
    parser.add_argument("--device", default="auto")
    parser.add_argument("--batch", type=int, default=32)
    parser.add_argument("--img-size", type=int, default=224)
    parser.add_argument("--seed", type=int, default=17)
    args = parser.parse_args()
    if bool(args.checkpoint) == bool(args.predictions):
        parser.error("pass exactly one of --checkpoint or --predictions")

    samples = datasets.index_manifest(args.labels)
    if not samples:
        print("No labeled frames in the CSV.", file=sys.stderr)
        return 1
    args.out.parent.mkdir(parents=True, exist_ok=True)
    if args.checkpoint:
        flat = run_checkpoint(args.checkpoint, samples, args.device, args.batch, args.img_size)
        write_predictions(sibling(args.out, ".predictions.csv"), samples, flat)
    else:
        flat = read_predictions(args.predictions, samples)
    report = evaluate(samples, flat, args.resamples, args.cond_resamples, args.min_condition_n, args.seed, tuple(c for c in args.conditions.split(",") if c))
    meta = {
        "labels": str(args.labels),
        "checkpoint": str(args.checkpoint or args.predictions),
        "crop": "phone lower-center crop (x 25-75%, y 55-100%) unless the row says crop=none",
        "resamples": args.resamples,
        "seed": args.seed,
    }
    report["meta"] = meta
    sibling(args.out, ".json").write_text(json.dumps(report, indent=2) + "\n")
    sibling(args.out, ".md").write_text(to_markdown(report, args.title, meta))
    print(f"Wrote {args.out}.md and {args.out}.json for {report['frames']} frames")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
