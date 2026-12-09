import bisect
import collections
import contextlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
TIERS = ("all", "le300", "le150", "le100")
BANDS = (50, 100, 150, 300, 600, 1000)
START = b'{"type":"FeatureCollection","features":['
END = b']}'
TILE_START = b'{"type":"Feature","tippecanoe":{"minzoom":'
TILE_PROPS = b'},"properties":'
FEATURE = b',"feature":'
ID = re.compile(rb'"id":"([0-9]+)-[0-9]+-[0-9]+"')
SURFACE = re.compile(rb',"surface":("(?:un)?paved")')
RADIUS = re.compile(rb',"radius_ft":([0-9]+),"deflection_deg":')
GEOMETRY = b',"geometry":{"type":"LineString","coordinates":'


def compact(obj):
    return json.dumps(obj, separators=(",", ":"), ensure_ascii=False).encode()


def encode_ar(features, bounds):
    for row in features:
        p = row["properties"]
        fips = "05" + p["id"].split("-")[0]
        coords = row["geometry"]["coordinates"]
        b = [min(c[0] for c in coords), min(c[1] for c in coords),
             max(c[0] for c in coords), max(c[1] for c in coords)]
        bounds[fips] = merge_bbox(bounds.get(fips, b), b)
        yield p["radius_ft"], compact(row), fips


def merge_bbox(a, b):
    return [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])]


def arkansas(bounds):
    for i in range(1, 5):
        obj = json.loads((ROOT / "input" / f"ar-{i}.geojson").read_bytes())
        yield from encode_ar(obj["features"], bounds)


def rydu(dump):
    with dump.open("rb") as f:
        for line in f:
            prefix, feature = line.split(FEATURE, 1)
            yield float(prefix[16:prefix.index(b",")]), feature[:-2], None


def state(path, source, county_counts, tile_files, wrap):
    counts = [0] * 4
    distribution = [0] * (len(BANDS) + 1)
    vertex_count = 0
    below_600 = 0
    with contextlib.ExitStack() as stack:
        files = [stack.enter_context((path / f"{tier}.geojson").open("wb")) for tier in TIERS]
        for f in files:
            f.write(START)
        for radius, feature, ar_fips in source:
            props, geom = feature.rsplit(GEOMETRY, 1)
            ident = ID.search(props)
            fips = ar_fips or ident[1].decode()
            assert fips[:2] == path.name
            if fips in wrap:
                coords = json.loads(geom[:-2])
                shifted = [lon % 360 for lon, _ in coords]
                wrap[fips][0] = min(wrap[fips][0], min(shifted))
                wrap[fips][1] = max(wrap[fips][1], max(shifted))
            county_counts[fips][0] += 1
            distribution[bisect.bisect_left(BANDS, radius)] += 1
            if radius < 600:
                below_600 += 1
            tier_count = 1
            zoom = 12
            if radius <= 300:
                tier_count, zoom = 2, 11
            if radius <= 150:
                tier_count, zoom = 3, 10
                county_counts[fips][1] += 1
            if radius <= 100:
                tier_count, zoom = 4, 9
            for i in range(tier_count):
                if counts[i]:
                    files[i].write(b",")
                counts[i] += 1
                files[i].write(feature)
            vertex_count += geom.count(b"[") - 1
            tile_line = (TILE_START + str(zoom).encode() + TILE_PROPS + b"{" + ident[0]
                         + b',"radius_ft":' + RADIUS.search(props)[1] + SURFACE.search(props)[0]
                         + b"}" + GEOMETRY + geom + b"\n")
            tile_files[0].write(tile_line)
            if tier_count >= 3:
                tile_files[1].write(tile_line)
            if tier_count >= 4:
                tile_files[2].write(tile_line)
        for f in files:
            f.write(END)
    print(path.name, counts, flush=True)
    return {"counts": counts, "distribution": distribution, "vertices": vertex_count, "below_600": below_600}


def main():
    public = json.loads(Path(sys.argv[1]).read_bytes())
    public_states = {s["name"]: code for code, s in public["states"].items()}
    public_counts = {c["fips"]: c["curves"] for s in public["states"].values() for c in s["counties"]}
    state_fips = {c["fips"][:2]: code for code, s in public["states"].items() for c in s["counties"]}
    assert sum(public_counts.values()) == public["total_curves"]
    assert all(public_states[s["name"]] == state_fips[s["counties"][0]["fips"][:2]] for s in public["states"].values())
    groups = json.loads((ROOT / "dump/groups.json").read_bytes())
    bounds, expected = {}, collections.Counter()
    for g in groups:
        fips, b, n = g["fips"], g["bbox"], g["curves"]
        expected[fips] += n
        bounds[fips] = merge_bbox(bounds.get(fips, b), b)
    wrap = {fips: [360, 0] for fips, b in bounds.items() if b[2] - b[0] > 180}
    counties = collections.defaultdict(lambda: [0, 0])
    metrics = {}
    paths = {p.stem: p for p in (ROOT / "dump").glob("*.ndjson")}
    assert set(paths) == set(state_fips) - {"05"}
    with contextlib.ExitStack() as stack:
        tile_files = [stack.enter_context((ROOT / f"out/{tier}-tiles.ndjson").open("wb"))
                      for tier in ("all", "le150", "le100")]
        for fips in sorted(set(paths) | {"05"}):
            out = ROOT / "out" / "states" / fips
            out.mkdir(parents=True, exist_ok=True)
            metrics[fips] = state(out, arkansas(bounds) if fips == "05" else rydu(paths[fips]), counties, tile_files, wrap)
            metrics[fips]["code"] = state_fips[fips]
            metrics[fips]["public"] = public["states"][state_fips[fips]]["curves"]
    assert {fips: values[0] for fips, values in counties.items() if fips[:2] != "05"} == {
        fips: n for fips, n in expected.items() if n > 0}
    assert sum(m["counts"][0] for fips, m in metrics.items() if fips != "05") == 10339070
    for fips, (west, east) in wrap.items():
        assert east - west < 180
        bounds[fips][0] = (west + 180) % 360 - 180
        bounds[fips][2] = (east + 180) % 360 - 180
    aggregate = {
        "source": "us_exact.rydu + Arkansas legacy v1",
        "columns": ["curves", "radius_le150", "west", "south", "east", "north"],
        "counties": {fips: c + [round(x, 5) for x in bounds[fips]] for fips, c in sorted(counties.items())},
    }
    compare = {fips: [counties.get(fips, [0])[0], public_counts.get(fips, 0)]
               for fips in sorted(counties.keys() | public_counts.keys())}
    for name, obj in [("counts", metrics), ("county-aggregates", aggregate), ("county-compare", compare)]:
        (ROOT / f"out/{name}.json").write_bytes(compact(obj))


if __name__ == "__main__":
    main()
