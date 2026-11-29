"""Build one state's curve records from its chosen road source, with documented fallbacks.

    python3 tools/sources/build.py AR                 # source per data/sources/sources.json (default: hpms + osm fills)
    python3 tools/sources/build.py ALL                # every state, sequential, resumable (skips states with a stats file)
    python3 tools/sources/build.py TX --force

data/sources/sources.json: {"<ST>": {"primary": {"type": "hpms" | "arcgis" | "file" | "osm", ...},
                                     "surface_donors": ["osm"], "class_surface": true, "gap_geometry": "auto" | "osm" | null}}
A state with no entry gets the default: primary hpms, surface from OSM tags, FHWA functional classes 1-4 paved by class,
and OSM ways added only when HPMS carries almost no local roads (local share below LOCAL_SHARE_MIN, auto decision).
Every fallback is counted in <ST>.stats.json. Records go to $RYDAR_WS10_WORK/records/<ST>.sqlite.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

import numpy as np
import shapely

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import hpms  # noqa: E402  (sets the work directory)

os.environ.setdefault("RYDAR_OSM_WORK", str(hpms.WORK))
import adapters  # noqa: E402
import build_state  # noqa: E402
import download  # noqa: E402
import fill  # noqa: E402
import states  # noqa: E402

REPO = HERE.parents[1]
CONFIG = REPO / "data" / "sources" / "sources.json"
LOCAL_SHARE_MIN = 0.25
DEFAULT = {"primary": {"type": "hpms"}, "surface_donors": ["osm"], "class_surface": True, "gap_geometry": "auto"}


def km(frame) -> float:
    return float(shapely.length(frame.to_crs(fill.METRIC).geometry.values).sum() / 1000)


def surface_share(frame) -> dict:
    lengths = shapely.length(frame.to_crs(fill.METRIC).geometry.values)
    total = float(lengths.sum()) or 1.0
    return {kind: round(100 * float(lengths[(frame["surface_class"] == kind).values].sum()) / total, 2) for kind in ("paved", "unpaved", "unknown")}


def source_config(code: str) -> dict:
    table = json.loads(CONFIG.read_text()) if CONFIG.exists() else {}
    return {**DEFAULT, **table.get(code, {})}


def build(code: str, force: bool = False) -> dict:
    out_dir = hpms.WORK / "records"
    stats_file = out_dir / f"{code}.stats.json"
    if stats_file.exists() and not force:
        return json.loads(stats_file.read_text())
    t0 = time.time()
    cfg = source_config(code)
    primary_cfg = cfg["primary"]
    stats = {"state": code, "primary": primary_cfg["type"] if primary_cfg["type"] in ("hpms", "osm") else primary_cfg.get("name", primary_cfg["type"]),
             "license": primary_cfg.get("license") or (hpms.LICENSE if primary_cfg["type"] == "hpms" else None), "fallbacks": {}}
    if primary_cfg["type"] == "osm":
        ways = build_state.read_highways(download.download_state(code))
        ways["src"] = "osm"
    else:
        ways = adapters.read_source(code, primary_cfg)
        ways["src"] = stats["primary"]
    stats["primary_features"] = len(ways)
    stats["primary_km"] = round(km(ways), 1)
    stats["surface_pct_km_primary"] = surface_share(ways)
    needs_osm = bool(cfg.get("surface_donors")) or cfg.get("gap_geometry") not in (None, False) or cfg.get("class_surface")
    osm = None
    if needs_osm and primary_cfg["type"] != "osm":
        osm = build_state.read_highways(download.download_state(code))
        stats["osm_km"] = round(km(osm), 1)
    if primary_cfg["type"] == "hpms":
        lengths = shapely.length(ways.to_crs(fill.METRIC).geometry.values)
        stats["hpms_local_share"] = round(float(lengths[(ways["f_system"] == 7).values].sum() / max(lengths.sum(), 1.0)), 3)
    if osm is not None and "osm" in cfg.get("surface_donors", []):
        stats["fallbacks"]["surface_from_osm_tags"] = fill.fill_surface(ways, osm, "osm")
    if cfg.get("class_surface"):
        stats["fallbacks"]["surface_by_class"] = fill.class_surface(ways)
    gap = cfg.get("gap_geometry")
    if gap == "auto":
        gap = "osm" if stats.get("hpms_local_share", 1.0) < LOCAL_SHARE_MIN else None
        stats["fallbacks"]["gap_geometry_decision"] = f"auto: hpms local share {stats.get('hpms_local_share')} {'<' if gap else '>='} {LOCAL_SHARE_MIN}"
    if osm is not None and gap == "osm":
        merged = fill.gap_geometry(ways, osm, "osm")
        stats["fallbacks"]["gap_geometry_osm"] = {"osm_ways_added": int((merged["src"] == "osm").sum()), "osm_km_added": round(km(merged[merged["src"] == "osm"]), 1)}
        ways = merged
    stats["surface_pct_km_final"] = surface_share(ways)
    stats["download_s"] = round(time.time() - t0, 1)
    return build_state.build_records(code, ways, out_dir, stats, stats["primary"], t0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="+")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    codes = list(states.STATES) if args.states == ["ALL"] else [s.upper() for s in args.states]
    for code in codes:
        summary = build(code, args.force)
        print(json.dumps({k: summary[k] for k in ("state", "primary", "primary_km", "curves", "curves_clean", "t_total_s", "surface_pct_km_final") if k in summary}), flush=True)
