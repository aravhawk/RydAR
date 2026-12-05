"""Probe an ArcGIS REST polyline layer and print one JSON line of facts used in states.json.

Usage: python3 -I arcgis_probe.py <layer_url> [surface_field]
<layer_url> ends in /FeatureServer/<id> or /MapServer/<id>. Standard library only.

Reports: HTTP status of the layer JSON, feature count, maxRecordCount, pagination support,
field names, lastEditDate, the distinct values of the surface field (auto-detected from
field names containing SURF/PAVE when not given), and vertex density from a sample of up
to 300 features fetched at three offsets in WGS84: median vertex spacing in metres and
vertices per km (haversine).
"""
import json
import math
import statistics
import sys
import urllib.parse
import urllib.request

UA = {"User-Agent": "rydar-ws10-research/1.0 (+https://github.com/aravhawk/rydar)"}


def get(url, params=None, timeout=90):
    if params:
        url = url + ("&" if "?" in url else "?") + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.status, json.loads(r.read().decode("utf-8", "replace"))


def hav(a, b):
    lon1, lat1, lon2, lat2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    return 2 * 6371008.8 * math.asin(math.sqrt(h))


def main():
    url = sys.argv[1].rstrip("/")
    out = {"url": url}
    try:
        status, meta = get(url, {"f": "json"})
    except Exception as e:  # noqa: BLE001
        out["error"] = str(e)
        print(json.dumps(out))
        return
    out["http_status"] = status
    if "error" in meta:
        out["error"] = meta["error"]
        print(json.dumps(out))
        return
    fields = [f["name"] for f in meta.get("fields") or []]
    out.update(name=meta.get("name"), geometryType=meta.get("geometryType"), maxRecordCount=meta.get("maxRecordCount"),
               supportsPagination=(meta.get("advancedQueryCapabilities") or {}).get("supportsPagination"),
               lastEditDate=(meta.get("editingInfo") or {}).get("lastEditDate"), fields=fields)
    try:
        _, c = get(url + "/query", {"where": "1=1", "returnCountOnly": "true", "f": "json"})
        out["count"] = c.get("count")
    except Exception as e:  # noqa: BLE001
        out["count_error"] = str(e)
    surf = sys.argv[2] if len(sys.argv) > 2 else next((f for f in fields if ("SURF" in f.upper() or "PAVE" in f.upper())
                                                             and not any(x in f.upper() for x in ("WIDTH", "WDTH", "YR", "YEAR", "DATE", "ID", "COND", "THICK"))), None)
    out["surface_field"] = surf
    if surf:
        dom = next((f.get("domain") for f in meta["fields"] if f["name"] == surf), None)
        if dom and dom.get("codedValues"):
            out["surface_domain"] = {str(cv["code"]): cv["name"] for cv in dom["codedValues"]}
        try:
            stats = json.dumps([{"statisticType": "count", "onStatisticField": surf, "outStatisticFieldName": "n"}])
            _, s = get(url + "/query", {"where": "1=1", "groupByFieldsForStatistics": surf, "outStatistics": stats, "f": "json"})
            out["surface_values"] = {}
            for f in s.get("features", [])[:40]:
                attrs = {k.lower(): v for k, v in f["attributes"].items()}
                out["surface_values"][str(attrs.get(surf.lower()))] = attrs.get("n")
        except Exception as e:  # noqa: BLE001
            out["surface_values_error"] = str(e)
    spacings, verts, km = [], 0, 0.0
    n = out.get("count") or 0
    offsets = [0, n // 2, max(0, n - 100)] if out.get("supportsPagination") and n > 300 else [None]
    for off in offsets:
        p = {"where": "1=1", "outFields": "", "outSR": "4326", "returnGeometry": "true", "f": "json", "resultRecordCount": "100"}
        if off is not None:
            p["resultOffset"] = str(off)
        else:
            p.pop("resultRecordCount")
        try:
            _, q = get(url + "/query", p, timeout=180)
        except Exception as e:  # noqa: BLE001
            out["sample_error"] = str(e)
            continue
        for ft in q.get("features", [])[:100]:
            for path in (ft.get("geometry") or {}).get("paths", []):
                verts += len(path)
                for a, b in zip(path, path[1:]):
                    d = hav(a, b)
                    spacings.append(d)
                    km += d / 1000
    if spacings:
        out["sample_vertices"] = verts
        out["sample_km"] = round(km, 1)
        out["median_vertex_spacing_m"] = round(statistics.median(spacings), 1)
        out["vertices_per_km"] = round(verts / km, 1) if km else None
    print(json.dumps(out))


if __name__ == "__main__":
    main()
