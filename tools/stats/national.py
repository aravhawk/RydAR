"""National and per-state counts for the states that are not measured from a local database.

Inputs, written by the nationwide pipeline (tools/osm/, see docs/NATIONWIDE.md):
  data/state-manifest.json   one pack per state and DC: curve count, source, extract date, sha256, bytes
  data/county-counts.json    per state, per county (Census 2023 boundaries, keyed by FIPS): curve counts

Arkansas is the exception: it is counted from the Arkansas GIS Office database the app ships (generate_stats.py),
and the manifest's OpenStreetMap count for Arkansas is kept only as a comparison.
A state missing from the manifest has no count: status "pending" and no number.
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

from states import BY_CODE

MANIFEST = "data/state-manifest.json"
COUNTY_COUNTS = "data/county-counts.json"


def _sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_external(root: Path) -> tuple[dict, dict]:
    """Returns ({code: record}, generated_from)."""
    records: dict[str, dict] = {}
    provenance: dict = {}
    manifest_path, county_path = root / MANIFEST, root / COUNTY_COUNTS
    counties: dict = {}
    if county_path.exists():
        data = json.loads(county_path.read_text())
        provenance["county_counts"] = {"path": COUNTY_COUNTS, "sha256": _sha(county_path), "generated": data.get("generated"), "source": data.get("source")}
        for code, state in data["states"].items():
            counties[code] = {row["fips"]: {"name": row["name"], "curves": row["curves"]} for row in state["counties"]}
            if sum(row["curves"] for row in counties[code].values()) != state["curves"]:
                raise SystemExit(f"{COUNTY_COUNTS}: {code} counties do not sum to its curves")
    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text())
        provenance["manifest"] = {"path": MANIFEST, "sha256": _sha(manifest_path), "generated": manifest.get("generated"), "version": manifest.get("version"), "curve_definition": manifest.get("curve_definition")}
        for pack in manifest["packs"]:
            code = pack["code"]
            if code not in BY_CODE:
                continue
            if code in counties and sum(row["curves"] for row in counties[code].values()) != pack["curves"]:
                raise SystemExit(f"{code}: manifest says {pack['curves']} curves, {COUNTY_COUNTS} sums to a different number")
            records[code] = {
                "curves": pack["curves"], "status": "pack", "in_app_pack": True,
                "source": pack.get("source", "OpenStreetMap via Geofabrik"), "source_date": pack.get("source_extract_date"),
                "pack_sha256": pack.get("sha256"), "pack_bytes": pack.get("bytes"),
                "counties": counties.get(code),
            }
    return records, provenance


def state_entry(code: str, record: dict | None, arkansas: dict | None) -> dict:
    base = BY_CODE[code]
    entry = {"name": base["name"], "slug": base["slug"], "fips": base["fips"]}
    if arkansas is not None:
        return {**entry, **arkansas}
    if record is None:
        return {**entry, "status": "pending", "curves": None, "paved": None, "unpaved": None, "county_count": None,
                "source": None, "source_date": None, "in_app_pack": False, "counties": None}
    counties = record["counties"]
    return {
        **entry, "status": record["status"], "curves": record["curves"], "paved": None, "unpaved": None,
        "county_count": len(counties) if counties else None, "source": record["source"], "source_date": record["source_date"],
        "in_app_pack": record["in_app_pack"], "pack_sha256": record["pack_sha256"], "pack_bytes": record["pack_bytes"],
        "counties": counties,
    }
