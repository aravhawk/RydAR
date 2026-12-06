#!/usr/bin/env python3
"""Rebuild ios/RydARTests/StatePackFixture.swift's pack: 10 Oklahoma City curves from the OSM records.

  python3 tools/osm/build_state.py OK && python3 tools/osm/make_test_fixture.py
Prints the base64 and sha256 to paste into the Swift file. Needs tools/compact (RYDC writer).
"""

from __future__ import annotations

import base64
import hashlib
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "compact"))
import download  # noqa: E402
import make_packs  # noqa: E402
import rydc  # noqa: E402

records = [
    r for r in make_packs.rydc_records(download.WORK / "records" / "OK.sqlite")
    if 35.46 < r["lat"] < 35.50 and -97.56 < r["lon"] < -97.52 and rydc.can_warn(r) and r["road_name"] and len(r["coordinates"]) < 30
][:10]
out = Path(tempfile.mkdtemp()) / "fixture.rydc"
rydc.build_pack(iter(records), str(out), tol_m=0.5, workers=1)
data = out.read_bytes()
print(len(data), "bytes", hashlib.sha256(data).hexdigest())
print(base64.b64encode(data).decode())
