"""Pack every state that has records but no RYDC pack yet, then refresh the committed per-state summaries.

    python3 tools/sources/pack_all.py [--workers 1] [--watch] [ST ...]

Runs beside the build queue: --watch keeps looping until every state has a pack. Records stay on disk (they are the
source of the pack and of any re-validation); delete them with --drop-records once the final manifest is written.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "osm"))
import hpms  # noqa: E402
import states  # noqa: E402

W10 = hpms.WORK
PYPY = os.environ.get("RYDAR_PYPY", str(Path.home() / ".local/share/uv/python/pypy-3.10.16-linux-x86_64-gnu/bin/pypy3.10"))
RESULTS = HERE.parents[1] / "data" / "sources" / "results"


def pending(codes) -> list[str]:
    def stale(c):
        meta = W10 / "packs" / "rydc" / f"{c}.pack.json"
        stats = json.loads((W10 / "records" / f"{c}.stats.json").read_text())
        return not meta.exists() or json.loads(meta.read_text()).get("extract_sha256") != stats.get("extract_sha256")

    todo = [c for c in codes if (W10 / "records" / f"{c}.stats.json").exists() and stale(c)]
    return sorted(todo, key=lambda c: json.loads((W10 / "records" / f"{c}.stats.json").read_text())["curves_clean"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("states", nargs="*")
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--watch", action="store_true")
    args = parser.parse_args()
    codes = [s.upper() for s in args.states] or list(states.STATES)
    while True:
        todo = pending(codes)
        if not todo:
            if not args.watch:
                break
            time.sleep(60)
            continue
        code = todo[0]
        started = time.time()
        subprocess.run([PYPY if os.path.exists(PYPY) else sys.executable, str(HERE.parent / "osm" / "make_packs.py"), code, "--jobs", "1", "--workers", str(args.workers), "--force"],
                       env={**os.environ, "RYDAR_PACK_WORK": str(W10)}, check=True)
        summary = RESULTS / f"{code}.json"
        if summary.exists():
            data = json.loads(summary.read_text())
            data["pack"] = json.loads((W10 / "packs" / "rydc" / f"{code}.pack.json").read_text())
            summary.write_text(json.dumps(data, indent=1))
        print(f"{code} packed in {round(time.time() - started)}s", flush=True)
