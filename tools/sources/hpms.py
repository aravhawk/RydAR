"""FHWA HPMS (Highway Performance Monitoring System) full-extent sections, 2024 public release, as the
universal baseline road source for every state.

HPMS sections are the state DOT's all-public-roads linear-referenced network (ARNOLD geometry) with
attributes attached by dynamic segmentation: functional system, surface type, facility type, ownership,
route name, county, and for some sections the curve-class mileage the state reports.

Layer: FHWA/BTS hosted HPMS_National_Current on ArcGIS Online (same 106-field schema as the FHWA
"HPMS Public Release" shapefiles). U.S. government work, public domain.

    python3 tools/sources/hpms.py download AR [TX ...]     # resumable; all states: ALL
"""

from __future__ import annotations

import argparse
import concurrent.futures as cf
import json
import os
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "osm"))
import arcgis  # noqa: E402
import states  # noqa: E402

LAYER = "https://services.arcgis.com/xOi1kZaI0eWDREZv/ArcGIS/rest/services/HPMS_National_Current/FeatureServer/0"
FIELDS = ",".join([
    "OBJECTID", "STATE_ID", "ROUTE_ID", "RouteName", "RouteNumber", "RouteSigning", "F_SYSTEM", "SURFACE_TYPE",
    "FACILITY_TYPE", "STRUCTURE_TYPE", "OWNERSHIP", "COUNTY_ID", "SectionLength", "SPEED_LIMIT", "THROUGH_LANES",
    "ACCESS_CONTROL", "BEGIN_POINT", "END_POINT", "NHS", "DATA_YEAR",
    "CURVES_A", "CURVES_B", "CURVES_C", "CURVES_D", "CURVES_E", "CURVES_F",
])
WORK = Path(os.environ.get("RYDAR_WS10_WORK", Path.home() / ".capy" / "work" / "ws10"))
PAGE = {"NY": 200}
LICENSE = "Public domain (U.S. federal government work, FHWA HPMS Public Release)"


def folder(code: str) -> Path:
    return WORK / "sources" / "hpms" / code


def download_state(code: str, log=print) -> dict:
    return arcgis.download(LAYER, folder(code), where=f"STATE_ID={int(states.fips(code))}", fields=FIELDS, page_size=PAGE.get(code, 2000), log=log)


F_SYSTEM = {
    1: "Interstate", 2: "Principal Arterial - Freeway/Expressway", 3: "Principal Arterial", 4: "Minor Arterial",
    5: "Major Collector", 6: "Minor Collector", 7: "Local",
}
PRIVATE_OWNERSHIP = {26, 27}
SIGN = {2: "I-", 3: "US ", 4: "SR ", 6: "CR "}
PLACEHOLDER = re.compile(r"^(UNNAMED|NONAME|NO NAME|UNKNOWN|N/?A|NULL)\b", re.I)


def surface_of(code) -> str:
    """HPMS SURFACE_TYPE: 1 unpaved, 2..10 paved (bituminous, PCC, composites), 11 other, blank unknown."""
    if code is None or code != code:
        return "unknown"
    code = int(code)
    if code == 1:
        return "unpaved"
    return "paved" if 2 <= code <= 10 else "unknown"


def label_of(name, number, signing) -> str:
    text = name.strip() if isinstance(name, str) else ""
    if text and not PLACEHOLDER.match(text) and "PRIVATE" not in text.upper():
        return text.title() if text.isupper() else text
    sign = int(signing) if signing == signing and signing else 0
    if number == number and number and sign in SIGN:
        return f"{SIGN[sign]}{int(number)}"
    return ""


def design_of(facility, f_system) -> str:
    facility = int(facility) if facility == facility and facility is not None else 2
    if facility == 4:
        return "Ramp"
    if facility == 6 or (facility == 1 and f_system is not None and f_system <= 3):
        return "Dual Carriageway"
    return "Single Carriageway"


def read_state(code: str, folder_path: Path | None = None):
    """The state's HPMS sections as the standard road frame (EPSG:4326 lines, see build_state.build_records)."""
    import geopandas as gpd
    import numpy as np
    import pandas as pd
    import shapely

    rows, geoms = [], []
    for attrs, geometry in arcgis.read_pages(folder_path or folder(code)):
        paths = [path for path in (geometry or {}).get("paths", []) if len(path) >= 2]
        if not paths or attrs.get("F_SYSTEM") is None or attrs.get("FACILITY_TYPE") == 7:
            continue
        rows.append(attrs)
        geoms.append(shapely.linestrings(paths[0]) if len(paths) == 1 else shapely.multilinestrings([shapely.linestrings(p) for p in paths]))
    frame = pd.DataFrame(rows)
    f_system = frame["F_SYSTEM"].astype(int)
    owner = frame["OWNERSHIP"]
    label = [label_of(n, r, g) for n, r, g in zip(frame["RouteName"], frame["RouteNumber"], frame["RouteSigning"])]
    private = owner.isin(PRIVATE_OWNERSHIP) | frame["RouteName"].fillna("").str.upper().str.contains("PRIVATE")
    out = gpd.GeoDataFrame({
        "highway": np.where(private, "Private", f_system.map(F_SYSTEM)),
        "surface_class": frame["SURFACE_TYPE"].map(surface_of),
        "surface_source": "hpms",
        "design": [design_of(f, s) for f, s in zip(frame["FACILITY_TYPE"], f_system)],
        "label": label,
        "source_id": frame["OBJECTID"].astype("int64"),
        "maxspeed": [f"{int(v)} mph" if v == v and v else None for v in frame["SPEED_LIMIT"]],
        "f_system": f_system.values,
        "ownership": owner.values,
        "hpms_county": frame["COUNTY_ID"].values,
        "section_miles": frame["SectionLength"].values,
        **{f"curves_{k}": frame[f"CURVES_{k.upper()}"].values for k in "abcdef"},
    }, geometry=geoms, crs=4326)
    return out


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    dl = sub.add_parser("download")
    dl.add_argument("states", nargs="+")
    dl.add_argument("--jobs", type=int, default=6)
    args = parser.parse_args()
    codes = list(states.STATES) if args.states == ["ALL"] else [s.upper() for s in args.states]

    def one(code):
        started = time.time()
        for attempt in range(6):
            try:
                summary = download_state(code, log=lambda m: print(m, flush=True))
                break
            except RuntimeError as error:
                print(f"{code}: retry {attempt + 1} after {str(error)[:120]}", flush=True)
                time.sleep(60)
        else:
            raise RuntimeError(f"{code} download failed")
        print(f"{code}: {summary['features']} features in {summary['pages']} pages ({round(time.time() - started)}s)", flush=True)
        return code, summary

    with cf.ThreadPoolExecutor(args.jobs) as pool:
        results = dict(pool.map(one, codes))
    print(json.dumps({k: v["features"] for k, v in results.items()}))
