#!/usr/bin/env python3
"""Run the advisory-sign validator on the public OpenStreetMap Arkansas advisory nodes and merge the result into
docs/results/ws2-radius-accuracy.json (section "osm_validation").

    python3 tools/tests/osm_validation_results.py

Indicative only: volunteer-mapped signs, not field-verified, mixed sign types, distance-only matching.
"""
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "advisory_validation"))
sys.path.insert(0, str(HERE))

import validate as av  # noqa: E402
from sensitivity_eval import merge_json  # noqa: E402

CSV = ROOT / "tools" / "advisory_validation" / "data" / "osm_arkansas_advisory.csv"
DB = ROOT / "ios" / "RydAR" / "curves.sqlite"


def main():
    out = {}
    for label, only in (("all_osm_advisory_nodes", ""), ("curve_warning_signs_only (traffic_sign has W1-1..W1-5)", "W1-[1-5]")):
        for d in (30, 60, 100):
            rows, summary = av.validate(CSV, DB, only_notes=only, max_dist_m=float(d))
            summary.pop("note", None)
            summary["max_dist_m"] = d
            out[f"{label} @ {d} m"] = summary
    cmd = "python3 tools/tests/osm_validation_results.py  (equivalent to validate.py tools/advisory_validation/data/osm_arkansas_advisory.csv --max-dist {30,60,100} [--only-notes 'W1-[1-5]'])"
    merge_json("osm_validation", out, dict(command=cmd, seconds=0))
    print(json.dumps({k: (v["matched"], v["ambiguous"], v["no_match"]) for k, v in out.items()}, indent=1))


if __name__ == "__main__":
    main()
