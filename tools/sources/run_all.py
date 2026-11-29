"""Build and validate every state as its HPMS download finishes. Resumable: a state with a stats file is skipped.

    python3 tools/sources/run_all.py [--states AR TX ...] [--validate] [--wait]

For each state: tools/sources/build.py (records), then tools/sources/validate.py against the OSM records in
$RYDAR_OSM_BASELINE/records (default ~/.capy/work/ws3, built by tools/osm) -> results/<ST>.json.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build  # noqa: E402
import hpms  # noqa: E402
import states  # noqa: E402
import validate  # noqa: E402

BASELINE = Path(os.environ.get("RYDAR_OSM_BASELINE", Path.home() / ".capy" / "work" / "ws3"))


def crs_of(code: str) -> int:
    return validate.CRS_BY_STATE.get(code, 5070)


def run_state(code: str, do_validate: bool) -> None:
    stats = build.build(code)
    print(json.dumps({k: stats[k] for k in ("state", "primary", "curves", "curves_clean", "t_total_s") if k in stats}), flush=True)
    result_path = hpms.WORK / "results" / f"{code}.json"
    if do_validate and not result_path.exists():
        started = time.time()
        result = validate.compare(hpms.WORK / "records" / f"{code}.sqlite", BASELINE / "records" / f"{code}.sqlite", crs_of(code),
                                  stats["primary"], "osm", ("app_eligible_both", "a_eligible_vs_b_all"))
        result["state"] = code
        result_path.parent.mkdir(parents=True, exist_ok=True)
        result_path.write_text(json.dumps(result, indent=1))
        print(f"{code}: validated in {round(time.time() - started)}s", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--states", nargs="*")
    parser.add_argument("--validate", action="store_true")
    parser.add_argument("--wait", action="store_true", help="wait for each state's HPMS download to finish")
    args = parser.parse_args()
    pending = [c.upper() for c in (args.states or states.STATES)]
    while pending:
        ready = [c for c in pending if not args.wait or (hpms.folder(c) / "DONE").exists()]
        if not ready:
            time.sleep(30)
            continue
        code = ready[0]
        pending.remove(code)
        run_state(code, args.validate)
