#!/usr/bin/env python3
"""How many curves the sharp-turn caution (D2) covers. Reproduces the numbers in docs/maintainers/issue-17/engine-driving-context.md.

Usage: python3 tools/ws15/measure_sharp_turns.py [ios/RydAR/curves.sqlite]

The predicates are ports of canWarn(on:) and SharpTurnCaution.qualifies in ios/RydAR.
"""
import sqlite3
import sys
from collections import Counter

DB = sys.argv[1] if len(sys.argv) > 1 else "ios/RydAR/curves.sqlite"
ALLOWED_DESIGN = {"single carriageway", "dual carriageway", "frontage road", "sc", "dc", "dual carriage"}
HAIRPIN = "lt50ft_corner_or_hairpin"
TOLERATED = {HAIRPIN, "sparse_vertices_gt25m"}
MIN_DEFLECTION = 60.0


def road_screens(closed, rd_class, rd_design):
    if closed:
        return False
    cls = (rd_class or "").lower()
    if "private" in cls or "ramp" in cls:
        return False
    design = (rd_design or "").strip().lower()
    return not design or design in ALLOWED_DESIGN


def can_warn(row):
    flags, radius = (row["quality_flags"] or "").strip(), row["radius_ft"]
    return not flags and not radius < 50 and road_screens(row["closed_loop"], row["rd_class"], row["rd_design"])


def qualifies(row):
    flags = [f.strip() for f in (row["quality_flags"] or "").split(";") if f.strip()]
    if HAIRPIN not in flags or not all(f in TOLERATED for f in flags):
        return False
    if not row["radius_ft"] < 50:
        return False
    if row["deflection_deg"] is None or row["deflection_deg"] < MIN_DEFLECTION:
        return False
    return road_screens(row["closed_loop"], row["rd_class"], row["rd_design"])


con = sqlite3.connect(DB)
con.row_factory = sqlite3.Row
rows = con.execute("SELECT id, radius_ft, deflection_deg, rd_class, rd_design, closed_loop, quality_flags, surface FROM curves").fetchall()
total = len(rows)
warnable = sum(can_warn(r) for r in rows)
under50 = [r for r in rows if r["radius_ft"] < 50]
candidates = [r for r in rows if qualifies(r)]
reasons = Counter()
for r in under50:
    if qualifies(r):
        continue
    flags = [f.strip() for f in (r["quality_flags"] or "").split(";") if f.strip()]
    if r["closed_loop"]:
        reasons["closed loop (cul-de-sac or roundabout)"] += 1
    elif any(f not in TOLERATED for f in flags):
        reasons["ramp or connector flag"] += 1
    elif not road_screens(r["closed_loop"], r["rd_class"], r["rd_design"]):
        reasons["private road, ramp class, or ramp design"] += 1
    else:
        reasons["deflection under 60 degrees"] += 1

print(f"curve rows in the file: {total:,}")
print(f"numeric path today (canWarn): {warnable:,} ({warnable / total:.2%})")
print(f"rows under 50 ft radius: {len(under50):,} ({len(under50) / total:.2%})")
print(f"  covered by the sharp-turn caution: {len(candidates):,} ({len(candidates) / total:.2%} of all rows)")
for reason, count in reasons.most_common():
    print(f"  left out, {reason}: {count:,}")
print(f"candidates by surface: {dict(Counter(r['surface'] for r in candidates))}")
print(f"candidates also carrying sparse_vertices_gt25m: {sum('sparse_vertices_gt25m' in (r['quality_flags'] or '') for r in candidates):,}")
print(f"candidate deflection, min / median / max: {min(r['deflection_deg'] for r in candidates):.0f} / {sorted(r['deflection_deg'] for r in candidates)[len(candidates) // 2]:.0f} / {max(r['deflection_deg'] for r in candidates):.0f} degrees")
