#!/usr/bin/env python3
"""Convert a ws17 checkpoint to a Core ML package that fixes two problems of ml/convert_coreml.py.

1. Normalization. Core ML's ImageType takes one scale for all channels, and convert_coreml.py used the red
   channel's std (0.229) for all three, while training divided by 0.229, 0.224, 0.225. This module takes
   0..255 RGB pixels and does (x/255 - mean)/std per channel as ordinary layers inside the model.
2. Calibration. The per-head temperature fitted on validation days (ml/ws17/fast_train.py) is applied to the
   logits before the softmax, so the probabilities the app thresholds are the calibrated ones.

The output names and shapes match the shipped package (material 3, friction 5, uneven 4), so the app's loader
and DashHead indices do not change. Conversion runs on Linux with coremltools; running the package needs macOS.

    python3 ml/ws17/convert.py runs/m1.pt out/RoadSurfaceV2.mlpackage --license "cleared data only"
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))


def build(checkpoint: Path, license_note: str, output: Path | None):
    import coremltools as ct
    import torch
    from roadnet import BACKBONE, RoadNet

    blob = torch.load(checkpoint, map_location="cpu", weights_only=False)
    net = RoadNet(pretrained=False, backbone=blob.get("backbone", BACKBONE))
    net.load_state_dict(blob["state_dict"])
    net.eval()
    mean = torch.tensor(blob.get("mean", (0.485, 0.456, 0.406))).view(1, 3, 1, 1)
    std = torch.tensor(blob.get("std", (0.229, 0.224, 0.225))).view(1, 3, 1, 1)
    temps = [float(t) for t in blob.get("temperature", (1.0, 1.0, 1.0))]

    class Deployed(torch.nn.Module):
        def __init__(self) -> None:
            super().__init__()
            self.net = net
            self.register_buffer("scale", 1.0 / (255.0 * std))
            self.register_buffer("bias", -mean / std)

        def forward(self, x: torch.Tensor):
            material, friction, uneven = self.net(x * self.scale + self.bias)
            return (material / temps[0]).softmax(1), (friction / temps[1]).softmax(1), (uneven / temps[2]).softmax(1)

    example = torch.rand(1, 3, 224, 224) * 255
    traced = torch.jit.trace(Deployed().eval(), example)
    mlmodel = ct.convert(
        traced,
        inputs=[ct.ImageType(name="image", shape=example.shape, scale=1.0, bias=[0, 0, 0], color_layout=ct.colorlayout.RGB)],
        outputs=[ct.TensorType(name="material"), ct.TensorType(name="friction"), ct.TensorType(name="uneven")],
        minimum_deployment_target=ct.target.iOS16,
    )
    mlmodel.short_description = f"Road-surface model v2 ({blob.get('backbone')}). Training data: {license_note}. Unvalidated on Arkansas roads."
    mlmodel.user_defined_metadata["backbone"] = str(blob.get("backbone"))
    mlmodel.user_defined_metadata["training_sets"] = " ".join(blob.get("train", []))
    mlmodel.user_defined_metadata["license_note"] = license_note
    mlmodel.user_defined_metadata["temperature"] = ",".join(f"{t:.4f}" for t in temps)
    for key in ("material_labels", "friction_labels", "uneven_labels"):
        mlmodel.user_defined_metadata[key] = ",".join(blob[key])
    if output is not None:
        output.parent.mkdir(parents=True, exist_ok=True)
        mlmodel.save(str(output))
    return mlmodel


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--license", default="unspecified", dest="license_note", help="e.g. 'cleared data only' or 'includes RSCD (CC BY-NC, needs author permission)'")
    args = parser.parse_args()
    build(args.checkpoint, args.license_note, args.output)
    print("Wrote", args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
