"""One state, end to end and resumable: OSM baseline records, authoritative records, validation, RYDC pack, cleanup.

    python3 tools/sources/pipeline.py AR TX ...           # sequential, stage markers in $WORK/state/<ST>.json
    python3 tools/sources/pipeline.py ALL --skip-validate

Stages (each skipped when its output exists; delete the output or pass --force to redo):
  osm       tools/osm/build_state.py <ST>  -> ws3/records/<ST>.sqlite        (validation baseline, never shipped here)
  build     tools/sources/build.py <ST>    -> ws10/records/<ST>.sqlite
  validate  tools/sources/validate.py logic -> ws10/results/<ST>.json
  pack      tools/osm/make_packs.py <ST>   -> ws10/packs/rydc/<ST>.rydc
  clean     delete the state's raw downloads (OSM extract, ArcGIS pages, OSM baseline records)
The per-state summary lands in data/sources/results/<ST>.json (committed); records and packs stay in $RYDAR_WS10_WORK.
"""

from __future__ import annotations

import argparse
import json
import os
import resource
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import hpms  # noqa: E402
import states  # noqa: E402

W10 = hpms.WORK
W3 = Path(os.environ.get("RYDAR_OSM_WORK", Path.home() / ".capy" / "work" / "ws3"))
PY = sys.executable
RESULTS = REPO / "data" / "sources" / "results"


def run(cmd: list[str], env: dict | None = None, log: Path | None = None) -> float:
    started = time.time()
    environment = {**os.environ, **(env or {})}
    handle = open(log, "a") if log else None
    result = subprocess.run(cmd, env=environment, stdout=handle or None, stderr=subprocess.STDOUT if handle else None)
    if result.returncode:
        raise RuntimeError(f"{' '.join(cmd)} exited {result.returncode} (see {log})")
    return round(time.time() - started, 1)


def mark(code: str, stage: str, seconds: float) -> None:
    path = W10 / "state" / f"{code}.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    data = json.loads(path.read_text()) if path.exists() else {}
    data[stage] = {"seconds": seconds, "finished": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    path.write_text(json.dumps(data, indent=1))


def pipeline(code: str, do_validate: bool, force: bool, keep_raw: bool, do_pack: bool = True) -> dict:
    log = W10 / "logs" / f"{code}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    osm_env = {"RYDAR_OSM_WORK": str(W3)}
    if do_validate and (force or not (W10 / "results" / f"{code}.json").exists()) and not ((W3 / "records" / f"{code}.sqlite").exists() and (W3 / "records" / f"{code}.stats.json").exists()):
        (W3 / "records" / f"{code}.stats.json").unlink(missing_ok=True)
        mark(code, "osm", run([PY, str(HERE.parent / "osm" / "build_state.py"), code], osm_env, log))
    if force or not (W10 / "records" / f"{code}.stats.json").exists():
        mark(code, "build", run([PY, str(HERE / "build.py"), code] + (["--force"] if force else []), osm_env, log))
    stats = json.loads((W10 / "records" / f"{code}.stats.json").read_text())
    result_path = W10 / "results" / f"{code}.json"
    if do_validate and (force or not result_path.exists()):
        import validate

        started = time.time()
        result = validate.compare(W10 / "records" / f"{code}.sqlite", W3 / "records" / f"{code}.sqlite", validate.CRS_BY_STATE.get(code, 5070),
                                  "authoritative" if stats["primary"] != "hpms" else "hpms", "osm", ("app_eligible_both", "a_eligible_vs_b_all"))
        result["state"] = code
        result["osm_curves_total"] = json.loads((W3 / "records" / f"{code}.stats.json").read_text())["curves"]
        result_path.parent.mkdir(parents=True, exist_ok=True)
        result_path.write_text(json.dumps(result, indent=1))
        mark(code, "validate", round(time.time() - started, 1))
    pack_meta = W10 / "packs" / "rydc" / f"{code}.pack.json"
    if do_pack and (force or not pack_meta.exists()):
        mark(code, "pack", run([PY, str(HERE.parent / "osm" / "make_packs.py"), code, "--jobs", "1", "--force"], {"RYDAR_PACK_WORK": str(W10)}, log))
    import sqlite3

    connection = sqlite3.connect(f"file:{W10 / 'records' / (code + '.sqlite')}?mode=ro", uri=True)
    total, closed, sparse, small, ramp, private = connection.execute(
        "SELECT COUNT(*), SUM(closed_loop), SUM(quality_flags LIKE '%sparse%'), SUM(quality_flags LIKE '%lt50%'), SUM(quality_flags LIKE '%ramp%'), "
        "SUM(LOWER(COALESCE(rd_class, '')) LIKE '%private%') FROM curves").fetchone()
    connection.close()
    flags = {"curves": total, "closed_loop": closed, "sparse_vertices": sparse, "lt50ft": small, "ramp_like": ramp, "private_class": private}
    summary = {"state": code, "build": stats, "flags": flags, "pack": json.loads(pack_meta.read_text()) if pack_meta.exists() else None,
               "validation": json.loads(result_path.read_text()) if result_path.exists() else None,
               "osm_baseline": json.loads((W3 / "records" / f"{code}.stats.json").read_text()) if (W3 / "records" / f"{code}.stats.json").exists() else None,
               "stages": json.loads((W10 / "state" / f"{code}.json").read_text())}
    RESULTS.mkdir(parents=True, exist_ok=True)
    (RESULTS / f"{code}.json").write_text(json.dumps(summary, indent=1))
    if not keep_raw:
        for path in (W3 / "pbf" / f"{states.slug(code)}-latest.osm.pbf", W3 / "records" / f"{code}.sqlite", W3 / "records" / f"{code}.sqlite-journal"):
            path.unlink(missing_ok=True)
        for kind in ("arcgis", "file", "hpms"):
            for folder in (W10 / "sources" / kind).glob(f"{code}*"):
                shutil.rmtree(folder, ignore_errors=True)
    return summary


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="+")
    parser.add_argument("--skip-validate", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--keep-raw", action="store_true")
    parser.add_argument("--skip-pack", action="store_true", help="records and validation only; tools/sources/pack_all.py packs later")
    args = parser.parse_args()
    codes = list(states.STATES) if args.states == ["ALL"] else [s.upper() for s in args.states]
    for code in codes:
        started = time.time()
        try:
            summary = pipeline(code, not args.skip_validate, args.force, args.keep_raw, not args.skip_pack)
            print(f"{code} ok curves={summary['build']['curves']} pack={(summary['pack'] or {}).get('curves')} in {round(time.time() - started)}s", flush=True)
        except Exception as error:  # noqa: BLE001
            print(f"{code} FAILED: {error}", flush=True)
