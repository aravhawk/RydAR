"""Merging road sources: surface fills and the conflated union network.

fill_surface:  a primary way with unknown surface takes the surface of the nearest donor way (within 15 m of the
               primary way's midpoint) that has an explicit surface tag. The label records where it came from.
class_surface: functional classes that are paved almost everywhere (HPMS F_SYSTEM 1 to 4: measured unpaved share of
               known sections at most 1.3% across the states checked) are marked paved with surface_source = class.
conflate:      the union of several road sources by priority (see its docstring for the rules and thresholds); every kept
               piece is marked src = its layer, every use is counted in the state's stats.
"""

from __future__ import annotations

import geopandas as gpd
import numpy as np
import pandas as pd
import shapely
import shapely.ops

METRIC = 5070
NEAR_M = 15.0
STEP_M = 30.0
ANGLE_DEG = 30.0
MIN_RUN_M = 60.0
SPARSE_M = 25.0
SAMPLES_PER_CHUNK = 250_000
DEFER_SPARSE = {"hpms", "osm", "tiger"}
PAVED_CLASSES = {"Interstate", "Principal Arterial - Freeway/Expressway", "Principal Arterial", "Minor Arterial"}


def fill_surface(primary: gpd.GeoDataFrame, donor: gpd.GeoDataFrame, donor_name: str = "osm", overwrite_src: tuple = ()) -> dict:
    """In place. Returns counts. Ways whose src is in overwrite_src take the donor's surface even when they already have one
    (HPMS surface outranks an OSM tag on OSM-geometry ways)."""
    unknown = np.flatnonzero(((primary["surface_class"] == "unknown") | (primary["surface_source"] == "class") | primary["src"].isin(overwrite_src)).values)
    tagged = donor[(donor["surface_class"] != "unknown") & (donor["surface_source"] != "class")]
    if not len(unknown) or not len(tagged):
        return {"unknown_before": int(len(unknown)), "filled": 0}
    mids = shapely.line_interpolate_point(primary.geometry.iloc[unknown].to_crs(METRIC).values, 0.5, normalized=True)
    tree = shapely.STRtree(tagged.geometry.to_crs(METRIC).values)
    hit_mid, hit_donor = tree.query_nearest(mids, max_distance=NEAR_M, all_matches=False)
    chosen = tagged["surface_class"].values[hit_donor]
    rows = unknown[hit_mid]
    primary.iloc[rows, primary.columns.get_loc("surface_class")] = chosen
    primary.iloc[rows, primary.columns.get_loc("surface_source")] = f"{donor_name}_tag"
    return {"unknown_before": int(len(unknown)), "filled": int(len(rows))}


def class_surface(primary: gpd.GeoDataFrame) -> dict:
    mask = ((primary["surface_class"] == "unknown") & primary["highway"].isin(PAVED_CLASSES)).values
    primary.loc[mask, "surface_class"] = "paved"
    primary.loc[mask, "surface_source"] = "class"
    return {"paved_by_class": int(mask.sum())}


def conflate(layers: list, crs: int = METRIC, step: float = STEP_M, near: float = NEAR_M, angle: float = ANGLE_DEG, min_run: float = MIN_RUN_M,
             sparse_m: float = SPARSE_M, log=print) -> tuple[gpd.GeoDataFrame, list]:
    """Conflated road network from layers = [(name, frame), ...] in priority order (frames are EPSG:4326, standard columns).

    Rules (all thresholds are the module constants above):
      1. Every way is sampled every `step` metres. A sample is covered when a way already kept lies within `near` metres of it
         AND that way's local direction (at its nearest point) agrees with the sample's own direction within `angle` degrees
         (direction only, so opposite-direction duplicates and dual-carriageway twins that run along the kept road count as covered).
      2. A way with no covered sample is kept whole; a way with every sample covered is dropped; otherwise only its uncovered
         runs are kept (each run extended half a step into the covered part so the pieces still touch), and runs shorter than
         `min_run` metres are dropped as slivers. A kept piece keeps its source's attributes and its src label.
      3. Official layers (kinds not in DEFER_SPARSE) rank first, dense or sparse. Among the derived layers (hpms, osm, tiger), ways whose mean
         vertex spacing is above `sparse_m` (the detector's sparse flag) are only tested after the dense ways of every derived layer, so a
         coarse HPMS or TIGER centerline never hides a finer OSM one for the same road; layer order breaks ties. Attributes are not lost:
         the caller fills unknown surface from every layer afterwards (fill_surface).
    Returns (union, stats) with one stats row per layer: km in, km kept, km covered by higher-ranked geometry, km dropped as slivers.
    """
    columns = ["geometry", "highway", "surface_class", "surface_source", "design", "label", "source_id", "maxspeed"]
    layers = [(name, frame[columns]) for name, frame in layers]
    layers = [(name, frame.explode(index_parts=False, ignore_index=True) if (frame.geom_type != "LineString").any() else frame) for name, frame in layers]
    layers = [(name, frame[frame.geom_type == "LineString"]) for name, frame in layers]
    metric, lengths, sparse = [], [], []
    for _, frame in layers:
        geoms = frame.geometry.to_crs(crs).values
        length = shapely.length(geoms)
        metric.append(geoms)
        lengths.append(length)
        sparse.append(length / np.maximum(shapely.get_num_coordinates(geoms) - 1, 1) > sparse_m)
    rad = np.deg2rad(angle)
    kept_metric: list = []
    pieces_out: list = []
    stats = [{"layer": name, "km_in": round(float(lengths[i].sum()) / 1000, 1), "km_dense": round(float(lengths[i][~sparse[i]].sum()) / 1000, 1),
              "km_kept": 0.0, "km_covered": 0.0, "km_slivers_dropped": 0.0} for i, (name, _) in enumerate(layers)]
    deferred = [name in DEFER_SPARSE for name, _ in layers]
    order = [(i, "all") for i in range(len(layers)) if not deferred[i]] + [(i, "dense") for i in range(len(layers)) if deferred[i]] + [(i, "sparse") for i in range(len(layers)) if deferred[i]]
    tree = None
    for li, mode in order:
        rows = np.arange(len(sparse[li])) if mode == "all" else np.flatnonzero(sparse[li] == (mode == "sparse"))
        if not len(rows):
            continue
        keep_whole: list = []
        runs: list = []
        covered_m = sliver_m = 0.0
        if tree is None:
            keep_whole = rows.tolist()
        else:
            count = np.maximum(2, np.ceil(lengths[li][rows] / step).astype(int) + 1)
            bounds = np.searchsorted(np.cumsum(count), np.arange(0, count.sum() + SAMPLES_PER_CHUNK, SAMPLES_PER_CHUNK))
            bounds = np.unique(np.clip(bounds, 0, len(rows)))
            for lo, hi in zip(bounds[:-1], bounds[1:]):
                chunk = rows[lo:hi]
                n = count[lo:hi]
                way_of = np.repeat(np.arange(len(chunk)), n)
                starts = np.cumsum(n) - n
                k = np.arange(n.sum()) - np.repeat(starts, n)
                chunk_len = lengths[li][chunk]
                distance = k / (n[way_of] - 1) * chunk_len[way_of]
                geoms = metric[li][chunk][way_of]
                points = shapely.line_interpolate_point(geoms, distance)
                heading = _heading(geoms, distance, chunk_len[way_of])
                sample, hit = tree.query(points, predicate="dwithin", distance=near)
                hit_distance = shapely.line_locate_point(kept_metric_all[hit], points[sample])
                hit_heading = _heading(kept_metric_all[hit], hit_distance, kept_len_all[hit])
                gap = np.abs((heading[sample] - hit_heading + np.pi / 2) % np.pi - np.pi / 2)
                agree = gap <= rad
                covered = np.zeros(len(points), bool)
                covered[sample[agree]] = True
                share = np.add.reduceat(covered.astype(np.int32), starts) / n
                covered_m += float((share * chunk_len).sum())
                keep_whole.extend(chunk[share == 0].tolist())
                for way in np.flatnonzero((share > 0) & (share < 1)):
                    flags = covered[starts[way]:starts[way] + n[way]]
                    edges = np.flatnonzero(np.diff(np.concatenate(([1], flags.astype(np.int8), [1]))))
                    for first, last in zip(edges[::2], edges[1::2] - 1):
                        length = chunk_len[way]
                        begin = 0.0 if first == 0 else max(first * length / (n[way] - 1) - step / 2, 0.0)
                        end = length if last == n[way] - 1 else min(last * length / (n[way] - 1) + step / 2, length)
                        if end - begin < min_run:
                            sliver_m += end - begin
                            continue
                        runs.append((int(chunk[way]), begin, end))
        stats[li]["km_covered"] += round(covered_m / 1000, 2)
        stats[li]["km_slivers_dropped"] += round(sliver_m / 1000, 2)
        part_metric = [metric[li][keep_whole]] if keep_whole else []
        part_rows = [np.array(keep_whole, dtype=int)] if keep_whole else []
        part_geom_ll = [layers[li][1].geometry.values[keep_whole]] if keep_whole else []
        if runs:
            cut = [shapely.ops.substring(metric[li][way], begin, end) for way, begin, end in runs]
            good = np.array([geom.geom_type == "LineString" and not geom.is_empty for geom in cut])
            cut_metric = np.empty(len(cut), dtype=object)
            cut_metric[:] = cut
            cut_metric, cut_rows = cut_metric[good], np.array([way for way, _, _ in runs], dtype=int)[good]
            part_metric.append(cut_metric)
            part_rows.append(cut_rows)
            part_geom_ll.append(gpd.GeoSeries(cut_metric, crs=crs).to_crs(4326).values)
        if not part_rows:
            continue
        rows_all = np.concatenate(part_rows)
        pieces_out.append((li, rows_all, np.concatenate(part_geom_ll)))
        kept_metric.append(np.concatenate(part_metric))
        stats[li]["km_kept"] += round(float(shapely.length(kept_metric[-1]).sum()) / 1000, 2)
        kept_metric_all = np.concatenate(kept_metric)
        kept_len_all = shapely.length(kept_metric_all)
        tree = shapely.STRtree(kept_metric_all)
        log(f"conflate {layers[li][0]} ({mode} ways): {len(rows)} ways, {len(rows_all)} pieces kept")
    frames = []
    for li, rows_all, geoms_ll in pieces_out:
        part = layers[li][1].iloc[rows_all].reset_index(drop=True).copy()
        part["geometry"] = geoms_ll
        part["src"] = layers[li][0]
        frames.append(gpd.GeoDataFrame(part, geometry="geometry", crs=4326))
    union = pd.concat(frames, ignore_index=True)
    for row in stats:
        row["union_covers_pct"] = round(min(100.0, 100 * (row["km_kept"] + row["km_covered"]) / max(row["km_in"], 1e-9)), 2)
    return gpd.GeoDataFrame(union, geometry="geometry", crs=4326), stats


def _heading(geoms, distance, length, half: float = 3.0):
    """Direction (radians, 0 to pi) of each line at `distance`, from the points `half` metres either side; NaN when degenerate."""
    before = shapely.line_interpolate_point(geoms, np.clip(distance - half, 0, None))
    after = shapely.line_interpolate_point(geoms, np.minimum(distance + half, length))
    dx, dy = shapely.get_x(after) - shapely.get_x(before), shapely.get_y(after) - shapely.get_y(before)
    out = np.arctan2(dy, dx) % np.pi
    out[(dx == 0) & (dy == 0)] = np.nan
    return out
