#!/usr/bin/env python3
"""Compares Core ML outputs from two runs of the same fixed images and writes a small report.

  python3 ml/parity/compare.py --reference build/ws18/coreml/python.json --candidate build/ws18/coreml/sim-cpu.json \
      --candidate build/ws18/coreml/sim-all.json --tolerance 0.02 --out build/ws18/coreml/report.json

Exit code 1 when any head differs by more than the tolerance (maximum absolute probability difference) or the argmax
changes on an image whose reference top probability beats the runner-up by more than 0.1.
"""
import argparse
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference", required=True, type=Path)
    parser.add_argument("--candidate", action="append", required=True, type=Path)
    parser.add_argument("--tolerance", type=float, default=0.02)
    parser.add_argument("--all-units-tolerance", type=float, default=0.05)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()

    reference = json.loads(args.reference.read_text())
    report = {"reference": args.reference.as_posix(), "reference_compute": reference.get("compute"), "model_sha256": reference.get("sha256"),
              "images": len(reference["images"]), "runs": []}
    failed = False
    for candidate_path in args.candidate:
        candidate = json.loads(candidate_path.read_text())
        compute = candidate.get("compute", "?")
        limit = args.tolerance if compute == "cpuOnly" else args.all_units_tolerance
        worst = {}
        flips = []
        for name, heads in reference["images"].items():
            other = candidate["images"].get(name)
            if other is None:
                failed = True
                flips.append(f"{name}: missing from candidate")
                continue
            for head, values in heads.items():
                diff = max(abs(a - b) for a, b in zip(values, other[head]))
                worst[head] = max(worst.get(head, 0.0), diff)
                ranked = sorted(values, reverse=True)
                margin = ranked[0] - (ranked[1] if len(ranked) > 1 else 0)
                if values.index(max(values)) != other[head].index(max(other[head])) and margin > 0.1:
                    flips.append(f"{name}/{head}: argmax changed with margin {margin:.2f}")
        ok = all(v <= limit for v in worst.values()) and not flips
        failed |= not ok
        report["runs"].append({"candidate": candidate_path.as_posix(), "compute": compute, "tolerance": limit, "max_abs_diff": worst, "argmax_flips": flips, "pass": ok})
        print(f"{candidate_path.name} ({compute}): max abs diff {worst} limit {limit} -> {'PASS' if ok else 'FAIL'} {flips}")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    raise SystemExit(1 if failed else 0)


if __name__ == "__main__":
    main()
