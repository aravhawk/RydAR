"""Arkansas continuity: where does every curve of the shipped curves.sqlite live in the conflated union?

    python3 tools/sources/ar_continuity.py <union AR.sqlite> <out_dir> [shipped curves.sqlite]

Matching rule (all in EPSG:5070 metres), shipped curve s against each union curve u within 15 m:
    cover(s, u) = length of s inside the 15 m buffer of u / length of s
    axial(s, u) = angle between the end-to-end chords of s and u, modulo 180 degrees
u is a counterpart of s when cover >= 0.5 and axial <= 30 degrees. The primary counterpart is the one with the largest cover,
ties broken by the closer radius. A shipped curve is
    exact      its vertex list equals a union curve's (either direction)
    covered    one counterpart covers at least 90% of it
    split      no single counterpart covers 90%, but the counterparts together cover at least 90% (the union cut the road differently)
    partial    counterparts together cover 50% to 90%
    missing    nothing covers 50% (must be 0 for warnable curves)
Writes remap.tsv (old id, primary new id, all new ids, class, cover, radius ratio) and summary.json.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
import shapely

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import validate  # noqa: E402

CRS = 5070
BUFFER_M = 15.0
MIN_COVER = 0.5
FULL_COVER = 0.9
MAX_AXIAL_DEG = 30.0


def chord_angle(line) -> float:
    a, b = shapely.get_coordinates(line)[[0, -1]]
    return float(np.arctan2(b[1] - a[1], b[0] - a[0]))


def axial_diff_deg(a: float, b: float) -> float:
    d = abs(a - b) % np.pi
    return float(np.degrees(min(d, np.pi - d)))


def main() -> None:
    union_path, out_dir = Path(sys.argv[1]), Path(sys.argv[2])
    shipped_path = Path(sys.argv[3]) if len(sys.argv) > 3 else HERE.parents[1] / "ios" / "RydAR" / "curves.sqlite"
    out_dir.mkdir(parents=True, exist_ok=True)
    old = validate.load(shipped_path, CRS)
    new = validate.load(union_path, CRS)
    new_geoms = new["geom"].values
    old_geoms = old["geom"].values
    tree = shapely.STRtree(new_geoms)
    src, cand = tree.query(old_geoms, predicate="dwithin", distance=BUFFER_M)
    order = np.argsort(src, kind="stable")
    src, cand = src[order], cand[order]
    bounds = np.searchsorted(src, np.arange(len(old) + 1))
    new_chord = {}
    exact_keys = {}
    for index, geom in enumerate(new_geoms):
        coords = shapely.get_coordinates(geom)
        exact_keys[np.round(coords, 1).tobytes()] = index
        exact_keys[np.round(coords[::-1], 1).tobytes()] = index
    old_radius = old["radius_ft"].values
    new_radius = new["radius_ft"].values
    new_ids = new["id"].values
    rows = []
    for s in range(len(old)):
        line = old_geoms[s]
        coords = shapely.get_coordinates(line)
        exact = exact_keys.get(np.round(coords, 1).tobytes())
        length = line.length
        pairs = []
        if length > 0:
            candidates = cand[bounds[s]:bounds[s + 1]]
            if len(candidates):
                buffers = shapely.buffer(new_geoms[candidates], BUFFER_M)
                covers = np.array([line.intersection(b).length / length for b in buffers])
                angle_s = chord_angle(line)
                for c, cover in zip(candidates, covers):
                    if cover < MIN_COVER:
                        continue
                    if c not in new_chord:
                        new_chord[c] = chord_angle(new_geoms[c])
                    if axial_diff_deg(angle_s, new_chord[c]) <= MAX_AXIAL_DEG:
                        pairs.append((float(cover), int(c)))
        pairs.sort(key=lambda p: (-p[0], abs(np.log(max(new_radius[p[1]], 1) / max(old_radius[s], 1)))))
        union_cover = 0.0
        if pairs:
            union_cover = line.intersection(shapely.union_all(shapely.buffer(new_geoms[[p[1] for p in pairs]], BUFFER_M))).length / length
        if exact is not None:
            kind = "exact"
            pairs = [(1.0, exact)] + [p for p in pairs if p[1] != exact]
            union_cover = 1.0
        elif pairs and pairs[0][0] >= FULL_COVER:
            kind = "covered"
        elif union_cover >= FULL_COVER:
            kind = "split"
        elif union_cover >= MIN_COVER:
            kind = "partial"
        else:
            kind = "missing"
            pairs = []
        primary = pairs[0][1] if pairs else None
        rows.append({
            "old_id": old["id"].values[s], "warnable": bool(old["eligible"].values[s]), "kind": kind,
            "primary": new_ids[primary] if primary is not None else "", "all": ";".join(new_ids[p[1]] for p in pairs),
            "cover": round(union_cover, 4), "radius_ratio": round(float(new_radius[primary] / old_radius[s]), 4) if primary is not None and old_radius[s] else "",
            "new_warnable": bool(new["eligible"].values[primary]) if primary is not None else False,
        })
    with open(out_dir / "remap.tsv", "w") as handle:
        handle.write("old_id\twarnable\tkind\tprimary_new_id\tall_new_ids\tcover\tradius_ratio\tprimary_new_warnable\n")
        for r in rows:
            handle.write(f"{r['old_id']}\t{int(r['warnable'])}\t{r['kind']}\t{r['primary']}\t{r['all']}\t{r['cover']}\t{r['radius_ratio']}\t{int(r['new_warnable'])}\n")
    summary = {"shipped_rows": len(old), "shipped_warnable": int(old["eligible"].sum()), "union_rows": len(new), "union_warnable": int(new["eligible"].sum())}
    for population in ("all", "warnable"):
        subset = [r for r in rows if population == "all" or r["warnable"]]
        counts = {k: sum(1 for r in subset if r["kind"] == k) for k in ("exact", "covered", "split", "partial", "missing")}
        ratios = np.array([r["radius_ratio"] for r in subset if r["radius_ratio"] != ""], float)
        summary[population] = {
            **counts, "total": len(subset), "primary_not_warnable_in_union": sum(1 for r in subset if r["primary"] and not r["new_warnable"]),
            "radius_ratio_median": float(np.median(ratios)) if len(ratios) else None,
            "radius_within_10pct": round(100 * float(np.mean(np.abs(ratios - 1) <= 0.1)), 2) if len(ratios) else None,
            "radius_within_20pct": round(100 * float(np.mean(np.abs(ratios - 1) <= 0.2)), 2) if len(ratios) else None,
        }
    (out_dir / "summary.json").write_text(json.dumps(summary, indent=1))
    print(json.dumps(summary, indent=1))


if __name__ == "__main__":
    main()
