"""Probe every state's primary endpoint in docs/data-sources/states.json (ArcGIS layers only) into $WORK/probe/<ST>.json."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import hpms  # noqa: E402
import probe  # noqa: E402

rows = json.loads((HERE.parents[1] / "docs" / "data-sources" / "states.json").read_text())["states"]
out = hpms.WORK / "probe"
out.mkdir(parents=True, exist_ok=True)
for row in rows:
    code = row["state"]
    primary = row.get("primary") or {}
    url = primary.get("endpoint_url") or ""
    if not re.search(r"/(Feature|Map)Server/\d+$", url) or (out / f"{code}.json").exists():
        continue
    try:
        info = probe.probe(url, [])
        names = [f[0] for f in info["fields"]]
        guess = []
        surface = (primary.get("surface") or {}).get("field") or ""
        for token in re.findall(r"[A-Za-z_][A-Za-z0-9_]*", surface):
            if token in names:
                guess.append(token)
        cls = json.dumps((primary.get("fields") or {}).get("class") or "")
        for token in re.findall(r"[A-Za-z_][A-Za-z0-9_]*", cls):
            if token in names and token not in guess and len(guess) < 4:
                guess.append(token)
        info = probe.probe(url, guess[:3])
        (out / f"{code}.json").write_text(json.dumps(info, default=str))
        print(code, info["count"], info["geometryType"], guess[:3], flush=True)
    except Exception as error:  # noqa: BLE001
        print(code, "ERR", str(error)[:160], flush=True)
