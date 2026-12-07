#!/usr/bin/env python3
"""Pull lat, lon and heading out of phone photos and write the signs CSV that validate.py reads.

    python3 tools/advisory_validation/exif_extract.py PHOTO_DIR -o signs.csv [--advisory-from-name]

Reads GPSLatitude/GPSLongitude and GPSImgDirection (the compass direction the camera pointed) from each
JPEG/PNG/TIFF; HEIC works when pillow-heif is installed (pip install pillow-heif), or set the iPhone camera to
Settings > Camera > Formats > Most Compatible. GPSImgDirection is relative to true north when
GPSImgDirectionRef is T and magnetic north when M; magnetic readings are written as-is and flagged in notes
(the difference in Arkansas is a few degrees, well inside the matching tolerance).
advisory_mph is left blank for you to type from the photo, unless --advisory-from-name finds a number followed by
mph in the file name (for example sign_0007_25mph.jpg).
Photos without GPS are still listed, with blank lat/lon and a note, so nothing is silently dropped.
"""
from __future__ import annotations

import argparse
import csv
import re
import sys
from pathlib import Path

from PIL import ExifTags, Image

try:
    import pillow_heif  # type: ignore

    pillow_heif.register_heif_opener()
except ImportError:
    pass

GPS_IFD = 0x8825
EXTS = {".jpg", ".jpeg", ".png", ".tif", ".tiff", ".heic", ".heif"}
COLUMNS = ["lat", "lon", "advisory_mph", "photo_filename", "heading", "notes", "gps_error_m"]


def _deg(value, ref) -> float:
    d, m, s = (float(x) for x in value)
    out = d + m / 60.0 + s / 3600.0
    return -out if str(ref).upper() in ("S", "W") else out


def read_photo(path: Path) -> dict:
    """Returns dict(lat, lon, heading, gps_error_m, note). Missing values are None."""
    out = dict(lat=None, lon=None, heading=None, gps_error_m=None, note="")
    with Image.open(path) as im:
        gps = im.getexif().get_ifd(GPS_IFD)
    if not gps:
        out["note"] = "no GPS in EXIF"
        return out
    try:
        out["lat"] = _deg(gps[2], gps[1])
        out["lon"] = _deg(gps[4], gps[3])
    except (KeyError, TypeError, ValueError):
        out["note"] = "GPS block present but no usable lat/lon"
        return out
    if 17 in gps:
        out["heading"] = round(float(gps[17]) % 360.0, 1)
        if str(gps.get(16, "T")).upper() == "M":
            out["note"] = "heading is magnetic"
    else:
        out["note"] = "no heading in EXIF"
    if 31 in gps:
        out["gps_error_m"] = round(float(gps[31]), 1)
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("photo_dir", type=Path)
    ap.add_argument("-o", "--out", type=Path, default=Path("signs.csv"))
    ap.add_argument("--advisory-from-name", action="store_true")
    a = ap.parse_args(argv)
    photos = sorted(p for p in a.photo_dir.iterdir() if p.suffix.lower() in EXTS)
    rows = []
    for p in photos:
        try:
            r = read_photo(p)
        except Exception as e:  # unreadable image
            r = dict(lat=None, lon=None, heading=None, gps_error_m=None, note=f"unreadable: {e}")
        adv = ""
        if a.advisory_from_name:
            m = re.search(r"(\d{1,2})\s*mph", p.name, re.I)
            adv = m.group(1) if m else ""
        rows.append(dict(lat="" if r["lat"] is None else f"{r['lat']:.6f}", lon="" if r["lon"] is None else f"{r['lon']:.6f}",
                         advisory_mph=adv, photo_filename=p.name, heading="" if r["heading"] is None else r["heading"],
                         notes=r["note"], gps_error_m="" if r["gps_error_m"] is None else r["gps_error_m"]))
    with open(a.out, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS)
        w.writeheader()
        w.writerows(rows)
    missing = sum(1 for r in rows if not r["lat"])
    print(f"{len(rows)} photos, {len(rows) - missing} with GPS, {missing} without. Wrote {a.out}", file=sys.stderr)


if __name__ == "__main__":
    main()
