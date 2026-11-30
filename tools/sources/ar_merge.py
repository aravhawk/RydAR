"""Arkansas final records: the shipped warnable curves keep their ids and geometry, the conflated union adds what the shipped file did not have.

    python3 tools/sources/ar_merge.py <union AR.sqlite> <out AR.sqlite> [shipped curves.sqlite] [contested-ids.txt]

Why: replaying every shipped warnable curve through the app's engine on the union alone left about 15% of drives with a changed or lost warning
(docs/results/ws10-arkansas-continuity.md). The shipped rows are the ground truth for those warnings, so they stay as they are. A union row is
dropped as a duplicate when it is warnable and at least 50% of its length lies within 15 m of a shipped warnable curve. Every other union row is kept
(new roads, non-warnable rows, roads outside the shipped bundle). Provenance: shipped rows carry source 'shipped', union rows keep theirs.
"""

from __future__ import annotations

import json
import shutil
import sqlite3
import sys
from pathlib import Path

import numpy as np
import shapely

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import validate  # noqa: E402

BUFFER_M = 15.0
MIN_COVER = 0.5
NEAR_M = 60.0


def main() -> None:
    union_path, out_path = Path(sys.argv[1]), Path(sys.argv[2])
    shipped_path = Path(sys.argv[3]) if len(sys.argv) > 3 else HERE.parents[1] / "ios" / "RydAR" / "curves.sqlite"
    extra_ids = set(Path(sys.argv[4]).read_text().split()) if len(sys.argv) > 4 else set()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.unlink(missing_ok=True)
    old = validate.load(shipped_path, 5070)
    new = validate.load(union_path, 5070)
    keep_old = old[old["eligible"]].reset_index(drop=True)
    tree = shapely.STRtree(keep_old["geom"].values)
    union_warnable = new["eligible"].values
    drop = np.zeros(len(new), bool)
    src, cand = tree.query(new["geom"].values, predicate="dwithin", distance=BUFFER_M)
    order = np.argsort(src, kind="stable")
    src, cand = src[order], cand[order]
    bounds = np.searchsorted(src, np.arange(len(new) + 1))
    shipped_geoms = keep_old["geom"].values
    for u in np.flatnonzero(union_warnable):
        c = cand[bounds[u]:bounds[u + 1]]
        if not len(c):
            continue
        line = new["geom"].values[u]
        if line.length <= 0:
            continue
        cover = line.intersection(shapely.union_all(shapely.buffer(shipped_geoms[c], BUFFER_M))).length / line.length
        drop[u] = cover >= MIN_COVER
    drop_before = drop.copy()
    if extra_ids:
        contested = keep_old[keep_old["id"].isin(extra_ids)]
        zone = shapely.union_all(shapely.buffer(contested["geom"].values, NEAR_M))
        near = shapely.intersects(new["geom"].values, zone) & union_warnable
        drop |= near
    dropped_ids = set(new["id"].values[drop])
    shutil.copy(union_path, out_path)
    db = sqlite3.connect(out_path)
    db.execute("ATTACH ? AS shipped", (f"file:{shipped_path}?mode=ro",))
    counties = dict(db.execute("SELECT DISTINCT c.county, e.county_fips FROM curves c JOIN curve_extra e USING(id)").fetchall())
    db.executemany("DELETE FROM curve_extra WHERE id = ?", [(i,) for i in dropped_ids])
    db.executemany("DELETE FROM curves WHERE id = ?", [(i,) for i in dropped_ids])
    ids = list(keep_old["id"])
    for start in range(0, len(ids), 20000):
        chunk = ids[start:start + 20000]
        marks = ",".join("?" * len(chunk))
        db.execute(f"INSERT INTO main.curves SELECT * FROM shipped.curves WHERE id IN ({marks})", chunk)
    missing = [c for (c,) in db.execute("SELECT DISTINCT county FROM main.curves WHERE id NOT IN (SELECT id FROM curve_extra)").fetchall() if c not in counties]
    rows = db.execute("SELECT id, county, rd_class FROM main.curves WHERE id NOT IN (SELECT id FROM curve_extra)").fetchall()
    db.executemany("INSERT INTO curve_extra (id, state, county_fips, source, source_id, highway, surface_source, vert_spacing_m) VALUES (?, 'AR', ?, 'shipped', NULL, ?, 'shipped', NULL)",
                   [(i, counties.get(c, "05999"), cls or "") for i, c, cls in rows])
    db.commit()
    total = db.execute("SELECT COUNT(*) FROM main.curves").fetchone()[0]
    extra = db.execute("SELECT COUNT(*) FROM curve_extra").fetchone()[0]
    by_source = dict(db.execute("SELECT source, COUNT(*) FROM curve_extra GROUP BY source").fetchall())
    db.execute("VACUUM")
    db.close()
    stats = json.loads(Path(str(union_path).replace(".sqlite", ".stats.json")).read_text())
    stats.update(curves=total, shipped_warnable_kept=len(keep_old), union_duplicates_dropped=int(drop_before.sum()), union_rows_dropped_near_contested_curves=int(drop.sum() - drop_before.sum()), contested_curves=len(extra_ids), unknown_counties=missing,
                 curves_by_source_final=by_source, note="Arkansas: shipped warnable curves kept with their ids, union rows that duplicate them dropped (tools/sources/ar_merge.py)")
    Path(str(out_path).replace(".sqlite", ".stats.json")).write_text(json.dumps(stats, indent=1))
    print(json.dumps({k: stats[k] for k in ("curves", "shipped_warnable_kept", "union_duplicates_dropped", "union_rows_dropped_near_contested_curves", "unknown_counties", "curves_by_source_final")}), total == extra)


if __name__ == "__main__":
    main()
