"""One state, end to end and resumable: conflated union records, validation, RYDC pack, cleanup.

    python3 tools/sources/pipeline.py AR TX ...           # sequential, stage markers in $WORK/state/<ST>.json
    python3 tools/sources/pipeline.py ALL --skip-validate

Stages (each skipped when its output exists; delete the output or pass --force to redo):
  build     tools/sources/build.py <ST>    -> ws10/records/<ST>.sqlite   (official + OSM/HPMS/other layers conflated, see fill.conflate)
  validate  union vs the state's single-source records (<ST>-single.sqlite) and, with --osm-ref, vs an OSM-only baseline
            built by tools/osm/build_state.py (ws3/records, never shipped) -> ws10/results/<ST>.json
  pack      tools/osm/make_packs.py <ST>   -> ws10/packs/rydc/<ST>.rydc
  clean     delete the state's raw downloads (OSM extract, ArcGIS pages, OSM baseline records)
The per-state summary lands in data/sources/results/<ST>.json (committed); the older single-source summaries are in results-single/.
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


def pipeline(code: str, do_validate: bool, force: bool, keep_raw: bool, do_pack: bool = True, osm_ref: bool = False) -> dict:
    log = W10 / "logs" / f"{code}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    osm_env = {"RYDAR_OSM_WORK": str(W3)}
    if force or not (W10 / "records" / f"{code}.stats.json").exists():
        started = time.time()
        run([PY, str(HERE / "build.py"), code] + (["--force"] if force else []), osm_env, log)
        mark(code, "build", round(time.time() - started, 1))
    stats = json.loads((W10 / "records" / f"{code}.stats.json").read_text())
    result_path = W10 / "results" / f"{code}.json"
    if do_validate and (force or not result_path.exists()):
        import validate

        started = time.time()
        crs = validate.CRS_BY_STATE.get(code, 5070)
        result = {"state": code}
        single = W10 / "records" / f"{code}-single.sqlite"
        if single.exists():
            result["union_vs_single_source"] = validate.compare(single, W10 / "records" / f"{code}.sqlite", crs, "single", "union", ("app_eligible_both",))
        if osm_ref:
            if not (W3 / "records" / f"{code}.sqlite").exists() or not (W3 / "records" / f"{code}.stats.json").exists():
                (W3 / "records" / f"{code}.stats.json").unlink(missing_ok=True)
                run([PY, str(HERE.parent / "osm" / "build_state.py"), code], osm_env, log)
            result["union_vs_osm"] = validate.compare(W3 / "records" / f"{code}.sqlite", W10 / "records" / f"{code}.sqlite", crs, "osm", "union", ("app_eligible_both", "a_eligible_vs_b_all"))
            result["osm_curves_total"] = json.loads((W3 / "records" / f"{code}.stats.json").read_text())["curves"]
        result_path.parent.mkdir(parents=True, exist_ok=True)
        result_path.write_text(json.dumps(result, indent=1))
        mark(code, "validate", round(time.time() - started, 1))
    pack_meta = W10 / "packs" / "rydc" / f"{code}.pack.json"
    pack_fresh = pack_meta.exists() and json.loads(pack_meta.read_text()).get("extract_sha256") == stats.get("extract_sha256")
    if do_pack and (force or not pack_fresh):
        mark(code, "pack", run([PY, str(HERE.parent / "osm" / "make_packs.py"), code, "--jobs", "1", "--force"], {"RYDAR_PACK_WORK": str(W10)}, log))
    import sqlite3

    import validate

    connection = sqlite3.connect(f"file:{W10 / 'records' / (code + '.sqlite')}?mode=ro", uri=True)
    total, closed, sparse, small, ramp, private, known = connection.execute(
        "SELECT COUNT(*), SUM(closed_loop), SUM(quality_flags LIKE '%sparse%'), SUM(quality_flags LIKE '%lt50%'), SUM(quality_flags LIKE '%ramp%'), "
        "SUM(LOWER(COALESCE(rd_class, '')) LIKE '%private%'), SUM(LOWER(COALESCE(surface, 'unknown')) NOT IN ('unknown', '')) FROM curves").fetchone()
    warnable = connection.execute(f"SELECT COUNT(*), SUM({validate.WARNABLE_SQL}) FROM curves").fetchone()[1]
    by_source = {src: {"curves": n, "warnable": int(w or 0)} for src, n, w in connection.execute(
        f"SELECT e.source, COUNT(*), SUM({validate.WARNABLE_SQL}) FROM curves c JOIN curve_extra e ON e.id = c.id GROUP BY e.source")}
    connection.close()
    flags = {"warnable": int(warnable or 0), "warnable_by_source": by_source, "curves": total, "closed_loop": closed, "sparse_vertices": sparse, "lt50ft": small, "ramp_like": ramp, "private_class": private,
             "surface_known_share_pct": round(100 * known / max(total, 1), 2)}
    single_db = W10 / "records" / f"{code}-single.sqlite"
    single_warnable = None
    if single_db.exists():
        connection = sqlite3.connect(f"file:{single_db}?mode=ro", uri=True)
        single_warnable = int(connection.execute(f"SELECT SUM({validate.WARNABLE_SQL}) FROM curves").fetchone()[0] or 0)
        connection.close()
    flags["single_source_warnable"] = single_warnable
    single_summary = REPO / "data" / "sources" / "results-single" / f"{code}.json"
    summary = {"state": code, "build": stats, "flags": flags, "pack": json.loads(pack_meta.read_text()) if pack_meta.exists() and pack_fresh else None,
               
               "validation": json.loads(result_path.read_text()) if result_path.exists() else None,
               "single_source": json.loads(single_summary.read_text()) if single_summary.exists() else None,
               "stages": json.loads((W10 / "state" / f"{code}.json").read_text())}
    inventory = W10 / "results" / f"{code}.inventory.json"
    if inventory.exists() and inventory.stat().st_mtime >= (W10 / "records" / f"{code}.sqlite").stat().st_mtime:
        summary["curve_inventory"] = json.loads(inventory.read_text())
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
    parser.add_argument("--osm-ref", action="store_true", help="also validate against an OSM-only baseline (extra build per state)")
    parser.add_argument("--skip-pack", action="store_true", help="records and validation only; tools/sources/pack_all.py packs later")
    args = parser.parse_args()
    codes = list(states.STATES) if args.states == ["ALL"] else [s.upper() for s in args.states]
    for code in codes:
        started = time.time()
        try:
            summary = pipeline(code, not args.skip_validate, args.force, args.keep_raw, not args.skip_pack, args.osm_ref)
            print(f"{code} ok curves={summary['build']['curves']} pack={(summary['pack'] or {}).get('curves')} in {round(time.time() - started)}s", flush=True)
        except Exception as error:  # noqa: BLE001
            print(f"{code} FAILED: {error}", flush=True)
