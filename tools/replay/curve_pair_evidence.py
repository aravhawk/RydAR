#!/usr/bin/env python3
"""For drives where the two road files named different curves, measure how far apart those curves are.

    python3 tools/replay/curve_pair_evidence.py ios/RydAR/curves.sqlite <synth_tolX.json>
"""
import json
import math
import sqlite3
import sys

db = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
data = json.load(open(sys.argv[2]))


def row(cid):
    r = db.execute("select lat, lon, radius_ft, road_name from curves where id=?", (cid,)).fetchone()
    return r


rows = []
for e in data["differences"]:
    o = [w["curve"] for w in e["old"]]
    n = [w["curve"] for w in e["new"]]
    if len(o) != len(n):
        continue
    for a, b in zip(o, n):
        if a == b:
            continue
        ra, rb = row(a), row(b)
        if not ra or not rb:
            continue
        d = math.hypot((ra[1] - rb[1]) * 111320 * math.cos(math.radians(ra[0])), (ra[0] - rb[0]) * 111320)
        same_road = ra[3] == rb[3]
        rows.append((d, same_road, abs(int(a.split("-")[2]) - int(b.split("-")[2])), abs(ra[2] - rb[2])))
print("pairs of different curves named for the same warning slot:", len(rows))
if rows:
    rows.sort()
    print("distance between the two curves' marker points (m): min %.0f median %.0f max %.0f" % (rows[0][0], rows[len(rows) // 2][0], rows[-1][0]))
    print("same road name:", sum(1 for r in rows if r[1]), "of", len(rows))
    print("curve numbers differ by at most 3:", sum(1 for r in rows if r[2] <= 3), "of", len(rows))
    print("radius differs by under 5 ft:", sum(1 for r in rows if r[3] < 5), "of", len(rows))
