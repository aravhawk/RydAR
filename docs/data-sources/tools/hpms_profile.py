"""Profile one HPMS_FULL_<ST>_<YEAR> feature class from a local copy of the BTS/NTAD HPMS file geodatabase.

Usage: python hpms_profile.py <path/to/HPMS2024.gdb> <layer>
Needs pyogrio (bundles GDAL). Prints feature count, miles by f_system, and the share of miles
carrying surface_type, speed_limit and curves_a..f, which is what docs/data-sources/STATES.md cites.
"""
import collections
import sys

from pyogrio.raw import read

path, layer = sys.argv[1], sys.argv[2]
cols = ["f_system", "surface_type", "speed_limit", "facility_type", "curves_a", "curves_b", "curves_c",
        "curves_d", "curves_e", "curves_f", "begin_point", "end_point"]
meta, _, _, fields = read(path, layer=layer, columns=cols, read_geometry=False)
f = dict(zip(meta["fields"], fields))
miles = f["end_point"] - f["begin_point"]
total = float(miles.sum())
by_fs = collections.defaultdict(float)
for fs, m in zip(f["f_system"], miles):
    by_fs[int(fs) if fs == fs else -1] += float(m)
print("features", len(miles), "miles", round(total, 1))
print("miles_by_f_system", {k: round(v, 1) for k, v in sorted(by_fs.items())})

def share(col, local_only=False):
    num = den = 0.0
    for fs, v, m in zip(f["f_system"], f[col], miles):
        if local_only and fs != 7:
            continue
        den += m
        if v == v and v is not None and v != 0:
            num += m
    return round(100 * num / den, 1) if den else None

for col in ["surface_type", "speed_limit", "facility_type"]:
    print(col, "pct_miles_coded_all", share(col), "pct_miles_coded_local", share(col, True))
curve = sum(float(m) for m, *cs in zip(miles, *(f[c] for c in cols[4:10])) if any(c == c and c for c in cs))
print("curves_a_f pct_miles_coded", round(100 * curve / total, 2) if total else None)
print("surface_type_values", collections.Counter(int(v) if v == v else None for v in f["surface_type"]).most_common())
