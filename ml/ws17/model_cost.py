#!/usr/bin/env python3
"""Cost of a backbone as a three-head RoadNet: parameters, FLOPs at 224, Core ML package size, and a CPU latency
proxy. On-device latency (Neural Engine) is not measurable here: the latency column is single-image PyTorch on
this machine's CPU and only ranks models against each other.

    python3 ml/ws17/model_cost.py --backbone mobilenetv4_conv_small.e2400_r224_in1k [--backbone ...] --out cost.json
"""

from __future__ import annotations

import argparse
import json
import os
import statistics
import sys
import tempfile
import time
from pathlib import Path

ML = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ML))
sys.path.insert(0, str(Path(__file__).resolve().parent))


def cost(backbone: str) -> dict:
    import torch
    from torch.utils.flop_counter import FlopCounterMode

    from roadnet import RoadNet

    net = RoadNet(pretrained=False, backbone=backbone).eval()
    x = torch.rand(1, 3, 224, 224)
    out = {"backbone": backbone, "params_m": round(sum(p.numel() for p in net.parameters()) / 1e6, 2)}
    with torch.no_grad(), FlopCounterMode(display=False) as flops:
        net(x)
    out["gflops_224"] = round(flops.get_total_flops() / 2e9, 3)
    torch.set_num_threads(1)
    with torch.no_grad():
        for _ in range(3):
            net(x)
        times = []
        for _ in range(25):
            start = time.perf_counter()
            net(x)
            times.append((time.perf_counter() - start) * 1000)
    out["cpu_ms_1thread_median"] = round(statistics.median(times), 1)
    try:
        import coremltools as ct

        from convert import build

        with tempfile.TemporaryDirectory() as tmp:
            ckpt = Path(tmp) / "m.pt"
            torch.save({"state_dict": net.state_dict(), "backbone": backbone, "material_labels": ["paved", "unpaved", "cant_tell"],
                        "friction_labels": ["dry", "wet", "water", "snow_ice", "cant_tell"], "uneven_labels": ["smooth", "slight", "severe", "cant_tell"]}, ckpt)
            package = Path(tmp) / "m.mlpackage"
            build(ckpt, "size probe", package)
            size = sum(f.stat().st_size for f in package.rglob("*") if f.is_file())
            out["coreml_fp16_mb"] = round(size / 1e6, 2)
    except Exception as error:  # noqa: BLE001
        out["coreml_error"] = f"{type(error).__name__}: {str(error)[:160]}"
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--backbone", action="append", required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    rows = []
    for name in args.backbone:
        try:
            rows.append(cost(name))
        except Exception as error:  # noqa: BLE001
            rows.append({"backbone": name, "error": f"{type(error).__name__}: {str(error)[:160]}"})
        print(rows[-1], flush=True)
    args.out.write_text(json.dumps(rows, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
