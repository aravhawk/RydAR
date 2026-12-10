#!/usr/bin/env python3
import argparse
from collections import Counter, OrderedDict, defaultdict
from contextlib import ExitStack
from datetime import datetime, timezone
import gzip
import hashlib
import heapq
import io
import itertools
import json
import math
from pathlib import Path
import pickle
import re
import resource
import sys
import tempfile
from time import perf_counter


ROOT = Path(__file__).resolve().parents[2]
COUNTY_DATA = json.loads((ROOT / "data/county-counts.json").read_bytes())["states"]
FIPS_STATE = {state["counties"][0]["fips"][:2]: code for code, state in COUNTY_DATA.items()}
AR_COUNTIES = {county["name"]: county["fips"] for county in COUNTY_DATA["AR"]["counties"]}
SCALE = 100_000
COLUMNS = ["id", "county", "radius_ft", "deflection_deg", "surface", "road", "path"]
TILE_FIELDS = ["z", "x", "y", "n", "bytes", "sha256", "west", "south", "east", "north"]
TILE_PATH = "tiles/{z}/{x}/{y}.json.gz"
SCHEMA = "rydar-curves-tiles"
RYDU = {
    "release": "data-us-exact-v1",
    "file": "us_exact.rydu",
    "bytes": 197717693,
    "sha256": "d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617",
}
DEFAULT_EXCLUDE = "AR,NJ"
SORT_BATCH = 25_000
AR_HEADER = re.compile(r'\s*\{\s*"type"\s*:\s*"FeatureCollection"\s*,\s*"features"\s*:\s*\[')


def compact(value):
    return json.dumps(value, separators=(",", ":"), ensure_ascii=False, allow_nan=False).encode()


def tile_path(root, z, x, y):
    return root / TILE_PATH.format(z=z, x=x, y=y)


def cell(lon, lat, z):
    lat = math.radians(max(-85.05112878, min(85.05112878, lat)))
    side = 1 << z
    return (
        min(side - 1, max(0, int((lon + 180) / 360 * side))),
        min(side - 1, max(0, int((1 - math.asinh(math.tan(lat)) / math.pi) / 2 * side))),
    )


def delta_path(coords):
    path = []
    last_x = last_y = 0
    for lon, lat in coords:
        x, y = math.floor(lon * SCALE + 0.5), math.floor(lat * SCALE + 0.5)
        path.extend((x - last_x, y - last_y))
        last_x, last_y = x, y
    if len(path) < 4:
        raise ValueError("A curve must have at least two vertices")
    return path


def path_stats(path):
    x, y = path[0], path[1]
    west = east = mid_x = x
    south = north = mid_y = y
    middle = len(path) // 4 * 2
    for i in range(2, len(path), 2):
        x += path[i]
        y += path[i + 1]
        if x < west:
            west = x
        elif x > east:
            east = x
        if y < south:
            south = y
        elif y > north:
            north = y
        if i == middle:
            mid_x, mid_y = x, y
    return mid_x, mid_y, (west, south, east, north)


def merge_bbox(a, b):
    if a is None:
        return b
    return min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])


def array_items(stream, prefix, suffix):
    """Read the objects of a single JSON array without loading the whole file."""
    if isinstance(prefix, str):
        if stream.read(len(prefix)) != prefix:
            raise ValueError("Unexpected JSON array header")
        buf, offset = stream.read(65536), 0
    else:
        buf = stream.read(65536)
        match = prefix.match(buf)
        if match is None:
            raise ValueError("Unexpected JSON array header")
        offset = match.end()
    decoder = json.JSONDecoder()
    separators = " \r\n\t"
    needs_comma = False
    while True:
        if len(buf) - offset < 65536:
            buf, offset = buf[offset:] + stream.read(65536), 0
        while offset < len(buf) and buf[offset] in separators:
            offset += 1
        if buf[offset:offset + 1] == "]":
            if (buf[offset + 1:] + stream.read()).strip() != suffix:
                raise ValueError("Unexpected JSON array footer")
            return
        if needs_comma:
            if buf[offset:offset + 1] != ",":
                raise ValueError("Missing JSON array comma")
            offset += 1
            while offset < len(buf) and buf[offset] in separators:
                offset += 1
        while True:
            try:
                value, offset = decoder.raw_decode(buf, offset)
                break
            except json.JSONDecodeError:
                chunk = stream.read(65536)
                if not chunk:
                    raise
                buf, offset = buf[offset:] + chunk, 0
        yield value
        needs_comma = True


def ndjson_rows(path, state_fips):
    with path.open("rb") as stream:
        for line in stream:
            item = json.loads(line)
            feature = item["feature"]
            p = feature["properties"]
            county = p["id"].split("-", 1)[0]
            if len(county) != 5 or not county.isascii() or not county.isdigit() or county[:2] != state_fips:
                raise ValueError(f"ID {p['id']!r} does not match the state in {path.name}")
            yield make_row(p, county, item["radius_exact"], 0, feature["geometry"])


def arkansas_rows(directory):
    paths = sorted(directory.glob("curves-arkansas-*.geojson"))
    if not paths:
        raise ValueError(f"No Arkansas legacy GeoJSON in {directory}")
    for path in paths:
        with path.open(encoding="utf-8") as stream:
            for feature in array_items(stream, AR_HEADER, "}"):
                p = feature["properties"]
                yield make_row(p, AR_COUNTIES[p["county"]], p["radius_ft"],
                               {"paved": 1, "unpaved": 2}[p["surface"]], feature["geometry"])


def make_row(properties, county, radius, surface, geometry):
    if not math.isfinite(radius) or radius <= 0 or geometry["type"] != "LineString":
        raise ValueError(f"Invalid curve {properties['id']!r}")
    radius = round(radius, 1)
    if radius == int(radius):
        radius = int(radius)
    return [str(properties["id"]), county, radius, math.floor(properties["deflection_deg"] + 0.5),
            surface, properties.get("road") or "", delta_path(geometry["coordinates"])]


class Spools:
    def __init__(self, root):
        self.root = root
        self.handles = OrderedDict()

    def write(self, key, data):
        if key in self.handles:
            stream = self.handles[key]
            self.handles.move_to_end(key)
        else:
            if len(self.handles) == 128:
                self.handles.popitem(last=False)[1].close()
            stream = self.path(key).open("ab")
            self.handles[key] = stream
        stream.write(data)

    def path(self, key):
        return self.root / key

    def __enter__(self):
        return self

    def __exit__(self, *_):
        for stream in self.handles.values():
            stream.close()
        self.handles.clear()


def load_spool(path):
    with path.open("rb") as stream:
        while stream.peek(1):
            yield pickle.load(stream)
    path.unlink()


def spool_name(z, x, y):
    return f"{z}-{x}-{y}"


def leaves(paths, n, node, max_leaf, max_z, spools):
    z, x, y = node
    rows = itertools.chain.from_iterable(map(load_spool, paths))
    if n <= max_leaf or z == max_z:
        yield node, n, rows
        return
    counts = Counter()
    shift = max_z - z - 1
    with spools:
        for entry in rows:
            child = (z + 1, entry[0] >> shift, entry[1] >> shift)
            counts[child] += 1
            spools.write(spool_name(*child), pickle.dumps(entry, protocol=pickle.HIGHEST_PROTOCOL))
    for child, count in sorted(counts.items()):
        yield from leaves([spools.path(spool_name(*child))], count, child, max_leaf, max_z, spools)


def roots(counts, spool_z, max_leaf, spools):
    levels = [Counter() for _ in range(spool_z)] + [counts]
    for z in range(spool_z, 0, -1):
        for (x, y), count in levels[z].items():
            levels[z - 1][x >> 1, y >> 1] += count
    grouped = defaultdict(list)
    for x, y in counts:
        for z, level in enumerate(levels):
            shift = spool_z - z
            cx, cy = x >> shift, y >> shift
            if level[cx, cy] <= max_leaf or z == spool_z:
                grouped[z, cx, cy].append(spools.path(spool_name(spool_z, x, y)))
                break
    for node, paths in sorted(grouped.items()):
        z, x, y = node
        yield node, levels[z][x, y], paths


def sorted_rows(rows, n, spools):
    if n <= SORT_BATCH:
        yield from sorted(rows)
        return
    runs = []
    while batch := list(itertools.islice(rows, SORT_BATCH)):
        path = spools.path(f"sort-{len(runs)}")
        with path.open("wb") as stream:
            for row in sorted(batch):
                pickle.dump(row, stream, protocol=pickle.HIGHEST_PROTOCOL)
        runs.append(path)
    yield from heapq.merge(*(load_spool(path) for path in runs))


def header(z, x, y, n):
    return f'{{"v":1,"z":{z},"x":{x},"y":{y},"n":{n},"c":['


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()[:16]


def write_tile(out, node, n, entries, spools):
    z, x, y = node
    path = tile_path(out, z, x, y)
    path.parent.mkdir(parents=True, exist_ok=True)
    bbox = None
    rows = ((radius, ident, box, line) for _, _, radius, ident, box, line in entries)
    with path.open("wb") as raw, gzip.GzipFile(filename="", fileobj=raw, mode="wb", mtime=0, compresslevel=9) as gz:
        with io.BufferedWriter(gz, 65536) as stream:
            stream.write(header(z, x, y, n).encode())
            for i, (_, _, box, line) in enumerate(sorted_rows(rows, n, spools)):
                if i:
                    stream.write(b",")
                stream.write(line)
                bbox = merge_bbox(bbox, box)
            stream.write(b"]}")
    return [z, x, y, n, path.stat().st_size, digest(path), *(v / SCALE for v in bbox)]


def states_from_counties(counties):
    return sorted({FIPS_STATE[county[:2]] for county in counties})


def summary(values):
    values = sorted(values)
    if not values:
        return dict.fromkeys(("p50", "p95", "max"), 0)
    return {"p50": values[math.ceil(len(values) * .50) - 1],
            "p95": values[math.ceil(len(values) * .95) - 1], "max": values[-1]}


def build(dump_dir, out, arkansas_dir=None, exclude=("AR", "NJ"), only=(), max_leaf=20000, max_z=14, verify=False):
    start = perf_counter()
    out.mkdir(parents=True, exist_ok=True)
    if (out / "manifest.json").exists() or (out / "tiles").exists():
        raise ValueError("Use a fresh output directory (no manifest.json or tiles/)")
    selected = (set(only) or set(COUNTY_DATA)) - set(exclude)
    inputs = []
    for path in sorted(dump_dir.glob("*.ndjson")):
        if path.stem not in FIPS_STATE:
            raise ValueError(f"Expected two-digit state FIPS filename, found {path.name}")
        if FIPS_STATE[path.stem] in selected:
            inputs.append(ndjson_rows(path, path.stem))
    legacy = arkansas_dir is not None and "AR" in selected
    if legacy:
        inputs.append(arkansas_rows(arkansas_dir))
    counties = Counter()
    counts = Counter()
    tiles = []
    with tempfile.TemporaryDirectory(prefix=".spools-", dir=out) as temp:
        spools = Spools(Path(temp))
        spool_z = min(6, max_z)
        shift = max_z - spool_z
        with spools:
            for row in itertools.chain.from_iterable(inputs):
                ident, county, radius, *_ = row
                mx, my, bbox = path_stats(row[-1])
                x, y = cell(mx / SCALE, my / SCALE, max_z)
                cx, cy = x >> shift, y >> shift
                counts[cx, cy] += 1
                counties[county] += 1
                entry = (x, y, radius, ident, bbox, compact(row))
                spools.write(spool_name(spool_z, cx, cy), pickle.dumps(entry, protocol=pickle.HIGHEST_PROTOCOL))
        ingest_seconds = perf_counter() - start
        print(f"Spilled {sum(counties.values()):,} curves in {ingest_seconds:.1f}s", flush=True)
        for root, count, paths in roots(counts, spool_z, max_leaf, spools):
            for node, n, rows in leaves(paths, count, root, max_leaf, max_z, spools):
                tiles.append(write_tile(out, node, n, rows, spools))
    tiles.sort()
    manifest = {
        "schema": SCHEMA,
        "version": 1,
        "source": {"rydu": RYDU, "arkansas_legacy": {"path": "data/arkansas-public-map", "version": 1} if legacy else None},
        "coordinate_scale": SCALE,
        "tile_path": TILE_PATH,
        "columns": COLUMNS,
        "max_leaf_curves": max_leaf,
        "max_z": max_z,
        "states": states_from_counties(counties),
        "excluded_states": sorted(exclude),
        "attribution": "© OpenStreetMap contributors; FHWA HPMS; U.S. Census TIGER/Line; see dataset README for other sources.",
        "license": "ODbL-1.0 for OpenStreetMap-derived data; other sources retain their terms (see dataset README).",
        "totals": {"curves": sum(counties.values()), "tiles": len(tiles), "bytes": sum(t[4] for t in tiles)},
        "counties": dict(sorted(counties.items())),
        "tile_fields": TILE_FIELDS,
        "tiles": tiles,
    }
    manifest_bytes = compact(manifest)
    (out / "manifest.json").write_bytes(manifest_bytes)
    built = perf_counter()
    if verify:
        verify_tiles(out)
    state_counts = Counter()
    for county, count in counties.items():
        state_counts[FIPS_STATE[county[:2]]] += count
    report = {
        **manifest["totals"],
        "curves_per_tile": summary(t[3] for t in tiles),
        "bytes_per_tile": summary(t[4] for t in tiles),
        "manifest_bytes": len(manifest_bytes),
        "states": dict(sorted(state_counts.items())),
        "ingest_seconds": round(ingest_seconds, 3),
        "build_seconds": round(built - start, 3),
        "verify_seconds": round(perf_counter() - built, 3) if verify else None,
        "peak_rss_kb": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
        "built_at": datetime.now(timezone.utc).isoformat(),
    }
    (out / "report.json").write_bytes(compact(report))
    return manifest


def verify_tiles(out):
    manifest = json.loads((out / "manifest.json").read_bytes())
    if (manifest["schema"], manifest["version"], manifest["coordinate_scale"], manifest["tile_path"],
        manifest["columns"], manifest["tile_fields"]) != (SCHEMA, 1, SCALE, TILE_PATH, COLUMNS, TILE_FIELDS):
        raise ValueError("Invalid manifest format")
    counties = Counter()
    cells = {}
    bytes_total = 0
    last_node = None
    max_z = manifest["max_z"]
    max_leaf = manifest["max_leaf_curves"]
    with tempfile.TemporaryDirectory(prefix=".verify-", dir=out) as temp:
        spools = Spools(Path(temp))
        with spools:
            for z, x, y, n, size, sha, *data_bbox in manifest["tiles"]:
                node = z, x, y
                path = tile_path(out, *node)
                if (last_node is not None and node <= last_node or not 0 <= z <= max_z
                        or not (0 <= x < 1 << z and 0 <= y < 1 << z)
                        or n < 1 or (z < max_z and n > max_leaf)):
                    raise ValueError(f"Invalid leaf: {path}")
                cells[node] = n
                last_node = node
                if path.stat().st_size != size or digest(path) != sha:
                    raise ValueError(f"Tile size or SHA-256 mismatch: {path}")
                bytes_total += size
                bbox = order = None
                count = 0
                with gzip.open(path, "rt", encoding="utf-8") as stream:
                    for row in array_items(stream, header(z, x, y, n), "}"):
                        ident, county, radius, deflection, surface, road, vertices = row
                        if (not isinstance(ident, str) or not ident or "\n" in ident or "\r" in ident
                                or not isinstance(county, str) or len(county) != 5 or not county.isascii()
                                or not county.isdigit() or county[:2] not in FIPS_STATE
                                or not math.isfinite(radius) or radius <= 0 or round(radius, 1) != radius
                                or type(deflection) is not int or type(surface) is not int
                                or surface not in ((0, 1, 2) if county[:2] == "05" else (0,))
                                or not isinstance(road, str) or len(vertices) < 4 or len(vertices) % 2
                                or any(type(value) is not int for value in vertices)):
                            raise ValueError(f"Invalid row: {path}")
                        key = radius, ident
                        if order is not None and key < order:
                            raise ValueError(f"Row ordering mismatch: {path}")
                        order = key
                        mx, my, box = path_stats(vertices)
                        if cell(mx / SCALE, my / SCALE, z) != (x, y):
                            raise ValueError(f"Wrong leaf for {ident}: {path}")
                        bbox = merge_bbox(bbox, box)
                        counties[county] += 1
                        count += 1
                        spools.write(str(hash(ident) & 127), ident.encode() + b"\n")
                if count != n or [v / SCALE for v in bbox] != data_bbox:
                    raise ValueError(f"Tile curve count or bbox mismatch: {path}")
        for path in spools.root.iterdir():
            seen = set()
            with path.open("rb") as stream:
                for ident in stream:
                    if ident in seen:
                        raise ValueError(f"Duplicate ID: {ident.decode().strip()}")
                    seen.add(ident)
    parents = Counter()
    for (z, x, y), count in cells.items():
        for parent_z in range(z):
            shift = z - parent_z
            parents[parent_z, x >> shift, y >> shift] += count
    if any(node in cells or count <= max_leaf for node, count in parents.items()):
        raise ValueError("Invalid quadtree split or overlapping leaves")
    if set((out / "tiles").rglob("*.json.gz")) != {tile_path(out, *node) for node in cells}:
        raise ValueError("Tile file set does not match manifest")
    if (dict(counties) != manifest["counties"] or states_from_counties(counties) != manifest["states"]
            or set(manifest["states"]) & set(manifest["excluded_states"])
            or sum(counties.values()) != sum(cells.values())
            or {"curves": sum(counties.values()), "tiles": len(cells), "bytes": bytes_total} != manifest["totals"]):
        raise ValueError("Manifest counts do not match tiles")


def state_list(value):
    states = set(value.upper().split(",")) if value else set()
    if not states <= COUNTY_DATA.keys():
        raise argparse.ArgumentTypeError(f"Unknown USPS codes: {', '.join(sorted(states - COUNTY_DATA.keys()))}")
    return sorted(states)


def main():
    parser = argparse.ArgumentParser(description="Build and optionally verify compact hosted curve tiles")
    parser.add_argument("--dump-dir", type=Path, help="directory of FIPS-named per-state NDJSON")
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--arkansas-dir", type=Path, help="optional Arkansas legacy GeoJSON directory")
    parser.add_argument("--exclude", type=state_list, default=DEFAULT_EXCLUDE, help="USPS exclusion list (default: AR,NJ)")
    parser.add_argument("--only", type=state_list, default="", help="optional USPS inclusion list")
    parser.add_argument("--max-leaf", type=int, default=20000)
    parser.add_argument("--max-z", type=int, default=14)
    parser.add_argument("--verify", action="store_true", help="verify built files; omit --dump-dir to verify an existing build")
    args = parser.parse_args()
    if args.max_leaf < 1 or not 0 <= args.max_z <= 30:
        parser.error("--max-leaf must be positive and --max-z must be between 0 and 30")
    if not args.dump_dir and not args.verify:
        parser.error("--dump-dir is required to build; use --verify alone for an existing output")
    try:
        if args.dump_dir:
            if not args.dump_dir.is_dir():
                raise ValueError(f"NDJSON directory does not exist: {args.dump_dir}")
            manifest = build(args.dump_dir, args.out, args.arkansas_dir, args.exclude, args.only,
                             args.max_leaf, args.max_z, args.verify)
            print(json.dumps(manifest["totals"]))
        else:
            verify_tiles(args.out)
            print("Verified all curve tiles")
    except (OSError, ValueError, KeyError, TypeError) as exc:
        print(f"Curve tiles: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
