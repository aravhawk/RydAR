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
import email.utils
import hashlib
import json
import os
import resource
import sqlite3
import sys
import time
from pathlib import Path

import numpy as np
import shapely

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import hpms  # noqa: E402  (sets the work directory)

os.environ.setdefault("RYDAR_OSM_WORK", str(Path.home() / ".capy" / "work" / "ws3"))
import adapters  # noqa: E402
import build_state  # noqa: E402
import download  # noqa: E402
import fill  # noqa: E402
import states  # noqa: E402
import validate  # noqa: E402

REPO = HERE.parents[1]
CONFIG = REPO / "data" / "sources" / "sources.json"
DEFAULT = {"primary": {"type": "hpms"}, "surface_donors": ["osm"], "class_surface": True}


def km(frame) -> float:
    return float(shapely.length(frame.to_crs(fill.METRIC).geometry.values).sum() / 1000)


def surface_share(frame) -> dict:
    lengths = shapely.length(frame.to_crs(fill.METRIC).geometry.values)
    total = float(lengths.sum()) or 1.0
    return {kind: round(100 * float(lengths[(frame["surface_class"] == kind).values].sum()) / total, 2) for kind in ("paved", "unpaved", "unknown")}


def source_config(code: str, tag: str | None = None) -> dict:
    table = json.loads(CONFIG.read_text()) if CONFIG.exists() else {}
    return {**DEFAULT, **table.get(code, {})} if not tag else {**DEFAULT, **table.get(f"{code}@{tag}", {})}


TIGER_SOURCE = {"name": "Census TIGER/Line roads 2025", "url": "https://www2.census.gov/geo/tiger/TIGER2025/ROADS/", "license": "Public domain (U.S. federal government work)", "license_class": "pd"}
HPMS_SOURCE = {"name": "FHWA HPMS 2024 (ARNOLD geometry)", "url": hpms.LAYER, "license": hpms.LICENSE, "license_class": "pd", "role": "geometry"}
OSM_SOURCE = {"name": "OpenStreetMap via Geofabrik", "url": "https://download.geofabrik.de/north-america/us/", "license": "ODbL 1.0, attribution required",
              "license_class": "odbl", "attribution": "(c) OpenStreetMap contributors", "role": "surface_tags"}


def describe_sources(cfg: dict, stats: dict) -> list:
    """Every dataset that contributed to a state's records, with its license class (pd, cc-by, cc-by-sa, odbl, open-attribution, unstated, restricted)."""
    def entry(part, role):
        keys = ("name", "url", "license", "license_class", "attribution")
        return {**{k: part.get(k) for k in keys if part.get(k) is not None}, "role": role}

    primary = cfg["primary"]
    out = [HPMS_SOURCE if primary["type"] == "hpms" else OSM_SOURCE | {"role": "geometry"} if primary["type"] == "osm" else None]
    if primary["type"] == "union":
        out = [entry(part, "geometry") for part in primary["parts"]]
    elif primary["type"] not in ("hpms", "osm"):
        out = [entry(primary, "geometry")]
    for donor in cfg.get("surface_donors", []):
        out.append(OSM_SOURCE | {"role": "surface_tags"} if donor == "osm" else entry(donor, "surface"))
    for gap in cfg.get("conflate", []):
        out.append(entry(gap, "gap_geometry") if isinstance(gap, dict) else ({"osm": OSM_SOURCE, "tiger": TIGER_SOURCE}.get(gap, HPMS_SOURCE)) | {"role": "gap_geometry"})
    unique = {}
    for item in out:
        if item["url"] == hpms.LAYER and (hpms.folder(stats["state"]) / "socrata" / "DONE").exists():
            item = item | {"url": hpms.SOCRATA}
        unique.setdefault((item["name"], item["role"]), item)
    return list(unique.values())


def redistribution(sources: list) -> str:
    """allowed when every contributing dataset has an explicit open license, restricted when any forbids redistribution, else unclear."""
    classes = {s.get("license_class") for s in sources}
    if "restricted" in classes:
        return "restricted"
    return "unclear" if classes & {"unstated", None} else "allowed"


def build(code: str, force: bool = False, tag: str | None = None) -> dict:
    out_dir = hpms.WORK / "records"
    name = f"{code}-{tag}" if tag else code
    stats_file = out_dir / f"{name}.stats.json"
    if stats_file.exists() and not force:
        return json.loads(stats_file.read_text())
    t0 = time.time()
    cfg = source_config(code, tag)
    primary_cfg = cfg["primary"]
    kind = {"hpms": "hpms", "osm": "osm"}.get(primary_cfg["type"], "official")
    layer_cfgs = cfg.get("conflate", [] if tag or primary_cfg["type"] == "osm" else ["osm", "tiger"])
    cfg = {**cfg, "conflate": layer_cfgs}
    stats = {"state": code, "primary": primary_cfg["type"] if primary_cfg["type"] in (
        "hpms", "osm") else primary_cfg.get("name", primary_cfg["type"]), "license": primary_cfg.get("license") or (hpms.LICENSE if primary_cfg["type"] == "hpms" else None), "fallbacks": {}}
    if primary_cfg["type"] == "osm":
        ways = build_state.read_highways(download.download_state(code))
    else:
        ways = adapters.read_source(code, primary_cfg)
    ways["src"] = kind
    stats["primary_features"] = len(ways)
    stats["primary_duplicates_dropped"] = ways.attrs.get("duplicates_dropped", 0)
    stats["primary_km"] = round(km(ways), 1)
    stats["surface_pct_km_primary"] = surface_share(ways)
    if primary_cfg["type"] == "hpms":
        lengths = shapely.length(ways.to_crs(fill.METRIC).geometry.values)
        stats["hpms_local_share"] = round(float(lengths[(ways["f_system"] == 7).values].sum() / max(lengths.sum(), 1.0)), 3)
    layers = []
    for index, layer in enumerate(layer_cfgs):
        if layer == "osm":
            frame, label = build_state.read_highways(download.download_state(code)), "osm"
        elif layer == "tiger":
            frame, label = adapters.read_source(code, {"type": "tiger"}), "tiger"
            stats["tiger_county_vintage_exceptions"] = {county: year for county, year in adapters.TIGER_COUNTY_YEARS.items() if county.startswith(states.fips(code))}
        elif layer == "hpms":
            frame, label = adapters.read_source(code, {"type": "hpms"}), "hpms"
        else:
            frame, label = adapters.read_source(f"{code}-g{index}", layer), layer.get("kind", "county")
        frame["src"] = label
        stats[f"{label}_features"] = len(frame)
        layers.append((label, frame))
    stats["conflation"] = None
    stats["layer_order"] = None
    if kind == "hpms":
        density = {label: round(float(shapely.get_num_coordinates(frame.geometry.values).sum()) / max(km(frame), 1.0), 2) for label, frame in layers + [("hpms", ways)] if label in ("hpms", "osm")}
        osm_layer, hpms_layer = [lay for lay in layers if lay[0] == "osm"], [("hpms", ways)]
        stats["layer_order"] = {"vertices_per_km": density, "rule": "HPMS-primary states: the denser of the HPMS and OSM layers is conflated first (ties: OSM)"}
        tiger_layer = [lay for lay in layers if lay[0] == "tiger"]
        layers = [lay for lay in layers if lay[0] not in ("osm", "tiger")] + (osm_layer + hpms_layer if density.get("osm", 0) >= density["hpms"] else hpms_layer + osm_layer) + tiger_layer
    if layers:
        stack = layers if kind == "hpms" else [(kind, ways)] + layers
        ways, stats["conflation"] = fill.conflate(stack, validate.CRS_BY_STATE.get(code, fill.METRIC), log=print)
    for donor in cfg.get("surface_donors", []):
        if donor == "osm":
            continue
        frame = adapters.read_source(f"{code}-d{len(stats['fallbacks'])}", donor)
        stats["fallbacks"][f"surface_from_{donor['name']}"] = {**fill.fill_surface(ways, frame, donor["name"]), "donor_features": len(frame), "donor_license": donor.get("license")}
        del frame
    for label, frame in layers:
        stats["fallbacks"][f"surface_from_{label}_tags"] = fill.fill_surface(ways, frame, label, ("osm",) if label == "hpms" else ())
    del layers
    if cfg.get("class_surface"):
        stats["fallbacks"]["surface_by_class"] = fill.class_surface(ways)
    if cfg.get("assume_surface"):
        unknown = (ways["surface_class"] == "unknown").values
        ways.loc[unknown, "surface_class"] = cfg["assume_surface"]
        ways.loc[unknown, "surface_source"] = "assumed"
        stats["fallbacks"]["assumed_surface"] = {"value": cfg["assume_surface"], "ways": int(unknown.sum())}
    stats["surface_pct_km_final"] = surface_share(ways)
    stats["sources"] = describe_sources(cfg, stats)
    stats["withheld_sources"] = cfg.get("withheld", [])
    stats["redistribution"] = redistribution(stats["sources"])
    stats["extract_last_modified"] = email.utils.formatdate(usegmt=True)
    stats["extract_sha256"] = hashlib.sha256(json.dumps([stats["sources"], stats["primary_features"], stats["primary_km"], stats["conflation"], stats["extract_last_modified"]]).encode()).hexdigest()
    stats["download_s"] = round(time.time() - t0, 1)
    stats = build_state.build_records(code, ways, out_dir, stats, kind, t0, name)
    connection = sqlite3.connect(f"file:{out_dir / (name + '.sqlite')}?mode=ro", uri=True)
    stats["curves_by_source"] = {src: {"curves": total, "warnable": int(warnable or 0)} for src, total, warnable in connection.execute(
        f"SELECT e.source, COUNT(*), SUM({validate.WARNABLE_SQL}) FROM curves c JOIN curve_extra e ON e.id = c.id GROUP BY e.source")}
    stats["curves_warnable"] = sum(v["warnable"] for v in stats["curves_by_source"].values())
    stats["peak_rss_mib"] = round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / (1024 ** (2 if sys.platform == "darwin" else 1)), 1)
    connection.close()
    stats_file.write_text(json.dumps(stats, indent=1))
    return stats


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="+")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--tag", help="build the config <ST>@<tag> (default config when absent) into records/<ST>-<tag>")
    args = parser.parse_args()
    codes = list(states.STATES) if args.states == ["ALL"] else [s.upper() for s in args.states]
    for code in codes:
        summary = build(code, args.force, args.tag)
        print(json.dumps({k: summary[k] for k in ("state", "primary", "primary_km", "curves", "curves_clean", "t_total_s", "surface_pct_km_final") if k in summary}), flush=True)
