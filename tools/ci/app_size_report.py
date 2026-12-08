#!/usr/bin/env python3
"""Sizes of an unsigned Release .app: total, compressed (an IPA-like zip), and a per-resource breakdown.

  app_size_report.py --app build/RydAR.xcarchive/Products/Applications/RydAR.app --out build/ws18/size.json

App thinning needs a signed export, so the App Store's per-device download size cannot be computed unsigned. The
compressed Payload zip is the proxy: the App Store delivers a compressed, thinned variant that is at most about this
large for an app with no per-device assets. Categories are by file name and folder.
"""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

BUNDLE_BUDGET_MB = 260
RYDU_BYTES = 197_717_693
RYDU_SHA256 = "d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617"
OTA_MB = 200  # Apple: App Store prompts before a cellular download over 200 MB (developer.apple.com, maximum build file sizes)


def category(path: Path, app: Path) -> str:
    relative = path.relative_to(app).as_posix()
    name = path.name
    if relative.startswith("PlugIns/"):
        return "app extension (Live Activity)"
    if name == "curves.sqlite":
        return "curves.sqlite (Arkansas road data)"
    if name == "curves.rydc":
        return "curves.rydc (compact Arkansas file)"
    if name.endswith(".rydu"):
        return "us.rydu (whole-US road file)"
    if ".mlmodelc" in relative:
        return "Core ML model (RoadSurface.mlmodelc)"
    if name == "Assets.car" or name.endswith((".png", ".jpg")):
        return "asset catalog and images"
    if name.endswith(".json"):
        return "JSON data"
    if name.endswith((".lproj", ".strings", ".stringsdict", ".loctable")) or ".lproj/" in relative:
        return "localizations"
    if name == app.stem or name.endswith(".dylib") or relative.startswith("Frameworks/"):
        return "executable and frameworks"
    return "other"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    app = args.app

    rydu = app / "us.rydu"
    if not rydu.is_file() or rydu.stat().st_size != RYDU_BYTES:
        parser.error("archive is missing the licensed national resource; run tools/ci/fetch_us_rydu.sh before building")
    with rydu.open("rb") as file:
        if hashlib.file_digest(file, "sha256").hexdigest() != RYDU_SHA256:
            parser.error("archive national resource does not match the pinned SHA-256")

    files = [(p, p.stat().st_size) for p in app.rglob("*") if p.is_file() and not p.is_symlink()]
    total = sum(size for _, size in files)
    by_category = {}
    for path, size in files:
        by_category[category(path, app)] = by_category.get(category(path, app), 0) + size
    largest = sorted(files, key=lambda item: -item[1])[:15]

    with tempfile.TemporaryDirectory() as directory:
        payload = Path(directory) / "Payload"
        payload.mkdir()
        shutil.copytree(app, payload / app.name, symlinks=True)
        ipa = Path(directory) / "RydAR-unsigned.ipa"
        subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(payload), str(ipa)], check=True)
        compressed = ipa.stat().st_size
        # Per category compressed estimate: zip each category's files alone.
        compressed_by_category = {}
        for name in by_category:
            members = [p for p, _ in files if category(p, app) == name]
            archive = Path(directory) / "c.zip"
            with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
                for member in members:
                    z.write(member, member.relative_to(app).as_posix())
            compressed_by_category[name] = archive.stat().st_size

    mb = lambda n: round(n / 1_000_000, 2)
    report = {
        "app": app.as_posix(),
        "files": len(files),
        "uncompressed_bytes": total,
        "uncompressed_mb": mb(total),
        "ipa_like_zip_bytes": compressed,
        "ipa_like_zip_mb": mb(compressed),
        "ipa_like_zip_budget_mb": BUNDLE_BUDGET_MB,
        "over_the_air_limit_mb": OTA_MB,
        "headroom_to_limit_mb": round(OTA_MB - mb(compressed), 2),
        "by_category": [{"category": k, "bytes": v, "mb": mb(v), "compressed_mb": mb(compressed_by_category[k])} for k, v in sorted(by_category.items(), key=lambda kv: -kv[1])],
        "largest_files": [{"path": p.relative_to(app).as_posix(), "bytes": s, "mb": mb(s)} for p, s in largest],
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({k: report[k] for k in ("uncompressed_mb", "ipa_like_zip_mb", "headroom_to_limit_mb")}, indent=2))
    for row in report["by_category"]:
        print(f"{row['mb']:8.2f} MB  ({row['compressed_mb']:7.2f} MB zipped)  {row['category']}")

    if compressed > BUNDLE_BUDGET_MB * 1_000_000:
        raise SystemExit(f"IPA-like zip exceeds the {BUNDLE_BUDGET_MB} MB release budget")


if __name__ == "__main__":
    main()
