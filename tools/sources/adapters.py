"""Config-driven source adapters. Each returns the standard road frame (see tools/osm/build_state.build_records):
EPSG:4326 lines with highway (road class label), surface_class (paved/unpaved/unknown), surface_source, design,
label (road name), source_id (int), maxspeed (text or None).

A source config (one per state, in data/sources/sources.json) looks like:

  {"type": "arcgis", "url": ".../MapServer/18", "where": "1=1", "oid": "objectid",
   "fields": {"name": "pstr_fulnam", "class": "rd_class", "surface": "rd_surftyp", "design": "rd_design", "speed": null},
   "surface_map": {"paved": ["^p", "asphalt", "concrete", "chip"], "unpaved": ["^u", "gravel", "dirt", "earth"]},
   "private_class": ["private"], "exclude": {"class": ["trail", "path"]}, "license": "...", "attribution": "..."}

  {"type": "file", "url": ".../roads.zip", "layer": "roads", "fields": {...}}   # shapefile / GDB / GeoJSON / GPKG

type "hpms" and "osm" need no config beyond the state. A numeric surface field can use "surface_codes":
{"paved": [2, 3, 4], "unpaved": [1]} instead of surface_map.
"""

from __future__ import annotations

import io
import json
import re
import sys
import zipfile
from pathlib import Path

import geopandas as gpd
import numpy as np
import pandas as pd
import requests
import shapely

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import arcgis  # noqa: E402
import hpms  # noqa: E402

WORK = hpms.WORK
DEFAULT_SURFACE = {"paved": [r"^p", r"asphalt", r"concrete", r"bitumin", r"chip ?seal", r"blacktop", r"hard"],
                   "unpaved": [r"^u", r"gravel", r"dirt", r"earth", r"sand", r"natural", r"graded", r"unimproved", r"soil", r"stone"]}
FHWA_CLASS = {"1": "Interstate", "2": "Principal Arterial - Freeway/Expressway", "3": "Principal Arterial", "4": "Minor Arterial",
              "5": "Major Collector", "6": "Minor Collector", "7": "Local"}
RAMP = re.compile(r"ramp|interchange|connector", re.I)


def classify_surface(value, cfg: dict) -> str:
    if value is None or (isinstance(value, float) and value != value):
        return "unknown"
    codes = cfg.get("surface_codes")
    if codes:
        for label in ("paved", "unpaved"):
            if value in codes.get(label, []) or str(value) in [str(c) for c in codes.get(label, [])]:
                return label
        return "unknown"
    text = str(value).strip().lower()
    patterns = cfg.get("surface_map") or DEFAULT_SURFACE
    if not text:
        return "unknown"
    for label in ("unpaved", "paved"):
        if any(re.search(p, text, re.I) for p in patterns.get(label, [])):
            return label
    return "unknown"


def to_frame(attrs: pd.DataFrame, geometries, cfg: dict, source_name: str) -> gpd.GeoDataFrame:
    """Apply the field mapping of cfg to raw attributes and geometries (EPSG:4326)."""
    fields = cfg.get("fields", {})

    def column(key):
        name = fields.get(key)
        return attrs[name] if name and name in attrs.columns else pd.Series([None] * len(attrs), index=attrs.index)

    label = column("name").fillna("").astype(str).str.strip()
    cls = column("class").fillna("").astype(str).str.strip()
    if cfg.get("class_map"):
        mapping = FHWA_CLASS if cfg["class_map"] == "fhwa" else cfg["class_map"]
        cls = cls.map(lambda v: mapping.get(v.split(".")[0] if cfg["class_map"] == "fhwa" else v, v))
    private = np.zeros(len(attrs), bool)
    for pattern in cfg.get("private_class", ["private"]):
        private |= cls.str.contains(pattern, case=False, regex=True).values
    design_raw = column("design").fillna("").astype(str)
    if cfg.get("design_passthrough"):
        design = design_raw.str.strip().values
    else:
        design = np.where(design_raw.str.contains(RAMP) | cls.str.contains(RAMP).values, "Ramp", "Single Carriageway")
    speed = column("speed")
    exclude = cfg.get("exclude", {}).get("class", [])
    keep = np.ones(len(attrs), bool)
    for pattern in exclude:
        keep &= ~cls.str.contains(pattern, case=False, regex=True).values
    surface = column("surface")
    if cfg.get("surface_miles"):
        miles = {kind: sum(pd.to_numeric(attrs[c], errors="coerce").fillna(0) for c in cols if c in attrs.columns) for kind, cols in cfg["surface_miles"].items()}
        surface = pd.Series(np.where(miles["unpaved"] > miles["paved"], "unpaved", np.where(miles["paved"] > 0, "paved", "")), index=attrs.index)
        cfg = {**cfg, "surface_map": {"paved": ["^paved$"], "unpaved": ["^unpaved$"]}}
    surface_class = [classify_surface(v, cfg) for v in surface]
    surface_source = np.full(len(attrs), source_name, dtype=object)
    if cfg.get("unknown_surface"):
        assumed = np.array([c == "unknown" for c in surface_class])
        surface_class = [cfg["unknown_surface"] if a else c for c, a in zip(surface_class, assumed)]
        surface_source[assumed] = "assumed"
    frame = gpd.GeoDataFrame({
        "highway": np.where(private, "Private", np.where(cls == "", "Road", cls)),
        "surface_class": surface_class,
        "surface_source": surface_source,
        "design": design,
        "label": label.values,
        "source_id": np.arange(len(attrs), dtype="int64") if not fields.get("id") else attrs[fields["id"]].astype("int64").values,
        "maxspeed": [f"{int(v)} mph" if v == v and v else None for v in pd.to_numeric(speed, errors="coerce")],
    }, geometry=geometries, crs=4326)
    return frame[keep & ~shapely.is_empty(frame.geometry.values)].reset_index(drop=True)


def esri_lines(geometry):
    paths = [p for p in (geometry or {}).get("paths", []) if len(p) >= 2]
    if not paths:
        return None
    return shapely.linestrings(paths[0]) if len(paths) == 1 else shapely.multilinestrings([shapely.linestrings(p) for p in paths])


def read_arcgis(code: str, cfg: dict, log=print) -> gpd.GeoDataFrame:
    folder = WORK / "sources" / "arcgis" / code
    arcgis.download(cfg["url"], folder, where=cfg.get("where", "1=1"), fields=cfg.get("out_fields", "*"),
                    oid_field=cfg.get("oid"), page_size=cfg.get("page_size"), log=log)
    rows, geoms = [], []
    for attrs, geometry in arcgis.read_pages(folder):
        line = esri_lines(geometry)
        if line is not None:
            rows.append(attrs)
            geoms.append(line)
    return to_frame(pd.DataFrame(rows), geoms, cfg, cfg.get("name", "arcgis"))


def read_file(code: str, cfg: dict, log=print) -> gpd.GeoDataFrame:
    folder = WORK / "sources" / "file" / code
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / Path(cfg["url"].split("?")[0]).name
    if not target.exists():
        with requests.get(cfg["url"], stream=True, headers=arcgis.HEADERS, timeout=300) as response:
            response.raise_for_status()
            with open(target.with_suffix(target.suffix + ".part"), "wb") as handle:
                for chunk in response.iter_content(1 << 20):
                    handle.write(chunk)
        target.with_suffix(target.suffix + ".part").rename(target)
    path = (f"zip://{target}!{cfg['member']}" if cfg.get("member") else f"zip://{target}") if target.suffix == ".zip" else str(target)
    import pyogrio
    frame = pyogrio.read_dataframe(path, layer=cfg.get("layer"), where=cfg.get("where"), columns=cfg["out_fields"].split(",") if cfg.get("out_fields") else None)
    frame = frame[frame.geometry.notna()].to_crs(4326)
    frame = frame.explode(index_parts=False)
    frame = frame[frame.geometry.geom_type == "LineString"]
    return to_frame(pd.DataFrame(frame.drop(columns="geometry")), frame.geometry.values, cfg, cfg.get("name", "file"))


TIGER_YEAR = 2025
TIGER_COUNTY_YEARS = {"17159": 2024}
TIGER_CLASSES = {"S1100": "Principal Arterial", "S1200": "Minor Arterial", "S1400": "Local Road", "S1630": "Ramp", "S1640": "Service Drive", "S1740": "Private Road"}


def read_tiger(code: str, log=print) -> gpd.GeoDataFrame:
    """Census TIGER/Line roads of the state's counties (public domain): primary, secondary, local, ramp, service and private roads; no surface."""
    from concurrent.futures import ThreadPoolExecutor

    import build_state
    import pyogrio
    import states

    folder = WORK / "sources" / "tiger" / code
    folder.mkdir(parents=True, exist_ok=True)
    counties = build_state.load_counties()
    fips = states.fips(code)
    codes = sorted(counties.loc[counties["STATEFP"] == fips, "COUNTYFP"])

    def fetch(county: str) -> Path:
        year = TIGER_COUNTY_YEARS.get(fips + county, TIGER_YEAR)
        target = folder / f"tl_{year}_{fips}{county}_roads.zip"
        if target.exists() and not zipfile.is_zipfile(target):
            target.unlink()
        if not target.exists():
            for attempt in range(4):
                try:
                    with requests.get(f"https://www2.census.gov/geo/tiger/TIGER{year}/ROADS/{target.name}", stream=True, headers=arcgis.HEADERS, timeout=120) as response:
                        response.raise_for_status()
                        with open(target.with_suffix(".part"), "wb") as handle:
                            for chunk in response.iter_content(1 << 20):
                                handle.write(chunk)
                    if not zipfile.is_zipfile(target.with_suffix(".part")):
                        raise ValueError(f"Census returned a non-ZIP response for {target.name}")
                    target.with_suffix(".part").rename(target)
                    break
                except requests.RequestException:
                    if attempt == 3:
                        raise
        return target

    with ThreadPoolExecutor(4) as pool:
        files = list(pool.map(fetch, codes))
    quoted = ",".join(f"'{c}'" for c in TIGER_CLASSES)
    parts = [pyogrio.read_dataframe(f"zip://{path}", where=f"MTFCC IN ({quoted})", columns=["FULLNAME", "MTFCC"]) for path in files]
    frame = pd.concat([p for p in parts if len(p)], ignore_index=True)
    frame = frame[frame.geometry.notna()].to_crs(4326).explode(index_parts=False)
    frame = frame[frame.geometry.geom_type == "LineString"].reset_index(drop=True)
    attrs = pd.DataFrame({"name": frame["FULLNAME"], "class": frame["MTFCC"].map(TIGER_CLASSES)})
    return to_frame(attrs, frame.geometry.values, {"fields": {"name": "name", "class": "class"}}, "tiger")


def read_union(code: str, cfg: dict, log=print) -> gpd.GeoDataFrame:
    """Several layers of one publisher stacked into one frame; source_id is made unique per part."""
    frames = []
    for index, part in enumerate(cfg["parts"]):
        frame = read_source(f"{code}-p{index}", {"name": cfg.get("name"), **part}, log)
        frame["source_id"] = frame["source_id"] + index * 10**10
        frames.append(frame)
    merged = gpd.GeoDataFrame(pd.concat(frames, ignore_index=True), geometry="geometry", crs=4326)
    return dedupe(merged)


def dedupe(frame: gpd.GeoDataFrame) -> gpd.GeoDataFrame:
    """Drop features whose geometry repeats an earlier one, in either direction (LRS layers repeat a road per direction or lane;
    two copies of one road merge into a closed ring in the chain step and the real curves on it are then flagged closed_loop)."""
    geoms = shapely.set_precision(frame.geometry.values, 1e-6)
    forward = shapely.to_wkb(geoms)
    backward = shapely.to_wkb(shapely.reverse(geoms))
    key = np.where(forward <= backward, forward, backward)
    keep = ~pd.Series(key).duplicated().values
    out = frame[keep].reset_index(drop=True)
    out.attrs["duplicates_dropped"] = int((~keep).sum())
    return out


def read_source(code: str, cfg: dict, log=print) -> gpd.GeoDataFrame:
    kind = cfg["type"]
    if kind == "union":
        return read_union(code, cfg, log)
    if kind == "hpms":
        base = code.split("-")[0]
        hpms.download_state(base)
        return dedupe(hpms.read_state(base))
    if kind == "tiger":
        return dedupe(read_tiger(code.split("-")[0], log))
    if kind == "arcgis":
        return dedupe(read_arcgis(code, cfg, log))
    if kind == "file":
        return dedupe(read_file(code, cfg, log))
    raise ValueError(f"unknown source type {kind}")
