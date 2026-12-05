#!/usr/bin/env python3
"""Keyboard labeling page for the three road-surface heads. Python standard library only.

    python3 ml/labeling/label_server.py --frames ml/data/arkansas/frames
    # open http://127.0.0.1:8765 in a browser

Reads <frames>/frames.csv (from extract_frames.py) or, when that is missing,
every jpg/png under the folder. Every save appends one JSON line to
<frames>/labels.jsonl, so closing the tab or killing the server loses nothing
and the next run resumes at the first unlabeled frame. The last line for an
image wins. --export writes <frames>/labels.csv (the training and evaluation
format) and exits; the page's Export button does the same.

The server listens on 127.0.0.1 only and serves only files under the frames folder.
"""

from __future__ import annotations

import argparse
import csv
import json
import mimetypes
import random
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlparse

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from labels import FRICTION, MATERIAL, UNEVEN  # noqa: E402

HEADS = {"material": MATERIAL, "friction": FRICTION, "uneven": UNEVEN}
CONTEXT = {
    "lighting": ("day", "dusk", "night", "glare"),
    "weather": ("clear", "overcast", "rain", "fog", "snow"),
    "camera": ("dash", "phone", "other"),
    "road": ("highway", "city", "rural", "gravel"),
}
EXPORT_FIELDS = ["image", "material", "friction", "uneven", "group", "crop", "lighting", "weather", "camera", "road", "video", "t_sec", "lat", "lon", "note"]
IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png"}


def load_frames(folder: Path) -> list[dict]:
    index = folder / "frames.csv"
    if index.exists():
        with index.open(newline="") as handle:
            return [row for row in csv.DictReader(handle) if (folder / row["image"]).exists()]
    return [
        {"image": str(p.relative_to(folder)), "video": p.parent.name if p.parent != folder else ""}
        for p in sorted(folder.rglob("*"))
        if p.suffix.lower() in IMAGE_SUFFIXES
    ]


def validate(record: dict) -> dict:
    """Check one posted label; return the clean record or raise ValueError."""
    clean = {"image": str(record["image"]), "skip": bool(record.get("skip")), "note": str(record.get("note", ""))[:200]}
    for head, classes in HEADS.items():
        value = record.get(head) or ""
        if value and value not in classes:
            raise ValueError(f"{head}: {value!r} not in {classes}")
        clean[head] = value
    for key, options in CONTEXT.items():
        value = record.get(key) or ""
        if value and value not in options:
            raise ValueError(f"{key}: {value!r} not in {options}")
        clean[key] = value
    if not clean["skip"] and not any(clean[h] for h in HEADS):
        raise ValueError("Set at least one head, or skip the frame.")
    return clean


class Store:
    def __init__(self, folder: Path):
        self.folder = folder
        self.path = folder / "labels.jsonl"
        self.lock = threading.Lock()
        self.frames = load_frames(folder)
        self.labels: dict[str, dict] = {}
        if self.path.exists():
            for line in self.path.read_text().splitlines():
                if line.strip():
                    record = json.loads(line)
                    self.labels[record["image"]] = record

    def save(self, record: dict) -> dict:
        clean = validate(record)
        if not (self.folder / clean["image"]).exists():
            raise ValueError("Unknown image")
        with self.lock, self.path.open("a") as handle:
            handle.write(json.dumps(clean) + "\n")
            self.labels[clean["image"]] = clean
        return clean

    def export(self) -> Path:
        out = self.folder / "labels.csv"
        by_image = {f["image"]: f for f in self.frames}
        with self.lock, out.open("w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=EXPORT_FIELDS)
            writer.writeheader()
            for image, label in self.labels.items():
                if label.get("skip") or image not in by_image:
                    continue
                frame = by_image[image]
                writer.writerow({
                    "image": image,
                    **{h: label[h] or "unknown" for h in HEADS},
                    "group": frame.get("video", ""),
                    "crop": "dash",
                    **{k: label.get(k, "") for k in CONTEXT},
                    "video": frame.get("video", ""),
                    "t_sec": frame.get("t_sec", ""),
                    "lat": frame.get("lat", ""),
                    "lon": frame.get("lon", ""),
                    "note": label.get("note", ""),
                })
        return out


def make_handler(store: Store, order: list[int], defaults: dict):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def send(self, code: int, body: bytes, kind: str):
            self.send_response(code)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def json(self, payload, code: int = 200):
            self.send(code, json.dumps(payload).encode(), "application/json")

        def do_GET(self):
            path = unquote(urlparse(self.path).path)
            if path == "/":
                return self.send(200, (HERE / "ui.html").read_bytes(), "text/html; charset=utf-8")
            if path == "/api/state":
                frames = [store.frames[i] for i in order]
                return self.json({"frames": frames, "labels": store.labels, "heads": HEADS, "context": CONTEXT, "defaults": defaults})
            if path.startswith("/img/"):
                target = (store.folder / path[5:]).resolve()
                if store.folder.resolve() not in target.parents or target.suffix.lower() not in IMAGE_SUFFIXES or not target.is_file():
                    return self.send(404, b"not found", "text/plain")
                return self.send(200, target.read_bytes(), mimetypes.guess_type(target.name)[0] or "image/jpeg")
            self.send(404, b"not found", "text/plain")

        def do_POST(self):
            length = int(self.headers.get("Content-Length", "0"))
            try:
                body = json.loads(self.rfile.read(length) or b"{}")
                if self.path == "/api/label":
                    return self.json({"saved": store.save(body)})
                if self.path == "/api/export":
                    return self.json({"wrote": str(store.export())})
            except (ValueError, KeyError) as error:
                return self.json({"error": str(error)}, 400)
            self.send(404, b"not found", "text/plain")

    return Handler


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--frames", type=Path, required=True)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--shuffle", action="store_true", help="random order (seeded); default is drive order")
    parser.add_argument("--camera", choices=CONTEXT["camera"], default="dash", help="default camera tag")
    parser.add_argument("--export", action="store_true", help="write labels.csv and exit")
    args = parser.parse_args()

    folder = args.frames.resolve()
    if not folder.is_dir():
        print(f"{folder} is not a folder", file=sys.stderr)
        return 1
    store = Store(folder)
    if args.export:
        out = store.export()
        done = sum(1 for v in store.labels.values() if not v.get("skip"))
        print(f"Wrote {out} with {done} labeled frames ({len(store.labels) - done} skipped)")
        return 0
    if not store.frames:
        print("No frames found. Run extract_frames.py first.", file=sys.stderr)
        return 1
    order = list(range(len(store.frames)))
    if args.shuffle:
        random.Random(17).shuffle(order)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), make_handler(store, order, {"camera": args.camera}))
    print(f"{len(store.frames)} frames, {len(store.labels)} already labeled. Open http://127.0.0.1:{args.port}  (Ctrl-C to stop)")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
