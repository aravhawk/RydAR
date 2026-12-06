#!/usr/bin/env python3
"""Runs the fixed parity images through a Core ML package with coremltools, on the Mac, and writes the output probabilities.

  python3 ml/parity/predict_coreml.py --package ios/RydAR/RoadSurface.mlpackage --images ml/parity/images --out build/ws18/coreml/python.json

CPU_ONLY keeps the arithmetic in float32, so this is the reference the simulator run is compared with. The package is
read from the path given, so the same command works for whichever model a branch bundles.
"""
import argparse
import hashlib
import json
from pathlib import Path

import coremltools as ct
import numpy as np
from PIL import Image


def package_digest(package: Path) -> str:
    digest = hashlib.sha256()
    for file in sorted(p for p in package.rglob("*") if p.is_file()):
        digest.update(file.relative_to(package).as_posix().encode())
        digest.update(file.read_bytes())
    return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--package", required=True, type=Path)
    parser.add_argument("--images", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--units", default="CPU_ONLY", choices=["CPU_ONLY", "ALL", "CPU_AND_GPU", "CPU_AND_NE"])
    args = parser.parse_args()

    model = ct.models.MLModel(str(args.package), compute_units=getattr(ct.ComputeUnit, args.units))
    spec = model.get_spec()
    inputs = [i.name for i in spec.description.input]
    outputs = [o.name for o in spec.description.output]
    result = {"package": args.package.as_posix(), "sha256": package_digest(args.package), "compute": args.units,
              "coremltools": ct.__version__, "inputs": inputs, "outputs": outputs, "images": {}}
    for path in sorted(args.images.glob("*.png")):
        prediction = model.predict({inputs[0]: Image.open(path).convert("RGB")})
        result["images"][path.stem] = {name: [float(x) for x in np.asarray(prediction[name]).reshape(-1)] for name in outputs}
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, indent=2) + "\n")
    print(f"{len(result['images'])} images, outputs {outputs}, wrote {args.out}")


if __name__ == "__main__":
    main()
