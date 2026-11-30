#!/usr/bin/env python3
"""Download a stratified subset of the RSCD train set without the 6 GB zip.

RSCD (Mendeley DOI 10.17632/w86hvkrzc5; research-only per the authors' site, see
docs/results/surface-dataset-licenses.md) ships as one zip. This
script reads the zip's central directory (about 57 MB) with an HTTP range
request, picks --per-class images from each train-set class folder with a
fixed seed, and range-downloads only those members. The output keeps the
RSCD folder layout (<class>/<file>.jpg), so train_surface.py and the
dataset registry read it unchanged.

Only members under dataset/train-set/ are taken. The 12 official test
sequences and any validation members are never downloaded here.

    python3 ml/fetch_rscd_subset.py --out ml/data/rscd-subset --per-class 400
"""

from __future__ import annotations

import argparse
import json
import random
import struct
import sys
import time
import urllib.request
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ZIP_URL = (
    "https://data.mendeley.com/public-files/datasets/w86hvkrzc5/files/"
    "ece1801c-6c4c-4150-b7da-9bc78270b3bd/file_downloaded"
)
TRAIN_PREFIX = "dataset/train-set/"


def fetch_range(start: int, end: int, attempts: int = 6) -> bytes:
    """Range request with retries; the host sometimes answers 200 or drops a connection under load."""
    for attempt in range(attempts):
        request = urllib.request.Request(
            ZIP_URL, headers={"Range": f"bytes={start}-{end}", "User-Agent": "Mozilla/5.0"}
        )
        try:
            with urllib.request.urlopen(request, timeout=300) as response:
                if getattr(response, "status", 206) == 206:
                    return response.read()
        except OSError:
            pass
        time.sleep(2 ** attempt)
    raise SystemExit("The dataset server did not honor the range request after retries.")


def zip_size() -> int:
    request = urllib.request.Request(ZIP_URL, headers={"Range": "bytes=0-0", "User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return int(response.headers["Content-Range"].rsplit("/", 1)[1])


def read_central_directory(cache: Path) -> bytes:
    if cache.exists():
        return cache.read_bytes()
    size = zip_size()
    tail = fetch_range(size - 65_536, size - 1)
    at = tail.rfind(b"PK\x06\x06")
    if at < 0:
        raise SystemExit("No zip64 end record; the RSCD file changed.")
    cd_size, cd_offset = struct.unpack_from("<QQ", tail, at + 40)
    blob = fetch_range(cd_offset, cd_offset + cd_size - 1)
    cache.parent.mkdir(parents=True, exist_ok=True)
    cache.write_bytes(blob)
    return blob


def parse_entries(blob: bytes) -> list[tuple[str, int, int, int]]:
    """(name, method, compressed size, local header offset) for each member."""
    entries = []
    at = 0
    while at + 46 <= len(blob) and blob[at : at + 4] == b"PK\x01\x02":
        method, = struct.unpack_from("<H", blob, at + 10)
        comp, uncomp = struct.unpack_from("<II", blob, at + 20)
        name_len, extra_len, comment_len = struct.unpack_from("<HHH", blob, at + 28)
        offset, = struct.unpack_from("<I", blob, at + 42)
        name = blob[at + 46 : at + 46 + name_len].decode("utf-8", "replace")
        extra = blob[at + 46 + name_len : at + 46 + name_len + extra_len]
        cursor = 0
        while cursor + 4 <= len(extra):
            tag, length = struct.unpack_from("<HH", extra, cursor)
            if tag == 1:
                fields = extra[cursor + 4 : cursor + 4 + length]
                values = list(struct.unpack_from("<" + "Q" * (length // 8), fields))
                if uncomp == 0xFFFFFFFF:
                    values.pop(0)
                if comp == 0xFFFFFFFF:
                    comp = values.pop(0)
                if offset == 0xFFFFFFFF:
                    offset = values.pop(0)
            cursor += 4 + length
        entries.append((name, method, comp, offset))
        at += 46 + name_len + extra_len + comment_len
    return entries


def fetch_member(entry: tuple[str, int, int, int]) -> bytes:
    _name, method, comp, offset = entry
    head = fetch_range(offset, offset + 30 + 1024 + comp)
    name_len, extra_len = struct.unpack_from("<HH", head, 26)
    raw = head[30 + name_len + extra_len : 30 + name_len + extra_len + comp]
    return raw if method == 0 else zlib.decompress(raw, -15)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--per-class", type=int, default=400)
    parser.add_argument("--seed", type=int, default=17)
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("--cache", type=Path, default=Path("ml/data/rscd-central-directory.bin"))
    args = parser.parse_args()

    entries = parse_entries(read_central_directory(args.cache))
    by_class: dict[str, list] = {}
    for entry in entries:
        name = entry[0]
        if not name.startswith(TRAIN_PREFIX) or name.endswith("/"):
            continue
        parts = name[len(TRAIN_PREFIX):].split("/")
        if len(parts) < 2:
            continue
        by_class.setdefault(parts[0], []).append(entry)
    if not by_class:
        print("No train-set members found in the central directory.", file=sys.stderr)
        return 1

    rng = random.Random(args.seed)
    chosen = []
    for folder in sorted(by_class):
        members = sorted(by_class[folder])
        rng.shuffle(members)
        chosen.extend((folder, entry) for entry in members[: args.per_class])

    def save(item):
        folder, entry = item
        dest = args.out / folder / Path(entry[0]).name
        if dest.exists():
            return 0
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(fetch_member(entry))
        return 1

    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        written = sum(pool.map(save, chosen))
    summary = {
        "classes": len(by_class),
        "train_members_in_zip": sum(len(v) for v in by_class.values()),
        "chosen": len(chosen),
        "downloaded_now": written,
        "per_class": {folder: min(len(v), args.per_class) for folder, v in sorted(by_class.items())},
        "seed": args.seed,
        "out": str(args.out),
    }
    print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
