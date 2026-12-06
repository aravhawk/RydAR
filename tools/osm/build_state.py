"""OpenStreetMap -> RydAR curve records for one US state.

Reads a Geofabrik state extract with the GDAL OSM driver (through pyogrio), keeps the highway
classes listed in INCLUDED_HIGHWAYS, chains ways at shared nodes (shapely line_merge on
identical node coordinates, only through degree-2 nodes), runs the same curve detector as the
Arkansas build (tools/build_curves.py: detect/build_chains, imported, not copied), assigns each
curve to a state and county by its sharpest point (Census 2023 cartographic boundaries), and
writes a per-state records file in the same sqlite schema as ios/RydAR/curves.sqlite.

Run one state:  python3 tools/osm/build_state.py AR
"""

from __future__ import annotations

import json
import os
import re
import sqlite3
import sys
import time
from pathlib import Path

import geopandas as gpd
import numpy as np
import pandas as pd
import pyogrio
import shapely
from pyproj import Transformer

TOOLS = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(TOOLS))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_arkansas as ba  # noqa: E402  (flags() and the sqlite SCHEMA are reused as is)
import build_curves as bc  # noqa: E402
import download  # noqa: E402
import states  # noqa: E402

WORK = download.WORK
FT = bc.FT

# Highway classes kept, and why (see tools/osm/README.md).
INCLUDED_HIGHWAYS = [
    "motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential",
    "living_street", "track",
    "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link",
]
LINKS = {h for h in INCLUDED_HIGHWAYS if h.endswith("_link")}
DIVIDED_CLASSES = {"motorway", "trunk", "primary"}
PAVED_BY_CLASS = {"motorway", "trunk", "primary", "secondary"} | LINKS
TAG_RE = re.compile(r'"((?:[^"\\]|\\.)*)"=>"((?:[^"\\]|\\.)*)"')
WANTED_TAGS = ("surface", "maxspeed", "oneway", "junction", "ref", "area")
ONEWAY = {"yes", "true", "1", "-1"}


def log(message: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {message}", flush=True)


def parse_tags(text) -> dict:
    if not isinstance(text, str):
        return {}
    return {k: v for k, v in TAG_RE.findall(text) if k in WANTED_TAGS}


def surface_of(tag: str | None, highway: str) -> tuple[str, str]:
    """(surface, source). surface is paved, unpaved, or unknown (the app treats unknown as unpaved)."""
    if isinstance(tag, str) and tag:
        value = tag.lower().split(";")[0].strip()
        if value in bc.PAVED:
            return "paved", "tag"
        if value in bc.UNPAVED:
            return "unpaved", "tag"
        return "unknown", "tag_other"
    if highway in PAVED_BY_CLASS:
        return "paved", "class"
    if highway == "track":
        return "unpaved", "class"
    return "unknown", "none"
    # Untagged tertiary, residential, and unclassified roads stay "unknown": the app reads unknown as
    # unpaved (lower advisory speed). Arkansas validation: of OSM residential roads with no surface tag
    # that matched a GIS curve, 44% are unpaved in the GIS data; tertiary 25%; secondary and up 0.2%.


def design_of(highway: str, tags: dict) -> str:
    if highway in LINKS:
        return "Ramp"
    if tags.get("junction") in ("roundabout", "circular"):
        return "Roundabout"
    if highway in DIVIDED_CLASSES and tags.get("oneway") in ONEWAY:
        return "Dual Carriageway"
    return "Single Carriageway"


def read_highways(pbf: Path) -> gpd.GeoDataFrame:
    """Highway ways of the included classes, geometry in EPSG:4326, one row per way."""
    os.environ.setdefault("OSM_COMPRESS_NODES", "YES")
    os.environ.setdefault("CPL_TMPDIR", str(WORK / "tmp"))
    (WORK / "tmp").mkdir(parents=True, exist_ok=True)
    quoted = ",".join(f"'{h}'" for h in INCLUDED_HIGHWAYS)
    frame = pyogrio.read_dataframe(pbf, layer="lines", where=f"highway IN ({quoted})")
    tags = frame["other_tags"].map(parse_tags)
    frame = frame.drop(columns=[c for c in frame.columns if c not in ("osm_id", "name", "highway", "geometry")])
    for key in WANTED_TAGS:
        frame[key] = tags.map(lambda d, key=key: d.get(key))
    frame = frame[frame["area"].ne("yes") & frame.geometry.notna()].copy()
    frame["source_id"] = frame["osm_id"].astype("int64")
    pair = [surface_of(s, h) for s, h in zip(frame["surface"], frame["highway"])]
    frame["surface_class"] = [p[0] for p in pair]
    frame["surface_source"] = [p[1] for p in pair]
    frame["design"] = [design_of(h, {"junction": j, "oneway": o}) for h, j, o in zip(frame["highway"], frame["junction"], frame["oneway"])]
    frame["label"] = frame["name"].fillna(frame["ref"]).fillna("").str.strip()
    return frame.reset_index(drop=True)


_COUNTIES = {}


def load_counties() -> gpd.GeoDataFrame:
    if "c" not in _COUNTIES:
        folder = download.download_boundaries()
        counties = gpd.read_file(f"zip://{folder / 'cb_2023_us_county_500k.zip'}")
        _COUNTIES["c"] = counties[["STATEFP", "COUNTYFP", "NAME", "geometry"]].to_crs(4326)
    return _COUNTIES["c"]


def assign_counties(lon: np.ndarray, lat: np.ndarray) -> pd.DataFrame:
    """County (STATEFP, COUNTYFP, NAME) for each point; points just off a generalized outline snap to the nearest county within 2 km."""
    counties = load_counties()
    points = gpd.GeoDataFrame(geometry=gpd.points_from_xy(lon, lat), crs=4326)
    joined = gpd.sjoin(points, counties, how="left", predicate="within")
    joined = joined[~joined.index.duplicated(keep="first")].sort_index()
    missing = joined["STATEFP"].isna().values
    if missing.any():
        metric = "EPSG:5070"
        near = gpd.sjoin_nearest(points[missing].to_crs(metric), counties.to_crs(metric), how="left", max_distance=2000.0)
        near = near[~near.index.duplicated(keep="first")]
        for column in ("STATEFP", "COUNTYFP", "NAME"):
            joined.loc[near.index, column] = near[column].values
    return joined[["STATEFP", "COUNTYFP", "NAME"]].reset_index(drop=True)


def utm_epsg(lon: float, lat: float) -> int:
    zone = int(min(60, max(1, (lon + 180) // 6 + 1)))
    return (32600 if lat >= 0 else 32700) + zone


def detect_zone(ways: gpd.GeoDataFrame, epsg: int, state: str) -> pd.DataFrame:
    """Chains and curves for the ways whose first node falls in one UTM zone, one row per curve."""
    utm = ways.to_crs(epsg)
    utm["county_name"] = state
    utm["rd_class"] = utm["highway"]
    utm["surface"] = utm["surface_class"]
    utm["rd_design"] = utm["design"]
    utm["name"] = utm["label"]
    chains = bc.build_chains(utm, merge=True)
    rows = bc.detect(chains, bc.WIN, [bc.GEO_THR], keep_geom_thr=bc.GEO_THR)[bc.GEO_THR]
    if not rows:
        return pd.DataFrame()
    inverse = Transformer.from_crs(epsg, 4326, always_xy=True)
    pmin = np.array([r["pmin"] for r in rows])
    lon, lat = inverse.transform(pmin[:, 0], pmin[:, 1])
    tree = shapely.STRtree(utm.geometry.values)
    nearest = tree.query_nearest(shapely.points(pmin), max_distance=30.0, all_matches=False)
    way_for = dict(zip(nearest[0].tolist(), nearest[1].tolist()))
    source_id = utm["source_id"].values
    row_source = utm["src"].values if "src" in utm.columns else np.full(len(utm), "osm")
    source = utm["surface_source"].values
    maxspeed = utm["maxspeed"].values
    records = []
    for index, row in enumerate(rows):
        xs, ys = inverse.transform(row["P"][:, 0], row["P"][:, 1])
        if len(xs) < 2:
            continue
        coords = [[round(float(x), 5), round(float(y), 5)] for x, y in zip(xs, ys)]
        way = way_for.get(index)
        speed = None if way is None else maxspeed[way]
        records.append({
            "chain": row["chain"], "idx": index, "zone": epsg % 100, "name": row["name"], "surface": row["surface"],
            "radius_ft": row["rmin_m"] / FT, "defl": row["defl"], "length": row["length"], "rd_class": row["rd_class"],
            "rd_design": row["rd_design"], "side": row["side"], "closed": bool(row["closed"]),
            "vert_spacing_m": row.get("vert_spacing_m", 0) or 0, "lat": float(lat[index]), "lon": float(lon[index]),
            "min_lat": min(p[1] for p in coords), "max_lat": max(p[1] for p in coords),
            "min_lon": min(p[0] for p in coords), "max_lon": max(p[0] for p in coords),
            "coordinates_json": json.dumps(coords, separators=(",", ":")),
            "source_id": None if way is None else int(source_id[way]),
            "src": None if way is None else str(row_source[way]),
            "surface_source": None if way is None else source[way],
            "maxspeed": speed if isinstance(speed, str) else None,
        })
    return pd.DataFrame(records)


EXTRA_SCHEMA = """
CREATE TABLE curve_extra (
  id TEXT PRIMARY KEY,
  state TEXT NOT NULL,
  county_fips TEXT NOT NULL,
  source TEXT NOT NULL,
  source_id INTEGER,
  highway TEXT NOT NULL,
  surface_source TEXT,
  vert_spacing_m REAL
);
"""


def build_state(code: str, pbf: Path | None = None, out_dir: Path | None = None) -> dict:
    """Build one state's records file from its OSM extract. Returns the stats dict (also written next to the file)."""
    t0 = time.time()
    pbf = pbf or download.download_state(code)
    stats = {"state": code, "source": "osm", "extract": pbf.name, "extract_bytes": pbf.stat().st_size}
    info = pbf.with_suffix(".json")
    if info.exists():
        meta = json.loads(info.read_text())
        stats.update(extract_sha256=meta.get("sha256"), extract_last_modified=meta.get("last_modified"))
    ways = read_highways(pbf)
    return build_records(code, ways, out_dir or WORK / "records", stats, "osm", t0)


def build_records(code: str, ways: gpd.GeoDataFrame, out_dir: Path, stats: dict, source: str, t0: float, name: str | None = None) -> dict:
    """Detect curves in a standard road frame and write the state's records file.

    ways: EPSG:4326 lines with highway (class label), surface_class, surface_source, design, label (road name),
    source_id (int, the source's own feature id) and maxspeed (text or None). Every source adapter returns this shape.
    """
    name = name or code
    out_dir.mkdir(parents=True, exist_ok=True)
    stats["ways"] = len(ways)
    stats["way_km"] = float(shapely.length(ways.to_crs(5070).geometry.values).sum() / 1000)
    stats["vertices"] = int(shapely.get_num_coordinates(ways.geometry.values).sum())
    stats["vertices_per_km"] = round(stats["vertices"] / stats["way_km"], 2) if stats["way_km"] else None
    stats["t_read_s"] = round(time.time() - t0, 1)
    log(f"{code}: {len(ways)} ways read in {stats['t_read_s']}s")
    first = shapely.get_point(ways.geometry.values, 0)
    zones = pd.Series([utm_epsg(x, y) for x, y in zip(shapely.get_x(first), shapely.get_y(first))])
    db = out_dir / f"{name}.sqlite"
    if db.exists():
        db.unlink()
    connection = sqlite3.connect(db)
    connection.executescript(ba.SCHEMA + EXTRA_SCHEMA)
    stats.update(curves_detected=0, curves_dropped_other_state_or_offshore=0, curves=0, curves_clean=0)
    for epsg in sorted(zones.unique()):
        part = ways[(zones == epsg).values].reset_index(drop=True)
        table = detect_zone(part, int(epsg), code)
        del part
        if table.empty:
            continue
        stats["curves_detected"] += len(table)
        table["quality_flags"] = table.apply(ba.flags, axis=1)
        county = assign_counties(table["lon"].values, table["lat"].values)
        keep = (county["STATEFP"] == states.fips(code)).values
        stats["curves_dropped_other_state_or_offshore"] += int((~keep).sum())
        table, county = table[keep].reset_index(drop=True), county[keep].reset_index(drop=True)
        ids = [f"{code}-{z}-{c}-{i}" for z, c, i in zip(table["zone"], table["chain"], table["idx"])]
        connection.executemany("INSERT INTO curves VALUES (" + ",".join("?" * 20) + ")", zip(
            ids, county["NAME"], table["name"].replace("", None), table["surface"], table["radius_ft"], table["defl"],
            table["length"], table["rd_class"], table["rd_design"], table["side"], table["closed"].astype(int),
            table["quality_flags"], table["maxspeed"], table["lat"], table["lon"], table["min_lat"], table["max_lat"],
            table["min_lon"], table["max_lon"], table["coordinates_json"],
        ))
        connection.executemany("INSERT INTO curve_extra VALUES (?,?,?,?,?,?,?,?)", zip(
            ids, [code] * len(ids), county["STATEFP"] + county["COUNTYFP"], table["src"].fillna(source), table["source_id"],
            table["rd_class"], table["surface_source"], table["vert_spacing_m"],
        ))
        connection.commit()
        stats["curves"] += len(table)
        stats["curves_clean"] += int(((table["quality_flags"] == "") & ~table["closed"] & (table["radius_ft"] >= 50)).sum())
        del table, county
    connection.close()
    stats.update(records_bytes=db.stat().st_size, t_total_s=round(time.time() - t0, 1))
    stats["t_detect_and_write_s"] = round(stats["t_total_s"] - stats["t_read_s"], 1)
    (out_dir / f"{name}.stats.json").write_text(json.dumps(stats, indent=1))
    log(f"{code}: wrote {stats['curves']} curves to {db} in {stats['t_total_s']}s")
    return stats


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser()
    parser.add_argument("state")
    parser.add_argument("--pbf", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    print(json.dumps(build_state(args.state.upper(), args.pbf, args.out), indent=1))
