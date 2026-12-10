#!/usr/bin/env python3
"""Write web/content/curve-totals.json, the curve counts the site quotes, from the published manifest.json.

    python3 tools/curves_hf/export_totals.py                      # fetch the live manifest, write the file
    python3 tools/curves_hf/export_totals.py --manifest PATH      # a local manifest.json
    python3 tools/curves_hf/export_totals.py --check              # fail if the committed file differs from the manifest

Every count on the site comes from that file; nothing is typed into a page by hand. States the manifest lists as
excluded keep the count of the bundled map data, exactly as the map does at runtime.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "web" / "content" / "curve-totals.json"
STATS = ROOT / "web" / "content" / "stats.json"
CONFIG = ROOT / "web" / "public" / "curves-hf" / "config.mjs"


def base_url() -> str:
    for line in CONFIG.read_text().splitlines():
        if "CURVES_BASE_URL" in line and "https://" in line:
            return line.split('"')[1] if '"' in line else line.split("'")[1]
    raise SystemExit("CURVES_BASE_URL not found in web/public/curves-hf/config.mjs")


def load_manifest(source: str | None) -> bytes:
    if source and not source.startswith("http"):
        return Path(source).read_bytes()
    url = source or base_url().rstrip("/") + "/manifest.json"
    with urllib.request.urlopen(url, timeout=60) as response:
        return response.read()


def build(raw: bytes) -> dict:
    manifest = json.loads(raw)
    if manifest.get("schema") != "rydar-curves-tiles" or manifest.get("version") != 1:
        raise SystemExit("unsupported manifest")
    bundled = json.loads(STATS.read_text())["states"]
    by_fips = {state["fips"]: code for code, state in bundled.items()}
    excluded = list(manifest.get("excluded_states") or [])
    covered = set(manifest.get("states") or [])
    counts = {code: 0 for code in bundled}
    for fips, n in manifest["counties"].items():
        code = by_fips.get(fips[:2])
        if code is None:
            raise SystemExit(f"county {fips} is in no state of web/content/stats.json")
        if code in covered:
            counts[code] += n
    for code in excluded:
        counts[code] = bundled[code]["curves"]
    hosted = sum(counts[code] for code in covered)
    if hosted != manifest["totals"]["curves"]:
        raise SystemExit(f"counties add to {hosted}, manifest totals say {manifest['totals']['curves']}")
    states = {code: {"name": bundled[code]["name"], "curves": counts[code], "hosted": code in covered} for code in bundled}
    return {
        "schema_version": 1,
        "generated_by": "python3 tools/curves_hf/export_totals.py",
        "dataset": base_url().split("/datasets/")[1].split("/resolve")[0] if "/datasets/" in base_url() else "",
        "manifest": {
            "sha256": hashlib.sha256(raw).hexdigest(),
            "bytes": len(raw),
            "source": manifest.get("source"),
            "tiles": manifest["totals"]["tiles"],
            "excluded_states": excluded,
        },
        "total": {
            "curves": sum(counts.values()),
            "hosted_curves": hosted,
            "states": len(states),
            "counties": len(manifest["counties"]),
        },
        "states": states,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--manifest", help="path or URL of manifest.json (default: the published dataset)")
    parser.add_argument("--check", action="store_true", help="compare with the committed file instead of writing it")
    args = parser.parse_args()
    text = json.dumps(build(load_manifest(args.manifest)), indent=2, ensure_ascii=False) + "\n"
    if args.check:
        if OUT.read_text() != text:
            print(f"{OUT.relative_to(ROOT)} does not match the manifest: run python3 tools/curves_hf/export_totals.py", file=sys.stderr)
            return 1
        print("curve-totals.json matches the manifest")
        return 0
    OUT.write_text(text)
    print(f"wrote {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
