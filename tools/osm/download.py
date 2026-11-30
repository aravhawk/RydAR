#!/usr/bin/env python3
"""Download Geofabrik state extracts (resumable) and Census boundary files.

  python3 tools/osm/download.py AR TX          # extracts into WORK/pbf
  python3 tools/osm/download.py --boundaries   # Census 2023 cartographic county/state boundaries
"""

from __future__ import annotations

import argparse
import hashlib
import os
import json
import sys
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import states  # noqa: E402

WORK = Path(os.environ.get("RYDAR_OSM_WORK", Path.home() / ".capy" / "work" / "ws3"))
CENSUS = "https://www2.census.gov/geo/tiger/GENZ2023/shp"
BOUNDARIES = ["cb_2023_us_county_500k", "cb_2023_us_state_500k"]


def fetch(url: str, dest: Path, attempts: int = 5) -> dict:
    """Download url to dest, resuming a partial .part file. Returns Last-Modified and size."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_suffix(dest.suffix + ".part")
    for attempt in range(attempts):
        try:
            have = part.stat().st_size if part.exists() else 0
            request = urllib.request.Request(url, headers={"Range": f"bytes={have}-"} if have else {})
            with urllib.request.urlopen(request, timeout=120) as response:
                modified = response.headers.get("Last-Modified", "")
                mode = "ab" if response.status == 206 else "wb"
                with open(part, mode) as handle:
                    while chunk := response.read(1 << 20):
                        handle.write(chunk)
            part.rename(dest)
            return {"last_modified": modified, "bytes": dest.stat().st_size}
        except urllib.error.HTTPError as error:
            if error.code == 416 and part.exists():
                part.rename(dest)
                return {"last_modified": "", "bytes": dest.stat().st_size}
            time.sleep(3 * (attempt + 1))
        except Exception:
            time.sleep(3 * (attempt + 1))
    raise RuntimeError(f"download failed: {url}")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(1 << 22):
            digest.update(chunk)
    return digest.hexdigest()


def download_state(code: str, work: Path = WORK) -> Path:
    dest = work / "pbf" / f"{states.slug(code)}-latest.osm.pbf"
    info_path = dest.with_suffix(".json")
    if dest.exists() and info_path.exists():
        return dest
    info = fetch(states.extract_url(code), dest)
    info.update(url=states.extract_url(code), sha256=sha256(dest), downloaded=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
    info_path.write_text(json.dumps(info, indent=1))
    return dest


def download_boundaries(work: Path = WORK) -> Path:
    folder = work / "boundaries"
    for name in BOUNDARIES:
        if not (folder / f"{name}.zip").exists():
            fetch(f"{CENSUS}/{name}.zip", folder / f"{name}.zip")
    return folder


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="*")
    parser.add_argument("--boundaries", action="store_true")
    args = parser.parse_args()
    if args.boundaries:
        print(download_boundaries())
    for code in args.states:
        print(download_state(code.upper()))
