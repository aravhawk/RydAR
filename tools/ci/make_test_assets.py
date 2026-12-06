#!/usr/bin/env python3
"""Builds the small assets the simulator jobs need, from fixtures that are already committed.

  python3 tools/ci/make_test_assets.py --rydu ios/RydAR/us.rydu --statepack-dir build/ws18/statepack

--rydu          the 40-curve DC and RI RYDU file (ios/RydAR/us.rydu is git-ignored; the real one is 130 MB and not in git)
--statepack-dir manifest.json and OK.rydc: a one-state pack of 10 Oklahoma City curves, served over https by serve_statepacks.py
"""
import argparse
import hashlib
import json
from pathlib import Path

import fixture_data


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--rydu", type=Path)
    parser.add_argument("--statepack-dir", type=Path)
    args = parser.parse_args()
    if args.rydu:
        data = fixture_data.rydu_mini()
        args.rydu.write_bytes(data)
        print(f"{args.rydu}: {len(data)} bytes, sha256 {hashlib.sha256(data).hexdigest()}")
    if args.statepack_dir:
        args.statepack_dir.mkdir(parents=True, exist_ok=True)
        pack = fixture_data.oklahoma_pack_bytes()
        (args.statepack_dir / "OK.rydc").write_bytes(pack)
        outline = [[-103.0, 33.6, -94.4, 33.6, -94.4, 37.0, -103.0, 37.0, -103.0, 33.6]]
        manifest = {"version": 1, "generated": "2026-11-30", "packs": [{
            "code": "OK", "name": "Oklahoma", "curves": 10, "bytes": len(pack), "sha256": hashlib.sha256(pack).hexdigest(),
            "url": "OK.rydc", "format": "rydc", "source_extract_date": "2026-11-28", "outline": outline}]}
        (args.statepack_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        print(f"{args.statepack_dir}: OK.rydc {len(pack)} bytes, sha256 {manifest['packs'][0]['sha256']}")


if __name__ == "__main__":
    main()
