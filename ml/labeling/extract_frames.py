#!/usr/bin/env python3
"""Pull frames from dashcam or iPhone video for labeling.

    python3 ml/labeling/extract_frames.py ride1.mov ride2.mp4 --out ml/data/arkansas/frames --every 2

For each video it writes JPEGs under <out>/<video name>/, drops frames that
look the same as the last kept frame (a stopped car, an empty highway), and
appends one row per kept frame to <out>/frames.csv:

    image, video, t_sec, abs_time, lat, lon, gps_source

Time and place:
  - abs_time is the video's creation_time tag plus t_sec. iPhone files store the
    time recording started in that tag; some dashcams store the time it ended or
    the file was written. Check one frame against a known stop before trusting it.
  - --gpx FILE interpolates lat/lon at abs_time from a GPX track (for example a
    RydAR drive log or a phone logger). gps_source is "gpx".
  - Without a GPX, an iPhone's com.apple.quicktime.location.ISO6709 tag gives one
    fixed point (where recording began). It is kept and gps_source is
    "video_start_only" so nobody mistakes it for a track.
  - Otherwise lat, lon, and abs_time may be blank.

Needs ffmpeg and ffprobe on PATH (macOS: brew install ffmpeg) and, for the
duplicate check, pillow and numpy. Re-running a video skips it (delete its
folder to redo it).
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
from pathlib import Path

FIELDS = ["image", "video", "t_sec", "abs_time", "lat", "lon", "gps_source"]


def probe(video: Path) -> dict:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", str(video)],
        check=True, capture_output=True, text=True,
    ).stdout
    return json.loads(out)


def parse_iso6709(text: str) -> tuple[float, float] | None:
    """'+36.0625-094.1574+390.000/' to (36.0625, -94.1574)."""
    match = re.match(r"^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)", text.strip())
    return (float(match.group(1)), float(match.group(2))) if match else None


def parse_time(text: str | None) -> datetime | None:
    if not text:
        return None
    try:
        parsed = datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def read_gpx(path: Path) -> list[tuple[datetime, float, float]]:
    points = []
    for element in ET.parse(path).iter():
        if element.tag.endswith("trkpt"):
            stamp = next((c.text for c in element if c.tag.endswith("time")), None)
            when = parse_time(stamp)
            if when:
                points.append((when, float(element.attrib["lat"]), float(element.attrib["lon"])))
    return sorted(points)


def gpx_at(points: list[tuple[datetime, float, float]], when: datetime, max_gap_s: float = 10.0):
    """Linear interpolation; None outside the track or across a gap longer than max_gap_s."""
    if not points or when < points[0][0] or when > points[-1][0]:
        return None
    lo, hi = 0, len(points) - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if points[mid][0] <= when:
            lo = mid
        else:
            hi = mid
    (t0, a0, b0), (t1, a1, b1) = points[lo], points[hi]
    span = (t1 - t0).total_seconds()
    if span > max_gap_s:
        return None
    f = 0.0 if span == 0 else (when - t0).total_seconds() / span
    return a0 + (a1 - a0) * f, b0 + (b1 - b0) * f


def extract(video: Path, folder: Path, every: float, width: int, quality: int) -> list[tuple[Path, float]]:
    """Run ffmpeg once; return (frame path, presentation seconds) pairs."""
    folder.mkdir(parents=True, exist_ok=True)
    select = f"select='isnan(prev_selected_t)+gte(t-prev_selected_t\\,{every})'"
    chain = f"{select},showinfo,scale='min({width},iw)':-2"
    pattern = str(folder / "f%06d.jpg")
    for mode in (["-fps_mode", "vfr"], ["-vsync", "vfr"]):
        proc = subprocess.run(
            ["ffmpeg", "-y", "-i", str(video), "-vf", chain, *mode, "-q:v", str(quality), pattern],
            capture_output=True, text=True,
        )
        if proc.returncode == 0:
            break
    else:
        raise SystemExit(f"ffmpeg failed on {video}:\n{proc.stderr[-800:]}")
    times = [float(m) for m in re.findall(r"pts_time:\s*([0-9.]+)", proc.stderr)]
    frames = sorted(folder.glob("f*.jpg"))
    return list(zip(frames, times))


def thumbnail(path: Path):
    import numpy as np
    from PIL import Image

    with Image.open(path) as image:
        return np.asarray(image.convert("L").resize((32, 18)), dtype=np.float32)


def drop_duplicates(frames: list[tuple[Path, float]], threshold: float) -> list[tuple[Path, float]]:
    """Keep a frame only if its 32x18 grayscale differs from the last kept frame
    by more than threshold (mean absolute difference on a 0-255 scale)."""
    import numpy as np

    kept, last = [], None
    for path, when in frames:
        thumb = thumbnail(path)
        if last is not None and float(np.abs(thumb - last).mean()) < threshold:
            path.unlink()
            continue
        kept.append((path, when))
        last = thumb
    return kept


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("videos", nargs="+", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--every", type=float, default=2.0, help="seconds between candidate frames")
    parser.add_argument("--width", type=int, default=1280, help="downscale frames wider than this")
    parser.add_argument("--quality", type=int, default=3, help="ffmpeg JPEG quality, 2 best to 31 worst")
    parser.add_argument("--dedupe-threshold", type=float, default=4.0, help="0 keeps every frame")
    parser.add_argument("--gpx", type=Path, help="GPX track covering the video")
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    gpx = read_gpx(args.gpx) if args.gpx else []
    index = args.out / "frames.csv"
    new_file = not index.exists()
    with index.open("a", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=FIELDS)
        if new_file:
            writer.writeheader()
        for video in args.videos:
            folder = args.out / video.stem
            if folder.exists() and any(folder.glob("f*.jpg")):
                print(f"skip {video.name}: {folder} already has frames", file=sys.stderr)
                continue
            info = probe(video)
            tags = {k.lower(): v for k, v in info.get("format", {}).get("tags", {}).items()}
            start = parse_time(tags.get("creation_time"))
            fixed = parse_iso6709(tags.get("com.apple.quicktime.location.iso6709", ""))
            frames = extract(video, folder, args.every, args.width, args.quality)
            before = len(frames)
            if args.dedupe_threshold > 0:
                frames = drop_duplicates(frames, args.dedupe_threshold)
            for path, when in frames:
                abs_time = start + timedelta(seconds=when) if start else None
                lat = lon = ""
                source = ""
                at = gpx_at(gpx, abs_time) if gpx and abs_time else None
                if at:
                    lat, lon, source = f"{at[0]:.6f}", f"{at[1]:.6f}", "gpx"
                elif fixed:
                    lat, lon, source = f"{fixed[0]:.6f}", f"{fixed[1]:.6f}", "video_start_only"
                writer.writerow({
                    "image": str(path.relative_to(args.out)),
                    "video": video.stem,
                    "t_sec": f"{when:.2f}",
                    "abs_time": abs_time.isoformat() if abs_time else "",
                    "lat": lat, "lon": lon, "gps_source": source,
                })
            print(f"{video.name}: {before} candidate frames, kept {len(frames)} after duplicate check")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
