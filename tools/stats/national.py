"""National and per-state counts for the states that are not measured from a local database.

Inputs, both optional, both written by the nationwide pipeline (tools/osm/):
  data/state-manifest.json              packs the app can install: per state the curve count, source, sha256
                                        (a pack may also carry "counties": {name: curves | {curves, paved}} and
                                        "paved" / "unpaved" once the pipeline measures them; this reads them if present)
  docs/results/ws3-nationwide.json      per-state results for every state the pipeline has built, including
                                        states without a pack yet (curves_app_eligible)

A state in the manifest is counted from its pack. A built state without a pack is counted from the results file.
A state in neither has no count: it is listed with status "pending" and no number.
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

from states import BY_CODE

MANIFEST = "data/state-manifest.json"
REPORT = "docs/results/ws3-nationwide.json"


def _sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _counties(raw):
    if not raw:
        return None
    out = {}
    for name, value in sorted(raw.items()):
        curves = value["curves"] if isinstance(value, dict) else value
        paved = value.get("paved") if isinstance(value, dict) else None
        out[name] = {"curves": curves, "paved": paved, "unpaved": None if paved is None else curves - paved}
    return out


def load_external(root: Path) -> tuple[dict, dict]:
    """Returns ({code: record}, generated_from)."""
    records: dict[str, dict] = {}
    provenance: dict = {}
    report_path, manifest_path = root / REPORT, root / MANIFEST
    if report_path.exists():
        report = json.loads(report_path.read_text())
        provenance["report"] = {"path": REPORT, "sha256": _sha(report_path), "generated_utc": report.get("generated_utc")}
        for row in report["states"]:
            if row["code"] not in BY_CODE or row.get("curves_app_eligible") is None:
                continue
            records[row["code"]] = {
                "curves": row["curves_app_eligible"], "status": "built", "in_app_pack": False,
                "source": "OpenStreetMap via Geofabrik", "source_date": _http_date(row.get("extract_last_modified")),
                "pack_sha256": None, "pack_bytes": None, "counties": None, "paved": None, "unpaved": None,
                "origin": REPORT,
            }
    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text())
        provenance["manifest"] = {"path": MANIFEST, "sha256": _sha(manifest_path), "generated": manifest.get("generated"), "version": manifest.get("version")}
        for pack in manifest["packs"]:
            if pack["code"] not in BY_CODE:
                continue
            records[pack["code"]] = {
                "curves": pack["curves"], "status": "pack", "in_app_pack": True,
                "source": pack.get("source", "OpenStreetMap via Geofabrik"), "source_date": pack.get("source_extract_date"),
                "pack_sha256": pack.get("sha256"), "pack_bytes": pack.get("bytes"),
                "counties": _counties(pack.get("counties")), "paved": pack.get("paved"), "unpaved": pack.get("unpaved"),
                "origin": MANIFEST,
            }
    return records, provenance


def _http_date(value):
    if not value:
        return None
    import email.utils
    import time
    return time.strftime("%Y-%m-%d", email.utils.parsedate(value))


def state_entry(code: str, record: dict | None, arkansas: dict | None) -> dict:
    base = BY_CODE[code]
    entry = {"name": base["name"], "slug": base["slug"], "fips": base["fips"]}
    if arkansas is not None:
        return {**entry, **arkansas}
    if record is None:
        return {**entry, "status": "pending", "curves": None, "paved": None, "unpaved": None, "county_count": None,
                "source": None, "source_date": None, "in_app_pack": False, "counties": None}
    counties = record["counties"]
    paved = record["paved"]
    unpaved = record["unpaved"] if record["unpaved"] is not None else (None if paved is None else record["curves"] - paved)
    return {
        **entry, "status": record["status"], "curves": record["curves"], "paved": paved, "unpaved": unpaved,
        "county_count": len(counties) if counties else None, "source": record["source"], "source_date": record["source_date"],
        "in_app_pack": record["in_app_pack"], "pack_sha256": record["pack_sha256"], "pack_bytes": record["pack_bytes"],
        "counties": counties,
    }
