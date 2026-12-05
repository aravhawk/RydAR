#!/usr/bin/env python3
"""Lay out the static files to upload to a pack host. Nothing is uploaded here.

  python3 tools/osm/stage_upload.py [--out ~/.capy/work/ws3/upload]

  upload/manifest.json                  the manifest (data/state-manifest.json), urls rewritten to the files below
  upload/packs/<ST>-<sha12>.rydc        immutable, named by content, so a new build never overwrites an old file

Serve over HTTPS. Pack files can be cached forever; manifest.json should have a short cache time.
docs/NATIONWIDE.md has the full layout and the app setting that points at it.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import download  # noqa: E402

REPO = Path(__file__).resolve().parents[2]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, default=download.WORK / "upload")
    args = parser.parse_args()
    manifest = json.loads((REPO / "data" / "state-manifest.json").read_text())
    (args.out / "packs").mkdir(parents=True, exist_ok=True)
    for pack in manifest["packs"]:
        name = f"{pack['code']}-{pack['sha256'][:12]}.{pack['format']}"
        shutil.copyfile(download.WORK / "packs" / pack["format"] / f"{pack['code']}.{pack['format']}", args.out / "packs" / name)
        pack["url"] = f"packs/{name}"
    (args.out / "manifest.json").write_text(json.dumps(manifest, separators=(",", ":")))
    total = sum(p.stat().st_size for p in (args.out / "packs").iterdir())
    print(args.out, len(manifest["packs"]), "packs", total, "bytes")


if __name__ == "__main__":
    main()
