#!/usr/bin/env python3
"""Reference outputs and a WS17-converter package for a trained checkpoint (WS19).

  python3 tools/mac/checkpoint_parity.py --ml-dir <checkout with ml/ws17/convert.py> --checkpoint ml/runs/x.pt --images DIR --out DIR

Writes OUT/torch_ref.json (PyTorch fp32, normalised per channel exactly as training did, the probabilities the app should see)
and OUT/Ws17.mlpackage (ml/ws17/convert.py: per-channel normalisation inside the model). Run tools/mac/coremlbench and
tools/mac/parity_compare.py on Ws17.mlpackage and on the package ml/convert_coreml.py made from the same checkpoint to see
which conversion matches PyTorch.
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
import torch
from PIL import Image

p = argparse.ArgumentParser()
p.add_argument("--ml-dir", type=Path, required=True)
p.add_argument("--checkpoint", type=Path, required=True)
p.add_argument("--images", type=Path, required=True)
p.add_argument("--out", type=Path, required=True)
a = p.parse_args()
sys.path.insert(0, str(a.ml_dir))
sys.path.insert(0, str(a.ml_dir / "ws17"))
from convert import build  # noqa: E402
from roadnet import BACKBONE, RoadNet  # noqa: E402

a.out.mkdir(parents=True, exist_ok=True)
blob = torch.load(a.checkpoint, map_location="cpu", weights_only=False)
net = RoadNet(pretrained=False, backbone=blob.get("backbone", BACKBONE))
net.load_state_dict(blob["state_dict"])
net.eval()
mean = torch.tensor(blob.get("mean", (0.485, 0.456, 0.406))).view(1, 3, 1, 1)
std = torch.tensor(blob.get("std", (0.229, 0.224, 0.225))).view(1, 3, 1, 1)
refs = {}
with torch.no_grad():
    for png in sorted(a.images.glob("*.png")):
        x = torch.from_numpy(np.asarray(Image.open(png).convert("RGB")).astype(np.float32)).permute(2, 0, 1)[None]
        outs = net((x / 255.0 - mean) / std)
        refs[png.name] = {h: o.softmax(1)[0].double().tolist() for h, o in zip(("material", "friction", "uneven"), outs)}
(a.out / "torch_ref.json").write_text(json.dumps(refs))
build(a.checkpoint, "smoke-test checkpoint, conversion parity only", a.out / "Ws17.mlpackage")
print("wrote", a.out)
