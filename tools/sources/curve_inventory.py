"""Validate a state's detected curves against the state's own per-curve inventory (radius or degree of curve).

    python3 tools/sources/curve_inventory.py IA KY MO VA TX

Inventory polylines are downloaded (resumable), reduced to the curves the app cares about (radius 50 to 600 ft, the same
definition as the detector), written as a records file in the curves schema, and compared with the state's records using
the Arkansas match rule (>= 50% of a curve's length within 15 m of the other source's curves, both directions) and the
radius agreement on matched pairs. The inventories are used for validation only: no state's radius is overridden, because
every inventory here is an automated or sampled product of its own (see docs/results/authoritative-road-inventories.md).
Degree of curve (arc definition) converts to radius as R = 5729.578 / D feet.
"""

from __future__ import annotations

import json
import sqlite3
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import adapters  # noqa: E402
import arcgis  # noqa: E402
import hpms  # noqa: E402
import validate  # noqa: E402

W10 = hpms.WORK
RESULTS = HERE.parents[1] / "data" / "sources" / "results"
DEG_TO_FT = 5729.578
INVENTORIES = {
    "IA": {"name": "Iowa DOT RAMS Pathway 2018-2019 Horizontal Curvature (van-measured)", "url": "https://gis.iowadot.gov/agshost/rest/services/RAMS/Pathway_2018_2019_Asset_Collection/MapServer/0",
           "where": "Radius_Feet > 0 AND Radius_Feet < 600", "fields": "OBJECTID,RoadName,Radius_Feet", "radius_ft": "Radius_Feet", "road": "RoadName"},
    "KY": {"name": "KYTC HIS Horizontal Curves (degree of curve, state-maintained system)", "url": "https://services2.arcgis.com/CcI36Pduqd0OR4W9/arcgis/rest/services/Horizontal_Curves_Public/FeatureServer/85",
           "where": "CURVEDEG >= 9.55", "fields": "OBJECTID,RT_DESCR,CURVEDEG", "degree": "CURVEDEG", "road": "RT_DESCR"},
    "MO": {"name": "MoDOT automated horizontal curve inventory (radius assumed feet)", "url": "https://mapping.modot.org/arcgis/rest/services/BusinessInt/SDZCrashToolV2/MapServer/8",
           "where": "RADIUS > 0 AND RADIUS < 600", "fields": "OBJECT_ID,RADIUS", "radius_ft": "RADIUS", "road": None},
    "VA": {"name": "Horizontal Curve Dataset (ODU for VDOT, radius assumed feet)", "url": "https://services.arcgis.com/p5v98VHDX9Atv3l7/arcgis/rest/services/Horizontal_Curve_Dataset_ODU/FeatureServer/0",
           "where": "Radius > 0 AND Radius < 600", "fields": "OBJECTID,Road_Name,Radius", "radius_ft": "Radius", "road": "Road_Name"},
    "TX": {"name": "TxDOT Curves_Experimental (estimated degree of curve, on-system only; statistics only, data not kept)", "url": "https://services.arcgis.com/KTcxiTD9dsQw4r7Z/arcgis/rest/services/Curves_Experimental/FeatureServer/0",
           "where": "EST_CURVE_DEGREE >= 9.55", "fields": "OBJECTID,RTE_RB_NM,EST_CURVE_DEGREE", "degree": "EST_CURVE_DEGREE", "road": "RTE_RB_NM"},
}
SCHEMA = """CREATE TABLE curves (id TEXT PRIMARY KEY, road_name TEXT, surface TEXT, radius_ft REAL, rd_class TEXT, quality_flags TEXT,
closed_loop INTEGER, coordinates_json TEXT, rd_design TEXT DEFAULT '')"""


def build_inventory(code: str, spec: dict) -> Path:
    folder = W10 / "sources" / "inventory" / code
    arcgis.download(spec["url"], folder, where=spec["where"], fields=spec["fields"])
    path = W10 / "records" / f"{code}.inventory.sqlite"
    path.unlink(missing_ok=True)
    connection = sqlite3.connect(path)
    connection.execute(SCHEMA)
    rows = []
    total = 0
    for attrs, geometry in arcgis.read_pages(folder):
        line = adapters.esri_lines(geometry)
        if line is None or line.geom_type != "LineString":
            continue
        radius = attrs[spec["radius_ft"]] if "radius_ft" in spec else DEG_TO_FT / attrs[spec["degree"]]
        if not radius or radius != radius:
            continue
        coords = [[round(x, 6), round(y, 6)] for x, y in line.coords]
        rows.append((f"{code}-inv-{total}", attrs.get(spec["road"]) if spec["road"] else None, "unknown", float(radius), "", "", 0, json.dumps(coords, separators=(",", ":"))))
        total += 1
        if total % 100000 == 0:
            connection.executemany("INSERT INTO curves (id, road_name, surface, radius_ft, rd_class, quality_flags, closed_loop, coordinates_json) VALUES (?,?,?,?,?,?,?,?)", rows)
            rows = []
    connection.executemany("INSERT INTO curves (id, road_name, surface, radius_ft, rd_class, quality_flags, closed_loop, coordinates_json) VALUES (?,?,?,?,?,?,?,?)", rows)
    connection.commit()
    connection.close()
    return path


if __name__ == "__main__":
    for code in [c.upper() for c in sys.argv[1:]]:
        records = W10 / "records" / f"{code}.sqlite"
        out = W10 / "results" / f"{code}.inventory.json"
        if out.exists() or not records.exists():
            continue
        started = time.time()
        inventory = build_inventory(code, INVENTORIES[code])
        count = sqlite3.connect(inventory).execute("SELECT COUNT(*) FROM curves").fetchone()[0]
        crs = validate.CRS_BY_STATE.get(code, 5070)
        result = validate.compare(records, inventory, crs, "ours", "inventory", ("app_eligible_both",))
        result["by_source"] = {}
        connection = sqlite3.connect(records)
        for label, in connection.execute("SELECT DISTINCT source FROM curve_extra").fetchall():
            subset = W10 / "records" / f"{code}.{label}-only.sqlite"
            subset.unlink(missing_ok=True)
            connection.execute("ATTACH ? AS sub", (str(subset),))
            connection.execute("CREATE TABLE sub.curves AS SELECT c.* FROM main.curves c JOIN main.curve_extra e ON e.id = c.id WHERE e.source = ?", (label,))
            connection.commit()
            connection.execute("DETACH sub")
            result["by_source"][label] = validate.compare(subset, inventory, crs, "ours", "inventory", ("app_eligible_both",))["app_eligible_both"]
            subset.unlink(missing_ok=True)
        connection.close()
        result.update(state=code, inventory=INVENTORIES[code]["name"], inventory_url=INVENTORIES[code]["url"], inventory_curves_under_600ft=count, seconds_total=round(time.time() - started, 1))
        out.write_text(json.dumps(result, indent=1))
        summary = RESULTS / f"{code}.json"
        if summary.exists():
            data = json.loads(summary.read_text())
            data["curve_inventory"] = result
            summary.write_text(json.dumps(data, indent=1))
        shutil_target = W10 / "sources" / "inventory" / code
        import shutil

        shutil.rmtree(shutil_target, ignore_errors=True)
        inventory.unlink(missing_ok=True)
        print(code, json.dumps(result["app_eligible_both"]), flush=True)
