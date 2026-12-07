#!/usr/bin/env python3
"""Size of the same payload if each curve record were a BLOB row in SQLite instead of one bit stream.

    python3 tools/compact/sqlite_container_estimate.py out.rydc

Uses the curve count and average bytes per curve of the given pack, random (incompressible) BLOB
bytes of that length, a tile key column and the tile index a lookup needs. Names stay as a
side table. This is a lower bound for the SQLite container: real records would also need their
per-row byte padding and a length for the variable-size fields.
"""
import os
import random
import sqlite3
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rydc  # noqa: E402

pack = rydc.read_pack(sys.argv[1])
n = pack.curve_count
tile_bytes = len(pack.data) - pack.tiles[0][2]
avg = round(tile_bytes / n)
rng = random.Random(1)
with tempfile.TemporaryDirectory() as d:
    path = os.path.join(d, "x.sqlite")
    db = sqlite3.connect(path)
    db.execute("CREATE TABLE curves (tile INTEGER NOT NULL, b BLOB NOT NULL)")
    rows = []
    for key, count, *_ in pack.tiles:
        for _ in range(count):
            rows.append((key, rng.randbytes(avg)))
    db.executemany("INSERT INTO curves VALUES (?, ?)", rows)
    db.execute("CREATE INDEX curves_tile ON curves (tile)")
    db.commit()
    db.execute("VACUUM")
    db.close()
    sqlite_size = os.path.getsize(path)
print(f"curves {n}, average record {avg} B, pack {len(pack.data)} B, SQLite BLOB container lower bound {sqlite_size} B ({sqlite_size / len(pack.data):.2f}x the pack)")
