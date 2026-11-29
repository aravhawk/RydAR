"""Fallback merging between road sources, used only where the primary source cannot stand alone.

fill_surface:  a primary way with unknown surface takes the surface of the nearest donor way (within 15 m of the
               primary way's midpoint) that has an explicit surface tag. The label records where it came from.
class_surface: functional classes that are paved almost everywhere (HPMS F_SYSTEM 1 to 4: measured unpaved share of
               known sections at most 1.3% across the states checked) are marked paved with surface_source = class.
gap_geometry:  donor ways with no primary road within 15 m (midpoint and both ends) are appended, marked src = donor.
All three are off unless a state's config asks for them; every use is counted in the state's stats.
"""

from __future__ import annotations

import geopandas as gpd
import numpy as np
import pandas as pd
import shapely

METRIC = 5070
NEAR_M = 15.0
PAVED_CLASSES = {"Interstate", "Principal Arterial - Freeway/Expressway", "Principal Arterial", "Minor Arterial"}


def fill_surface(primary: gpd.GeoDataFrame, donor: gpd.GeoDataFrame, donor_name: str = "osm") -> dict:
    """In place. Returns counts."""
    unknown = np.flatnonzero(((primary["surface_class"] == "unknown") | (primary["surface_source"] == "class")).values)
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


def gap_geometry(primary: gpd.GeoDataFrame, donor: gpd.GeoDataFrame, donor_name: str = "osm") -> gpd.GeoDataFrame:
    """Primary plus the donor ways that have no primary road nearby."""
    tree = shapely.STRtree(primary.geometry.to_crs(METRIC).values)
    metric = donor.geometry.to_crs(METRIC).values
    covered = np.ones(len(donor), bool)
    for fraction in (0.0, 0.5, 1.0):
        points = shapely.line_interpolate_point(metric, fraction, normalized=True)
        near = np.zeros(len(donor), bool)
        near[np.unique(tree.query(points, predicate="dwithin", distance=NEAR_M)[0])] = True
        covered &= near
    extra = donor[~covered].copy()
    extra["src"] = donor_name
    out = pd.concat([primary, extra], ignore_index=True)
    out["src"] = out["src"].fillna("hpms")
    return gpd.GeoDataFrame(out, geometry="geometry", crs=4326)
