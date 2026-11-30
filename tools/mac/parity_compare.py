#!/usr/bin/env python3
"""Numeric parity of Core ML outputs (from tools/mac/coremlbench) against PyTorch references (WS19).

  python3 tools/mac/parity_compare.py --images DIR --bench result.json --out report.json \
      [--package ios/RydAR/RoadSurface.mlpackage --coreml-ref ml/coreml_ref.py] [--torch-ref ref_outputs.json]

--coreml-ref (WS17's ml/coreml_ref.py) evaluates the shipped package's own MIL ops with torch in fp32, so the shipped
model, whose checkpoint is not in the repository, still has a PyTorch-side reference. --torch-ref is a JSON file of
{image: {material|friction|uneven: [probabilities]}} written by tools/mac/make_candidate.py from the PyTorch module the
package was converted from. Core ML units differ from either by fp16 rounding and the accelerator's op implementations.
"""
import argparse
import importlib.util
import json
from pathlib import Path

import numpy as np

parser = argparse.ArgumentParser()
parser.add_argument("--images", type=Path, required=True)
parser.add_argument("--bench", type=Path, required=True)
parser.add_argument("--package", type=Path)
parser.add_argument("--coreml-ref", type=Path)
parser.add_argument("--torch-ref", type=Path)
parser.add_argument("--out", type=Path, required=True)
args = parser.parse_args()
heads = ("material", "friction", "uneven")
bench = json.loads(args.bench.read_text())
references = {}

if args.coreml_ref:
    import torch
    from PIL import Image

    spec = importlib.util.spec_from_file_location("coreml_ref", args.coreml_ref)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    ref = mod.CoreMLRef(args.package)
    out = {}
    for png in sorted(args.images.glob("*.png")):
        x = torch.from_numpy(np.asarray(Image.open(png).convert("RGB")).astype(np.float32)).permute(2, 0, 1)[None]
        out[png.name] = {h: o[0].numpy().astype(float).tolist() for h, o in zip(heads, ref(x))}
    references["coreml_ref_fp32_torch_eval_of_package"] = out
if args.torch_ref:
    references["pytorch_module_fp32"] = json.loads(args.torch_ref.read_text())


def compare(ref, cand):
    worst = {h: 0.0 for h in heads}
    flips = []
    for name, r in ref.items():
        for h in heads:
            a, b = np.array(r[h]), np.array(cand[name][h])
            worst[h] = max(worst[h], float(np.abs(a - b).max()))
            if a.argmax() != b.argmax():
                s = np.sort(a)[::-1]
                flips.append({"image": name, "head": h, "ref_margin": round(float(s[0] - s[1]), 4)})
    return {"max_abs_prob_diff": {h: round(v, 6) for h, v in worst.items()}, "argmax_flips": flips}


report = {"images": len(next(iter(references.values()))), "references": list(references), "per_compute_unit": {}}
for unit, cand in bench["outputs"].items():
    report["per_compute_unit"][unit] = {name: compare(ref, cand) for name, ref in references.items()}
    print(unit, {k: (v["max_abs_prob_diff"], len(v["argmax_flips"])) for k, v in report["per_compute_unit"][unit].items()})
if len(references) == 2:
    a, b = references.values()
    report["reference_vs_reference"] = compare(a, b)
args.out.parent.mkdir(parents=True, exist_ok=True)
args.out.write_text(json.dumps(report, indent=2) + "\n")
