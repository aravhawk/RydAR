"""Read Argoverse 2 Motion Forecasting scenarios into plain dicts.

Layout (as downloaded from argoverse.org; train and val splits only, because the
AV2 test split hides the future and so has no observed approach):

    <root>/<split>/<scenario_id>/scenario_<scenario_id>.parquet
    <root>/<split>/<scenario_id>/log_map_archive_<scenario_id>.json

Parquet needs pyarrow (`pip install pyarrow`). Everything after this module is
standard library Python.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

from .geometry import resample

CITY_ALIASES = {
    "austin": "austin", "atx": "austin",
    "dearborn": "detroit", "detroit": "detroit", "dtw": "detroit",
    "miami": "miami", "mia": "miami",
    "palo-alto": "palo-alto", "paloalto": "palo-alto", "palo_alto": "palo-alto", "pao": "palo-alto",
    "pittsburgh": "pittsburgh", "pit": "pittsburgh",
    "washington-dc": "washington-dc", "washington_dc": "washington-dc", "wdc": "washington-dc", "dc": "washington-dc",
}

VEHICLE_TYPES = {"vehicle"}
TRACK_CATEGORIES = {1, 2, 3}  # UNSCORED, SCORED, FOCAL in the AV2 schema; 0 (TRACK_FRAGMENT) is dropped


_CATEGORY_NAMES = {"TRACK_FRAGMENT": 0, "UNSCORED_TRACK": 1, "SCORED_TRACK": 2, "FOCAL_TRACK": 3}


def normalize_category(v) -> int:
    """AV2 stores object_category as the TrackCategory value; accept the enum name too."""
    if isinstance(v, str):
        key = v.strip().upper().split(".")[-1]
        return _CATEGORY_NAMES[key] if key in _CATEGORY_NAMES else int(key)
    return int(v)


def normalize_city(name: str) -> str:
    key = str(name).strip().lower()
    if key not in CITY_ALIASES:
        raise ValueError(f"unknown Argoverse 2 city {name!r}")
    return CITY_ALIASES[key]


def scenario_dirs(root: Path, splits=("train", "val")):
    for split in splits:
        base = Path(root) / split
        if not base.is_dir():
            continue
        for d in sorted(base.iterdir()):
            if d.is_dir():
                yield d


def _xy(points):
    out = []
    for p in points:
        if isinstance(p, dict):
            out.append((float(p["x"]), float(p["y"])))
        else:
            out.append((float(p[0]), float(p[1])))
    return out


def centerline_from_boundaries(left, right, step: float = 1.0):
    """Average of the two boundaries after resampling both to the same count."""
    n = max(2, int(round(max(_len(left), _len(right)) / step)) + 1)
    lp = _resample_n(left, n)
    rp = _resample_n(right, n)
    return [((a[0] + b[0]) / 2, (a[1] + b[1]) / 2) for a, b in zip(lp, rp)]


def _len(pts):
    return sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def _resample_n(pts, n):
    total = _len(pts)
    if total == 0:
        return [pts[0]] * n
    out, _ = resample(pts, total / (n - 1))
    while len(out) < n:
        out.append(pts[-1])
    return out[:n]


def load_map(path: Path) -> dict:
    raw = json.loads(Path(path).read_text())
    lanes = {}
    for key, seg in raw.get("lane_segments", {}).items():
        lid = str(seg.get("id", key))
        if seg.get("centerline"):
            center = _xy(seg["centerline"])
        else:
            center = centerline_from_boundaries(_xy(seg["left_lane_boundary"]), _xy(seg["right_lane_boundary"]))
        lanes[lid] = {
            "centerline": center,
            "successors": [str(s) for s in seg.get("successors", [])],
            "predecessors": [str(s) for s in seg.get("predecessors", [])],
            "is_intersection": bool(seg.get("is_intersection", False)),
        }
    return lanes


def load_scenario(scenario_dir: Path) -> dict:
    import pyarrow.parquet as pq  # only this function needs it

    d = Path(scenario_dir)
    sid = d.name
    table = pq.read_table(d / f"scenario_{sid}.parquet").to_pydict()
    tracks: dict[str, dict] = {}
    n = len(table["track_id"])
    for i in range(n):
        # Keep every row. In AV2 train and val, `observed` is False for the 6 s future,
        # which is exactly the approach this label needs.
        tid = str(table["track_id"][i])
        tr = tracks.setdefault(tid, {
            "type": str(table["object_type"][i]).strip().lower().split(".")[-1],
            "category": normalize_category(table["object_category"][i]),
            "t": [], "x": [], "y": [], "vx": [], "vy": [],
        })
        tr["t"].append(int(table["timestep"][i]))
        tr["x"].append(float(table["position_x"][i]))
        tr["y"].append(float(table["position_y"][i]))
        tr["vx"].append(float(table["velocity_x"][i]))
        tr["vy"].append(float(table["velocity_y"][i]))
    for tr in tracks.values():
        order = sorted(range(len(tr["t"])), key=tr["t"].__getitem__)
        for k in ("t", "x", "y", "vx", "vy"):
            tr[k] = [tr[k][j] for j in order]
    return {
        "scenario_id": sid,
        "city": normalize_city(table["city"][0]),
        "tracks": tracks,
        "lanes": load_map(d / f"log_map_archive_{sid}.json"),
    }
