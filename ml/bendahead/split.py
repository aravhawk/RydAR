"""The locked split: which passes train, which validate, which stay sealed.

`split_manifest.json` holds the rule. It was written before any training and
does not depend on the data. `lock` records, once, exactly which examples the
rule put where (counts and sha256 of the sorted example ids), so training and
evaluation can prove they read the same split.

    python -m bendahead.split lock --examples ml/data/bendahead/examples
    python -m bendahead.split verify --examples ml/data/bendahead/examples
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
MANIFEST_PATH = HERE / "split_manifest.json"
LOCK_PATH = HERE / "split_lock.json"


def manifest() -> dict:
    return json.loads(MANIFEST_PATH.read_text())


def manifest_sha256() -> str:
    return hashlib.sha256(MANIFEST_PATH.read_bytes()).hexdigest()


def partition_for_city(city: str, m: dict | None = None) -> str:
    m = m or manifest()
    if city in m["sealed_cities"]:
        return "sealed"
    if city in m["train_cities"]:
        return "train"
    raise ValueError(f"city {city!r} is in neither the train nor the sealed list")


def is_validation(city: str, x: float, y: float, m: dict | None = None) -> bool:
    v = (m or manifest())["validation"]
    tx, ty = math.floor(x / v["tile_m"]), math.floor(y / v["tile_m"])
    h = hashlib.sha256(f"{v['salt']}:{city}:{tx}:{ty}".encode()).digest()
    return int.from_bytes(h[:8], "big") % v["mod"] == v["fold"]


def read_jsonl(path: Path):
    with gzip.open(path, "rt") as f:
        for line in f:
            if line.strip():
                yield json.loads(line)


def write_jsonl(path: Path, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(path, "wt") as f:
        for r in rows:
            f.write(json.dumps(r, separators=(",", ":")) + "\n")


def load_train(examples: Path):
    """Train-city examples, tagged train or val. Never opens the sealed directory."""
    m = manifest()
    out = {"train": [], "val": []}
    for city in m["train_cities"]:
        p = Path(examples) / "train" / f"{city}.jsonl.gz"
        if not p.exists():
            continue
        for r in read_jsonl(p):
            if r["city"] != city:
                raise RuntimeError(f"{p} holds a {r['city']} row")
            out["val" if is_validation(city, r["apex_x"], r["apex_y"], m) else "train"].append(r)
    return out


def load_sealed(examples: Path, city: str, *, unseal: bool):
    if not unseal:
        raise PermissionError("sealed cities are read only by evaluate.py with --unseal")
    m = manifest()
    if city not in m["sealed_cities"]:
        raise ValueError(f"{city} is not sealed")
    return list(read_jsonl(Path(examples) / "sealed" / f"{city}.jsonl.gz"))


def _ids_digest(ids) -> str:
    h = hashlib.sha256()
    for i in sorted(ids):
        h.update(i.encode())
        h.update(b"\n")
    return h.hexdigest()


def compute_lock(examples: Path) -> dict:
    m = manifest()
    parts = {}
    for city in m["train_cities"]:
        p = Path(examples) / "train" / f"{city}.jsonl.gz"
        rows = list(read_jsonl(p)) if p.exists() else []
        for name, keep in (("train", False), ("val", True)):
            ids = [r["example_id"] for r in rows if is_validation(city, r["apex_x"], r["apex_y"], m) == keep]
            parts[f"{city}/{name}"] = {"examples": len(ids), "sha256": _ids_digest(ids)}
    for city in m["sealed_cities"]:
        p = Path(examples) / "sealed" / f"{city}.jsonl.gz"
        # Counting ids is not tuning: no label or score is read here.
        ids = [r["example_id"] for r in read_jsonl(p)] if p.exists() else []
        parts[f"{city}/sealed"] = {"examples": len(ids), "sha256": _ids_digest(ids)}
    return {"manifest_sha256": manifest_sha256(), "partitions": parts}


def verify_lock(examples: Path, lock_path: Path | None = None) -> dict:
    lock_path = Path(lock_path or LOCK_PATH)
    if not lock_path.exists():
        raise RuntimeError(f"{lock_path} is missing: run `python -m bendahead.split lock` before training")
    locked = json.loads(lock_path.read_text())
    now = compute_lock(examples)
    if locked != now:
        diff = [k for k in sorted(set(locked["partitions"]) | set(now["partitions"]))
                if locked["partitions"].get(k) != now["partitions"].get(k)]
        if locked["manifest_sha256"] != now["manifest_sha256"]:
            diff.insert(0, "manifest")
        raise RuntimeError(f"split does not match {lock_path.name}: {', '.join(diff)}")
    return locked


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["lock", "verify"])
    ap.add_argument("--examples", type=Path, required=True)
    ap.add_argument("--lock-path", type=Path, default=None, help="override for tests and synthetic runs")
    a = ap.parse_args(argv)
    lock_path = Path(a.lock_path or LOCK_PATH)
    if a.command == "lock":
        if lock_path.exists():
            raise SystemExit(f"{lock_path} already exists. A split is locked once; delete it only to start a new experiment.")
        lock = compute_lock(a.examples)
        lock_path.parent.mkdir(parents=True, exist_ok=True)
        lock_path.write_text(json.dumps(lock, indent=2) + "\n")
        print(json.dumps(lock, indent=2))
    else:
        verify_lock(a.examples, lock_path)
        print("split matches", lock_path)


if __name__ == "__main__":
    main()
