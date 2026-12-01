#!/usr/bin/env python3
"""Fetch licensed vehicle traces into the replay corpus JSONL format.

Requires NumPy for the comma2k19 NPY pair; NYC uses only the standard library.
Keep the cache and outputs outside the checkout. The .sources.json file beside
the corpus records attribution, source revision and conversion assumptions.
"""

import argparse
import csv
import hashlib
import json
import math
import os
import shutil
import statistics
import tempfile
from bisect import bisect_right
from collections import deque
from datetime import datetime
from pathlib import Path
from urllib.request import Request, urlopen


COMMA_REV = "4c7f1a6e1957745beadc1def0e7225f559b09a2a"
COMMA_ROOT = f"https://raw.githubusercontent.com/commaai/comma2k19/{COMMA_REV}"
COMMA_SAMPLE = (
    f"{COMMA_ROOT}/Example_1/b0c9d2329ad1606b%7C2018-08-02--08-34-47/40"
    "/processed_log/GNSS/live_gnss_ublox"
)
NYC_ROOT = "https://zenodo.org/api/records/6647220"
USER_AGENT = "RydAR-corpus-fetch/1.0 (+https://github.com/aravhawk/rydar)"


def download(url, path, md5=None):
    def valid(file):
        if not file.is_file():
            return False
        if md5 is None:
            return True
        with file.open("rb") as stream:
            return hashlib.file_digest(stream, "md5").hexdigest() == md5

    if valid(path):
        return path
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(dir=path.parent)
    temporary = Path(temporary)
    try:
        with os.fdopen(fd, "wb") as output:
            with urlopen(Request(url, headers={"User-Agent": USER_AGENT}), timeout=45) as response:
                shutil.copyfileobj(response, output)
        if not valid(temporary):
            raise ValueError(f"Checksum mismatch for {url}")
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)
    return path


def displacement(a, b):
    mean_lat = math.radians((a[1] + b[1]) / 2)
    east = (b[2] - a[2]) * math.cos(mean_lat) * 111_195
    north = (b[1] - a[1]) * 111_195
    return east, north


def comma_rows(cache):
    try:
        import numpy as np
    except ImportError as error:
        raise ValueError("Install NumPy to fetch the comma2k19 receiver arrays") from error
    times = np.load(download(f"{COMMA_SAMPLE}/t", cache / "comma-ublox-t.npy"), allow_pickle=False)
    values = np.load(download(f"{COMMA_SAMPLE}/value", cache / "comma-ublox-value.npy"), allow_pickle=False)
    if times.ndim != 1 or values.shape != (len(times), 6):
        raise ValueError("Unexpected comma2k19 GNSS array dimensions")
    return [
        (float(t), float(lat), float(lon), float(speed), float(course))
        for t, (lat, lon, speed, _, _, course) in zip(times, values)
    ]


def nyc_rows(path):
    gps, obd = [], []
    with path.open(newline="") as stream:
        for row in csv.reader(stream):
            if not row or row[0] not in {"GPS", "OBD"}:
                continue
            dt = datetime.fromisoformat(row[1])
            t = (dt - datetime(1970, 1, 1)).total_seconds()
            if row[0] == "GPS":
                gps.append((t, float(row[2]), float(row[3])))
            else:
                speed = float(row[3]) / 3.6
                if math.isfinite(speed) and speed >= 0:
                    obd.append((t, speed))
    obd.sort()
    times = [t for t, _ in obd]
    history = deque()
    for point in gps:
        t = point[0]
        while history and t - history[0][0] > 5:
            history.popleft()
        course = -1.0
        for previous in reversed(history):
            east, north = displacement(previous, point)
            if math.hypot(east, north) >= 3:
                course = math.degrees(math.atan2(east, north)) % 360
                break
        history.append(point)
        i = bisect_right(times, t) - 1
        speed = obd[i][1] if i >= 0 and t - times[i] <= 0.25 else -1.0
        yield (*point, speed, course)


def make_drive(id_, source, state, scenario, rows, native):
    fixes, dts = [], []
    start = previous_t = previous = None
    station = 0.0
    last_bucket = -1
    for row in rows:
        t, lat, lon, speed, course = row
        if not all(map(math.isfinite, row)) or abs(lat) > 90 or abs(lon) > 180:
            continue
        if previous_t is not None:
            if t <= previous_t:
                continue
            dts.append(t - previous_t)
        previous_t = t
        if start is None:
            start = t
        elapsed = t - start
        bucket = math.floor(elapsed)
        if not native and bucket == last_bucket:
            continue
        last_bucket = bucket
        if previous is not None:
            station += math.hypot(*displacement(previous, row))
        previous = row
        fixes.append(dict(t=round(elapsed, 6), lat=lat, lon=lon,
                          speed=speed if speed >= 0 else -1.0,
                          course=course if 0 <= course <= 360 else -1.0,
                          hacc=5.0, sacc=1.0, age=0.0, s_m=round(station, 3)))
    if len(fixes) < 2:
        raise ValueError(f"{id_} has fewer than two usable fixes")
    return {
        "id": id_, "source": {"kind": "recorded_gps", "provider": source},
        "state": state, "states": [state], "scenario": scenario, "fixes": fixes,
        "duration_s": fixes[-1]["t"], "km": round(station / 1000, 6),
        "native_fixes": len(dts) + 1, "native_median_interval_s": round(statistics.median(dts), 6),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", choices=("comma2k19", "nyc"), action="append",
                        help="Repeat to select both; defaults to both.")
    parser.add_argument("--cache-dir", type=Path, default=Path.home() / ".capy/work/ws23/sources")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--native", action="store_true",
                        help="Keep native cadence instead of the first observed fix in each elapsed second.")
    args = parser.parse_args()
    checkout = Path(__file__).resolve().parents[2]
    if any(p.resolve().is_relative_to(checkout) for p in (args.cache_dir, args.out)):
        parser.error("Use a cache and output path outside the git checkout.")
    drives, sources = [], {}
    try:
        selected = args.source or ("comma2k19", "nyc")
        if "comma2k19" in selected:
            drives.append(make_drive("real-ca-comma2k19-40", "comma2k19", "CA", "highway",
                                     comma_rows(args.cache_dir), args.native))
            license_file = download(f"{COMMA_ROOT}/LICENSE", args.cache_dir / "comma-LICENSE")
            sources["comma2k19"] = {
                "title": "A Commute in Data: The comma2k19 Dataset (comma.ai, 2018)",
                "landing_page": "https://huggingface.co/datasets/commaai/comma2k19",
                "license": "MIT", "license_text": license_file.read_text(),
                "citation": "Harald Schafer, Eder Santana, Andrew Haden, Riccardo Biasini (2018), arXiv:1812.05752",
                "input": f"{COMMA_SAMPLE}/{{t,value}}",
                "transformation": "One u-blox GPS segment; device-boot seconds, speed m/s, measured bearing.",
            }
        if "nyc" in selected:
            record = json.loads(download(NYC_ROOT, args.cache_dir / "nyc.meta.json").read_text())
            if record["metadata"]["license"]["id"] != "cc-by-4.0":
                raise ValueError("Unexpected license in Zenodo 6647220")
            inputs = {}
            sources["nyc"] = {
                "title": "NYC telematics data with asynchronous sampling",
                "citation": "Jinwoo Jang, Patrick Alrassy, Andrew Smyth (2022), doi:10.5281/zenodo.6647220",
                "landing_page": "https://doi.org/10.5281/zenodo.6647220",
                "license": "CC BY 4.0", "license_url": "https://creativecommons.org/licenses/by/4.0/",
                "transformation": "Speed from latest OBD sample within 0.25 s, assuming standard OBD km/h. "
                                  "Course derived from prior GPS displacement of at least 3 m within 5 s.",
                "inputs": inputs,
            }
            for i, item in enumerate(sorted(record["files"], key=lambda f: f["key"]), 1):
                name = item["key"]
                algorithm, _, md5 = item["checksum"].partition(":")
                if Path(name).name != name or not name.endswith(".csv") or algorithm != "md5":
                    raise ValueError(f"Unexpected Zenodo input {name!r}")
                path = download(f"{NYC_ROOT}/files/{name}/content", args.cache_dir / name, md5)
                drive_id = f"real-ny-telematics-{i:02}"
                inputs[drive_id] = {"file": name, "md5": md5}
                drives.append(make_drive(drive_id, "nyc", "NY", "urban", nyc_rows(path), args.native))
    except (KeyError, OSError, ValueError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    rows = [json.dumps(drive, separators=(",", ":"), allow_nan=False) for drive in drives]
    if not args.native:
        pins = json.loads(Path(__file__).with_name("corpus_real_trace_ids.json").read_text())
        expected = {row["id"]: row["jsonl_row_sha256"] for row in pins if row["source"] in selected}
        actual = {drive["id"]: hashlib.sha256(row.encode()).hexdigest()
                  for drive, row in zip(drives, rows, strict=True)}
        if actual != expected:
            parser.error("recorded trace IDs or fix hashes do not match the pinned manifest")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("\n".join(rows) + "\n", encoding="utf-8")
    manifest = args.out.with_suffix(".sources.json")
    manifest.write_text(json.dumps({
        "sources": sources,
        "sampling": "native" if args.native else "first available position in each elapsed-second bin",
        "shared_assumptions": "Rebased relative timestamps; horizontal accuracy 5 m, speed accuracy 1 m/s, "
                              "age 0 s are assumed. -1 marks unavailable speed or course. "
                              "The cumulative GPS distance s_m is not independent route truth.",
        "drives": [{**{k: v for k, v in drive.items() if k != "fixes"},
                    "fixes": len(drive["fixes"])} for drive in drives],
    }, indent=2) + "\n")
    print(f"{len(drives)} drives, {sum(len(drive['fixes']) for drive in drives)} fixes: {args.out}")
    print(f"Attribution and provenance: {manifest}")


if __name__ == "__main__":
    main()
