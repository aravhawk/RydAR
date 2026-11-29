"""Paginated ArcGIS REST downloader (FeatureServer or MapServer layer), resumable.

Pages are fetched with OBJECTID keyset paging (where <filter> AND <oid> > last, ordered by oid), so a
page is never repeated or skipped when the server's offset paging is slow or capped. Each page is
written as pages/<NNNNN>.jsonl.gz holding one compact feature per line {"a": attributes, "g": geometry}.
A finished download has DONE next to the pages. Re-running resumes after the last page on disk.

    python3 tools/sources/arcgis.py <layer-url> <out-dir> --where "STATE_ID=5" --fields A,B,C
"""

from __future__ import annotations

import argparse
import gzip
import json
import os
import time
from pathlib import Path

import requests

HEADERS = {"User-Agent": "rydar-data-pipeline/1.0 (+https://github.com/aravhawk/rydar)"}


def get_json(url: str, params: dict, tries: int = 8, timeout: int = 120) -> dict:
    last = None
    for attempt in range(tries):
        try:
            response = requests.post(url, data=params, headers=HEADERS, timeout=timeout)
            response.raise_for_status()
            payload = response.json()
            if "error" in payload:
                raise RuntimeError(str(payload["error"])[:300])
            return payload
        except Exception as error:  # noqa: BLE001
            last = error
            time.sleep(min(60, 2 ** attempt))
    raise RuntimeError(f"{url} failed after {tries} tries: {last}")


def round_geometry(geometry: dict | None) -> dict | None:
    if not geometry:
        return None
    if "paths" in geometry:
        return {"paths": [[[round(x, 6), round(y, 6)] for x, y, *_ in path] for path in geometry["paths"]]}
    if "rings" in geometry:
        return {"rings": [[[round(x, 6), round(y, 6)] for x, y, *_ in ring] for ring in geometry["rings"]]}
    return geometry


def download(layer: str, out_dir: Path, where: str = "1=1", fields: str = "*", oid_field: str | None = None,
             page_size: int | None = None, log=print, out_sr: int = 4326) -> dict:
    """Download every feature matching where. Returns {"features": n, "pages": n, "seconds": s, "resumed": bool}."""
    out_dir = Path(out_dir)
    pages = out_dir / "pages"
    pages.mkdir(parents=True, exist_ok=True)
    done = out_dir / "DONE"
    if done.exists():
        return {**json.loads(done.read_text()), "resumed": True}
    lock = out_dir / "LOCK"
    while lock.exists() and not done.exists():
        try:
            os.kill(int(lock.read_text()), 0)
        except (ProcessLookupError, ValueError):
            break
        time.sleep(20)
    if done.exists():
        return {**json.loads(done.read_text()), "resumed": True}
    lock.write_text(str(os.getpid()))
    try:
        return _download(layer, out_dir, pages, done, where, fields, oid_field, page_size, log, out_sr)
    finally:
        lock.unlink(missing_ok=True)


def _download(layer, out_dir, pages, done, where, fields, oid_field, page_size, log, out_sr) -> dict:
    started = time.time()
    info = get_json(layer, {"f": "json"})
    limit = page_size or int(info.get("maxRecordCount") or 1000)
    oid_field = oid_field or next(f["name"] for f in info["fields"] if f["type"] == "esriFieldTypeOID")
    if fields != "*" and oid_field.lower() not in [f.strip().lower() for f in fields.split(",")]:
        fields = f"{oid_field},{fields}"
    last = -1
    count = 0
    index = 0
    for part in sorted(pages.glob("*.jsonl.gz")):
        index = int(part.name.split(".")[0]) + 1
        meta = part.with_suffix("").with_suffix(".last")
        last = int(meta.read_text()) if meta.exists() else last
        count += int(meta.with_suffix(".n").read_text()) if meta.with_suffix(".n").exists() else 0
    resumed = index > 0
    while True:
        try:
            payload = get_json(layer + "/query", {
                "where": f"({where}) AND {oid_field} > {last}", "outFields": fields, "returnGeometry": "true",
                "outSR": out_sr, "orderByFields": oid_field, "resultRecordCount": limit, "f": "json",
            }, tries=4)
        except RuntimeError:
            if limit <= 100:
                raise
            limit //= 2
            log(f"{out_dir.name}: page size halved to {limit} after a failed request")
            continue
        features = payload.get("features", [])
        if not features:
            break
        tmp = pages / f"{index:05d}.tmp"
        with gzip.open(tmp, "wt", compresslevel=3) as handle:
            for feature in features:
                handle.write(json.dumps({"a": feature["attributes"], "g": round_geometry(feature.get("geometry"))}, separators=(",", ":")) + "\n")
        last = max(int(feature["attributes"][oid_field]) for feature in features)
        count += len(features)
        (pages / f"{index:05d}.last").write_text(str(last))
        (pages / f"{index:05d}.n").write_text(str(len(features)))
        os.replace(tmp, pages / f"{index:05d}.jsonl.gz")
        index += 1
        if index % 50 == 0:
            log(f"{out_dir.name}: {count} features, {index} pages")
        if not payload.get("exceededTransferLimit") and len(features) < limit:
            break
    summary = {"features": count, "pages": index, "seconds": round(time.time() - started, 1), "layer": layer, "where": where}
    done.write_text(json.dumps(summary))
    return {**summary, "resumed": resumed}


def read_pages(out_dir: Path):
    """Yield (attributes, geometry) for every feature in a finished or partial download."""
    for part in sorted((Path(out_dir) / "pages").glob("*.jsonl.gz")):
        with gzip.open(part, "rt") as handle:
            for line in handle:
                row = json.loads(line)
                yield row["a"], row["g"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("layer")
    parser.add_argument("out")
    parser.add_argument("--where", default="1=1")
    parser.add_argument("--fields", default="*")
    parser.add_argument("--oid", default="OBJECTID")
    args = parser.parse_args()
    print(json.dumps(download(args.layer, Path(args.out), args.where, args.fields, args.oid)))
