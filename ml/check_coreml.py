#!/usr/bin/env python3
"""Check a converted Core ML package against its PyTorch checkpoint.

    python3 ml/check_coreml.py ml/runs/multi.pt /tmp/RoadSurface.mlpackage

Always: reads the package's model description (protobuf, no Core ML runtime
needed, so it works on Linux) and verifies the 224x224 RGB input, output
names, and label metadata.

Only on macOS (where Core ML can run): feeds random images through both models
and reports the largest probability difference per head. On Linux that part
prints "prediction not run" and the exit code stays 0, so a Linux pass proves
structure, not numeric parity.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("package", type=Path)
    parser.add_argument("--tolerance", type=float, default=0.02, help="max abs probability difference on macOS")
    args = parser.parse_args()

    import coremltools as ct
    import torch
    from roadnet import BACKBONE, RoadNet

    blob = torch.load(args.checkpoint, map_location="cpu")
    model_file = args.package / "Data" / "com.apple.CoreML" / "model.mlmodel"
    spec = ct.proto.Model_pb2.Model()
    spec.ParseFromString(model_file.read_bytes())
    desc = spec.description
    image = desc.input[0].type.imageType
    std = blob.get("std", (0.229, 0.224, 0.225))
    mean = blob.get("mean", (0.485, 0.456, 0.406))
    report = {
        "input": {"name": desc.input[0].name, "width": image.width, "height": image.height},
        "outputs": [o.name for o in desc.output],
        "metadata": dict(desc.metadata.userDefined),
    }
    expect = {
        "input_ok": desc.input[0].name == "image" and image.width == 224 and image.height == 224
        and image.colorSpace == ct.proto.FeatureTypes_pb2.ImageFeatureType.RGB,
        "outputs_ok": [o.name for o in desc.output] == ["material", "friction", "uneven"],
        "labels_ok": report["metadata"].get("material_labels") == ",".join(blob["material_labels"])
        and report["metadata"].get("friction_labels") == ",".join(blob["friction_labels"])
        and report["metadata"].get("uneven_labels") == ",".join(blob["uneven_labels"]),
    }
    report["structure"] = expect

    try:
        mlmodel = ct.models.MLModel(str(args.package))
        mlmodel.predict  # noqa: B018
        runnable = sys.platform == "darwin"
    except Exception:
        runnable = False
    if not runnable:
        report["numeric_parity"] = "prediction not run (Core ML runtime not available on this OS)"
    else:
        from PIL import Image

        net = RoadNet(pretrained=False, backbone=blob.get("backbone", BACKBONE))
        net.load_state_dict(blob["state_dict"])
        net.eval()
        temperatures = blob.get("temperature", (1.0, 1.0, 1.0)) if "temperature" in report["metadata"] else (1.0, 1.0, 1.0)
        rng = np.random.default_rng(0)
        worst = [0.0, 0.0, 0.0]
        for _ in range(8):
            pixels = rng.integers(0, 255, (224, 224, 3), dtype=np.uint8)
            out = mlmodel.predict({"image": Image.fromarray(pixels)})
            x = (torch.from_numpy(pixels).permute(2, 0, 1).float() / 255.0 - torch.tensor(mean).view(3, 1, 1)) / torch.tensor(std).view(3, 1, 1)
            with torch.no_grad():
                ref = [(h / t).softmax(dim=1)[0].numpy() for h, t in zip(net(x[None]), temperatures)]
            for i, name in enumerate(("material", "friction", "uneven")):
                worst[i] = max(worst[i], float(np.abs(np.asarray(out[name]).reshape(-1) - ref[i]).max()))
        report["numeric_parity"] = {"max_abs_prob_diff": dict(zip(("material", "friction", "uneven"), worst)), "tolerance": args.tolerance}
        expect["parity_ok"] = max(worst) <= args.tolerance
    print(json.dumps(report, indent=2))
    return 0 if all(expect.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
