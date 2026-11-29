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


def source_config(code: str, tag: str | None = None) -> dict:
    table = json.loads(CONFIG.read_text()) if CONFIG.exists() else {}
    return {**DEFAULT, **table.get(code, {})} if not tag else {**DEFAULT, **table.get(f"{code}@{tag}", {})}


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
        out.append(OSM_SOURCE if donor == "osm" else entry(donor, "surface"))
    gaps = cfg.get("gap_geometry")
    gaps = [gaps] if isinstance(gaps, (str, dict)) else gaps or []
    gaps = ["osm" if g == "auto" else g for g in gaps if g != "auto" or stats["fallbacks"].get("gap_geometry_osm")]
    for gap in gaps:
        out.append(entry(gap, "gap_geometry") if isinstance(gap, dict) else (OSM_SOURCE if gap == "osm" else HPMS_SOURCE) | {"role": "gap_geometry"})
    unique = {}
    for item in out:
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
    stats = {"state": code, "primary": primary_cfg["type"] if primary_cfg["type"] in ("hpms", "osm") else primary_cfg.get("name", primary_cfg["type"]),
             "license": primary_cfg.get("license") or (hpms.LICENSE if primary_cfg["type"] == "hpms" else None), "fallbacks": {}}
    if primary_cfg["type"] == "osm":
        ways = build_state.read_highways(download.download_state(code))
        ways["src"] = "osm"
    else:
        ways = adapters.read_source(code, primary_cfg)
        ways["src"] = stats["primary"]
    stats["primary_features"] = len(ways)
    stats["primary_duplicates_dropped"] = ways.attrs.get("duplicates_dropped", 0)
    stats["primary_km"] = round(km(ways), 1)
    stats["surface_pct_km_primary"] = surface_share(ways)
    gap_cfg = cfg.get("gap_geometry")
    needs_osm = "osm" in cfg.get("surface_donors", []) or gap_cfg in ("auto", "osm") or (isinstance(gap_cfg, list) and "osm" in gap_cfg)
    osm = None
    if needs_osm and primary_cfg["type"] != "osm":
        osm = build_state.read_highways(download.download_state(code))
        stats["osm_km"] = round(km(osm), 1)
    if primary_cfg["type"] == "hpms":
        lengths = shapely.length(ways.to_crs(fill.METRIC).geometry.values)
        stats["hpms_local_share"] = round(float(lengths[(ways["f_system"] == 7).values].sum() / max(lengths.sum(), 1.0)), 3)
    for index, donor in enumerate(cfg.get("surface_donors", [])):
        if donor == "osm":
            stats["fallbacks"]["surface_from_osm_tags"] = fill.fill_surface(ways, osm, "osm")
            continue
        frame = adapters.read_source(f"{code}-d{index}", donor)
        stats["fallbacks"][f"surface_from_{donor['name']}"] = {**fill.fill_surface(ways, frame, donor["name"]), "donor_features": len(frame), "donor_license": donor.get("license")}
        del frame
    if cfg.get("class_surface"):
        stats["fallbacks"]["surface_by_class"] = fill.class_surface(ways)
    gap = cfg.get("gap_geometry")
    if gap == "auto":
        gap = "osm" if stats.get("hpms_local_share", 1.0) < LOCAL_SHARE_MIN else None
        stats["fallbacks"]["gap_geometry_decision"] = f"auto: hpms local share {stats.get('hpms_local_share')} {'<' if gap else '>='} {LOCAL_SHARE_MIN}"
    for donor in ([gap] if isinstance(gap, (str, dict)) else gap or []):
        label = donor if isinstance(donor, str) else donor["name"]
        frame = osm if donor == "osm" else adapters.read_source(code if donor == "hpms" else f"{code}-g", {"type": "hpms"} if donor == "hpms" else donor)
        donor = label
        merged = fill.gap_geometry(ways, frame, donor)
        added = merged[merged["src"] == donor]
        stats["fallbacks"][f"gap_geometry_{donor}"] = {"ways_added": int(len(added)), "km_added": round(km(added), 1) if len(added) else 0.0}
        ways = merged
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
    stats["extract_sha256"] = hashlib.sha256(json.dumps([stats["sources"], stats["primary_features"], stats["primary_km"], stats["extract_last_modified"]]).encode()).hexdigest()
    stats["download_s"] = round(time.time() - t0, 1)
    return build_state.build_records(code, ways, out_dir, stats, stats["primary"], t0, name)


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
