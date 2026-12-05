"""Probe an ArcGIS REST layer: field list, count, and the distinct values (with counts) of chosen fields.

    python3 tools/sources/probe.py <layer-url> [field ...] [--where "1=1"]
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import arcgis  # noqa: E402


def probe(url: str, fields: list[str], where: str = "1=1") -> dict:
    info = arcgis.get_json(url, {"f": "json"})
    out = {"name": info.get("name"), "geometryType": info.get("geometryType"), "maxRecordCount": info.get("maxRecordCount"),
           "fields": [(f["name"], f["type"].replace("esriFieldType", "")) for f in info.get("fields", [])],
           "extent": info.get("extent"), "sr": (info.get("extent") or {}).get("spatialReference")}
    out["count"] = arcgis.get_json(url + "/query", {"where": where, "returnCountOnly": "true", "f": "json"}).get("count")
    out["values"] = {}
    out["domains"] = {f["name"]: {str(v["code"]): v["name"] for v in f["domain"].get("codedValues", [])} for f in info.get("fields", []) if f.get("domain") and f["name"] in fields}
    for field in fields:
        try:
            stats = [{"statisticType": "count", "onStatisticField": field, "outStatisticFieldName": "n"}]
            payload = arcgis.get_json(url + "/query", {"where": where, "groupByFieldsForStatistics": field, "outStatistics": json.dumps(stats),
                                                       "orderByFields": "n DESC", "resultRecordCount": 60, "f": "json"})
            out["values"][field] = [(f["attributes"].get(field), f["attributes"]["n"]) for f in payload.get("features", [])]
        except Exception:  # noqa: BLE001
            payload = arcgis.get_json(url + "/query", {"where": where, "outFields": field, "returnDistinctValues": "true",
                                                       "returnGeometry": "false", "resultRecordCount": 60, "f": "json"})
            out["values"][field] = [(f["attributes"].get(field), None) for f in payload.get("features", [])]
    return out


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("url")
    parser.add_argument("fields", nargs="*")
    parser.add_argument("--where", default="1=1")
    args = parser.parse_args()
    print(json.dumps(probe(args.url, args.fields, args.where), indent=None, default=str))
