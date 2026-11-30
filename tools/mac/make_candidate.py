#!/usr/bin/env python3
"""Build a dash-model CANDIDATE package with RANDOM weights to test the conversion path on Apple silicon (WS19).

No trained checkpoint for the WS17 model is in the repository, so this cannot say anything about accuracy. It
answers: does the WS17 architecture (RoadNet on a MobileNetV4 trunk, ml/ws17/convert.py normalization and temperature)
convert, run on every compute unit, place on the Neural Engine, and match PyTorch numerically. The BatchNorm statistics
are populated from random batches and the head weights are scaled so the softmax is not flat.

  python3 tools/mac/make_candidate.py --ml-dir <checkout with ml/ws17/convert.py> --backbone NAME --out DIR --images DIR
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
p.add_argument("--backbone", default="mobilenetv4_conv_small.e2400_r224_in1k")
p.add_argument("--out", type=Path, required=True)
p.add_argument("--images", type=Path, required=True)
p.add_argument("--temperature", type=float, nargs=3, default=(1.3, 1.1, 1.2))
a = p.parse_args()
sys.path.insert(0, str(a.ml_dir))
sys.path.insert(0, str(a.ml_dir / "ws17"))
from convert import build  # noqa: E402
from labels import FRICTION, MATERIAL, UNEVEN  # noqa: E402
from roadnet import RoadNet  # noqa: E402

torch.manual_seed(19)
net = RoadNet(pretrained=False, backbone=a.backbone)
net.train()
with torch.no_grad():
    for _ in range(6):
        net(torch.randn(16, 3, 224, 224))
    for head in (net.material, net.friction, net.uneven):
        head.weight.mul_(6.0)
net.eval()
mean, std = (0.485, 0.456, 0.406), (0.229, 0.224, 0.225)
ckpt = a.out / "random.pt"
a.out.mkdir(parents=True, exist_ok=True)
torch.save({"state_dict": net.state_dict(), "backbone": a.backbone, "mean": mean, "std": std, "temperature": list(a.temperature),
            "material_labels": list(MATERIAL), "friction_labels": list(FRICTION), "uneven_labels": list(UNEVEN), "train": ["random-weights-conversion-test"]}, ckpt)
build(ckpt, "random weights, conversion test only", a.out / "Candidate.mlpackage")

m, s = torch.tensor(mean).view(1, 3, 1, 1), torch.tensor(std).view(1, 3, 1, 1)
refs = {}
with torch.no_grad():
    for png in sorted(a.images.glob("*.png")):
        x = torch.from_numpy(np.asarray(Image.open(png).convert("RGB")).astype(np.float32)).permute(2, 0, 1)[None]
        outs = net((x / 255.0 - m) / s)
        refs[png.name] = {h: (o / t).softmax(1)[0].double().tolist() for h, o, t in zip(("material", "friction", "uneven"), outs, a.temperature)}
(a.out / "torch_ref.json").write_text(json.dumps(refs))
print("wrote", a.out / "Candidate.mlpackage", "and torch_ref.json for", len(refs), "images")
