"""RYDC: RydAR compact curve pack, format version 1.

Public API (also used by the nationwide pipeline):

    build_pack(records, out_path, tol_m=0.5, workers=4) -> dict   # stats
    read_pack(path) -> Pack                                        # reference decoder
    Pack.curves() -> iterator of dict (same values the Swift reader produces)

See README.md for the record schema and the byte-level layout.
"""
from __future__ import annotations

import math
import multiprocessing as mp
import re
import struct
from dataclasses import dataclass, field

MAGIC = b"RYDC"
VERSION = 1

TILE_DEG = 0.02          # grid cell, degrees (lat and lon)
POS_BITS = 14            # start point offset inside its tile, per axis
HEADING_BITS = 10        # start tangent, 360/1024 degrees
RADIUS_UNIT_FT = 0.01    # radius stored as uint16 multiples of this
LEN_UNIT_M = 0.25        # piece length quantum
TURN_UNIT_DEG = 0.1      # piece turning-angle quantum
MARKER_BITS = 8          # curve marker (lat/lon) as fraction of path length
M_PER_DEG_LAT = 111_320.0
STEP_M = 5.0             # reconstruction vertex spacing
HEADER_FMT = "<4sBBBBHHIIIIIIII"   # 44 bytes, then 4 x u32 section offsets, padded to 64
HEADER_SIZE = 64

ID_RE = re.compile(r"^([^-]+)-(\d+)-(\d+)$")


# --------------------------------------------------------------------------- bit io
class BitWriter:
    def __init__(self):
        self.buf = bytearray()
        self.acc = 0
        self.n = 0

    def bits(self, value: int, width: int):
        if width == 0:
            return
        self.acc = (self.acc << width) | (value & ((1 << width) - 1))
        self.n += width
        while self.n >= 8:
            self.n -= 8
            self.buf.append((self.acc >> self.n) & 0xFF)
        self.acc &= (1 << self.n) - 1

    def eg(self, value: int, k: int = 0):
        v = value + (1 << k)
        length = v.bit_length()
        self.bits(0, length - k - 1)
        self.bits(v, length)

    def zz(self, value: int, k: int = 0):
        self.eg(value * 2 if value >= 0 else -value * 2 - 1, k)

    def finish(self) -> bytes:
        if self.n:
            self.buf.append((self.acc << (8 - self.n)) & 0xFF)
            self.acc = 0
            self.n = 0
        return bytes(self.buf)


class BitReader:
    def __init__(self, data: bytes, pos: int = 0):
        self.data = data
        self.bitpos = pos * 8

    def bits(self, width: int) -> int:
        out = 0
        for _ in range(width):
            byte = self.data[self.bitpos >> 3]
            out = (out << 1) | ((byte >> (7 - (self.bitpos & 7))) & 1)
            self.bitpos += 1
        return out

    def eg(self, k: int = 0) -> int:
        zeros = 0
        while self.bits(1) == 0:
            zeros += 1
        v = 1
        for _ in range(zeros + k):
            v = (v << 1) | self.bits(1)
        return v - (1 << k)

    def zz(self, k: int = 0) -> int:
        u = self.eg(k)
        return (u >> 1) if (u & 1) == 0 else -((u + 1) >> 1)


def varint(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def read_varint(data: bytes, pos: int):
    shift = 0
    value = 0
    while True:
        b = data[pos]
        pos += 1
        value |= (b & 0x7F) << shift
        if not b & 0x80:
            return value, pos
        shift += 7


# --------------------------------------------------------------------------- app rules (ports of the Swift)
def road_surface_paved(label: str) -> bool:
    """Port of roadSurface(from:) in Screening.swift."""
    name = (label or "").strip().lower()
    if name == "p" or name == "paved" or name.startswith("paved ") or name.startswith("paved:"):
        return True
    return name in ("asphalt", "concrete", "chipnseal", "chip seal", "chipseal")


_ALLOWED_DESIGN = {"single carriageway", "dual carriageway", "frontage road", "sc", "dc", "dual carriage"}


def can_warn(rec: dict) -> bool:
    """Port of canWarn(on:) in TripEngine.swift (isRampDesign included)."""
    if (rec.get("quality_flags") or "").strip():
        return False
    if rec.get("closed_loop"):
        return False
    if rec["radius_ft"] < 50:
        return False
    cls = (rec.get("rd_class") or "").lower()
    if "private" in cls or "ramp" in cls:
        return False
    design = (rec.get("rd_design") or "").strip().lower()
    if design and design not in _ALLOWED_DESIGN:
        return False
    return True


_FRICTIONS = (0.15, 0.12, 0.10, 0.08, 0.07)


def radius_signature(r: float):
    """Every discrete output the app derives from radius_ft, so a quantised radius can be
    chosen that cannot change a spoken speed, a radius band, a canWarn result or a label."""
    advisories = tuple(int(math.floor(math.sqrt(15 * r * (f - 0.02)))) for f in _FRICTIONS)
    band = 0 if r < 150 else (1 if r < 300 else 2)
    return (advisories, band, r < 50, f"{r:.0f}", f"{r / 3.28084:.0f}")


def quantize_radius(r: float):
    """-> (code, signature_preserved)."""
    base = round(r / RADIUS_UNIT_FT)
    if base > 65535:
        raise ValueError(f"radius_ft {r} exceeds the 655.35 ft the format stores")
    want = radius_signature(r)
    for cand in sorted((base, base - 1, base + 1, base - 2, base + 2), key=lambda c: abs(c * RADIUS_UNIT_FT - r)):
        if 0 <= cand < 65536 and radius_signature(cand * RADIUS_UNIT_FT) == want:
            return cand, True
    return max(0, min(65535, base)), False


# --------------------------------------------------------------------------- geometry
def _arc_points(x, y, th, length, turn, nsub):
    """Points after each of nsub equal steps along a constant-curvature arc.
    Heading is a compass bearing (0 = north, clockwise)."""
    pts = []
    if abs(turn) < 1e-9:
        for j in range(1, nsub + 1):
            s = length * j / nsub
            pts.append((x + s * math.sin(th), y + s * math.cos(th)))
        return pts, th
    k = turn / length
    for j in range(1, nsub + 1):
        s = length * j / nsub
        pts.append((x + (math.cos(th) - math.cos(th + k * s)) / k,
                    y + (math.sin(th + k * s) - math.sin(th)) / k))
    return pts, th + turn


def decode_path(start_lat, start_lon, heading_code, pieces):
    """Reference reconstruction. pieces = [(len_code, turn_code)]. Returns [(lon, lat)], total_length_m."""
    lon_scale = M_PER_DEG_LAT * math.cos(math.radians(start_lat))
    th = heading_code * (2 * math.pi / (1 << HEADING_BITS))
    x = y = 0.0
    pts = [(0.0, 0.0)]
    total = 0.0
    for len_code, turn_code in pieces:
        length = len_code * LEN_UNIT_M
        turn = math.radians(turn_code * TURN_UNIT_DEG)
        if len_code == 0:
            th += turn
            continue
        nsub = max(1, int(math.floor(length / STEP_M + 0.5)))
        seg, th_end = _arc_points(x, y, th, length, turn, nsub)
        pts.extend(seg)
        x, y = seg[-1]
        th = th_end
        total += length
    return [(start_lon + px / lon_scale, start_lat + py / M_PER_DEG_LAT) for px, py in pts], total


def _seg_dist(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    ll = dx * dx + dy * dy
    t = 0.0 if ll < 1e-12 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / ll))
    return math.hypot(ax + dx * t - px, ay + dy * t - py)


def _poly_dist(px, py, poly):
    return min(_seg_dist(px, py, *poly[i], *poly[i + 1]) for i in range(len(poly) - 1))


def _corner_straight(P, i, n, x, y, th, tol):
    """Fallback when no tangent-continuous arc reaches a vertex within tol: a corner (a piece of
    length 0 only turns the heading) followed by a straight, so a kinked source line is still
    reproduced. Farthest vertex first, ending exactly on a vertex at worst."""
    for e in range(n, i, -1):
        cx, cy = P[e][0] - x, P[e][1] - y
        c = math.hypot(cx, cy)
        if c < 1e-9:
            continue
        delta = (math.atan2(cx, cy) - th + math.pi) % (2 * math.pi) - math.pi
        tc = round(math.degrees(delta) / TURN_UNIT_DEG)
        th_new = th + math.radians(tc * TURN_UNIT_DEG)
        lc = max(1, round(c / LEN_UNIT_M))
        length = lc * LEN_UNIT_M
        nsub = max(1, int(math.floor(length / STEP_M + 0.5)))
        seg, _ = _arc_points(x, y, th_new, length, 0.0, nsub)
        arc = [(x, y)] + seg
        orig = P[i:e + 1]
        dev = 0.0
        for k in range(1, len(orig) - 1):
            dev = max(dev, _poly_dist(orig[k][0], orig[k][1], arc))
        for k in range(1, len(arc) - 1):
            dev = max(dev, _poly_dist(arc[k][0], arc[k][1], orig))
        end = arc[-1]
        dev = max(dev, math.hypot(end[0] - P[e][0], end[1] - P[e][1]))
        if dev <= tol or e == i + 1:
            return e, tc, lc, dev, end, th_new
    return None


def fit_pieces(P, tol, heading_code):
    """Greedy farthest-reach multi-arc fit of local metric polyline P (starting at 0,0).
    Every piece starts at the decoder's actual state and is tangent to the running heading,
    so quantisation error never accumulates. Returns (pieces, worst_error_m)."""
    n = len(P) - 1
    th = heading_code * (2 * math.pi / (1 << HEADING_BITS))
    x = y = 0.0
    i = 0
    pieces = []
    worst = 0.0
    while i < n:
        chosen = None
        forced = None
        for e in range(n, i, -1):
            cx, cy = P[e][0] - x, P[e][1] - y
            c = math.hypot(cx, cy)
            if c < 1e-9:
                continue
            phi = math.atan2(cx, cy)
            delta = (phi - th + math.pi) % (2 * math.pi) - math.pi
            if abs(delta) > math.radians(80):
                if e > i + 1:
                    continue
                delta = math.copysign(math.radians(80), delta)
            turn = 2 * delta
            length = c if abs(delta) < 1e-9 else c * delta / math.sin(delta)
            lc = max(1, round(length / LEN_UNIT_M))
            tc = round(math.degrees(turn) / TURN_UNIT_DEG)
            length_q = lc * LEN_UNIT_M
            turn_q = math.radians(tc * TURN_UNIT_DEG)
            nsub = max(1, int(math.floor(length_q / STEP_M + 0.5)))
            seg, th_end = _arc_points(x, y, th, length_q, turn_q, nsub)
            arc = [(x, y)] + seg
            orig = P[i:e + 1]
            dev = 0.0
            for k in range(1, len(orig) - 1):
                dev = max(dev, _poly_dist(orig[k][0], orig[k][1], arc))
            for k in range(1, len(arc) - 1):
                dev = max(dev, _poly_dist(arc[k][0], arc[k][1], orig))
            end = arc[-1]
            dev = max(dev, math.hypot(end[0] - P[e][0], end[1] - P[e][1]))
            cand = (e, lc, tc, dev, end, th_end)
            if e == i + 1 and forced is None:
                forced = cand
            if dev <= tol:
                chosen = cand
                break
        if chosen is None:
            corner = _corner_straight(P, i, n, x, y, th, tol)
            if corner is None:
                if forced is None:
                    return None, math.inf
                chosen = forced
            else:
                e, tc, lc, dev, end, th_end = corner
                pieces.append((0, tc))
                pieces.append((lc, 0))
                worst = max(worst, dev)
                x, y = end
                th = th_end
                i = e
                continue
        e, lc, tc, dev, end, th_end = chosen
        pieces.append((lc, tc))
        worst = max(worst, dev)
        x, y = end
        th = th_end
        i = e
    return pieces, worst


def _eg_len(value, k=0):
    return 2 * (value + (1 << k)).bit_length() - k - 1


def _piece_bits(pieces):
    bits = _eg_len(len(pieces) - 1)
    for lc, tc in pieces:
        bits += _eg_len(lc, 3) + _eg_len(tc * 2 if tc >= 0 else -tc * 2 - 1, 3)
    return bits


def fit_record(args):
    """Worker: geometry code for one record's coordinates [[lon, lat], ...]."""
    coords, tol = args
    lat0, lon0 = coords[0][1], coords[0][0]
    tile_lat = math.floor((lat0 + 90) / TILE_DEG)
    tile_lon = math.floor((lon0 + 180) / TILE_DEG)
    scale = 1 << POS_BITS
    qlat = min(scale - 1, int((lat0 + 90 - tile_lat * TILE_DEG) / TILE_DEG * scale + 0.5))
    qlon = min(scale - 1, int((lon0 + 180 - tile_lon * TILE_DEG) / TILE_DEG * scale + 0.5))
    slat = tile_lat * TILE_DEG - 90 + qlat * TILE_DEG / scale
    slon = tile_lon * TILE_DEG - 180 + qlon * TILE_DEG / scale
    lon_scale = M_PER_DEG_LAT * math.cos(math.radians(slat))
    P = [((lo - slon) * lon_scale, (la - slat) * M_PER_DEG_LAT) for lo, la in coords]
    clean = [P[0]]
    for p in P[1:]:
        if math.hypot(p[0] - clean[-1][0], p[1] - clean[-1][1]) > 1e-6:
            clean.append(p)
    P = clean
    if len(P) < 2:
        P = [P[0], (P[0][0], P[0][1] + 0.5)]
    h0 = math.atan2(P[1][0] - P[0][0], P[1][1] - P[0][1])
    h1 = math.atan2(P[2][0] - P[1][0], P[2][1] - P[1][1]) if len(P) > 2 else h0
    d = (h1 - h0 + math.pi) % (2 * math.pi) - math.pi
    best = None
    seen = set()
    for factor in (0.5, 0.25, 0.75, 0.0, 1.0):
        th = h0 - d * factor
        code = int(round(th / (2 * math.pi) * (1 << HEADING_BITS))) % (1 << HEADING_BITS)
        if code in seen:
            continue
        seen.add(code)
        pieces, worst = fit_pieces(P, tol, code)
        if pieces is None:
            continue
        key = (worst > tol, _piece_bits(pieces) if worst <= tol else worst, worst)
        if best is None or key < best[0]:
            best = (key, code, pieces, worst)
    if best is None:
        raise ValueError("no usable fit for a curve starting at %r" % (coords[0],))
    _, code, pieces, worst = best
    return {"tile": (tile_lat, tile_lon), "q": (qlat, qlon), "slat": slat, "slon": slon,
            "heading": code, "pieces": pieces, "fit_err": worst}


def _marker_code(coords, marker_latlon):
    """Fraction (0..255) of the path length at the point nearest the marker."""
    ls = M_PER_DEG_LAT * math.cos(math.radians(coords[0][1]))
    segs = [math.hypot((b[0] - a[0]) * ls, (b[1] - a[1]) * M_PER_DEG_LAT) for a, b in zip(coords, coords[1:])]
    total = sum(segs) or 1.0
    mx, my = marker_latlon[1] * ls, marker_latlon[0] * M_PER_DEG_LAT
    best = (1e18, 0.0)
    acc = 0.0
    for (a, b), sl in zip(zip(coords, coords[1:]), segs):
        ax, ay, bx, by = a[0] * ls, a[1] * M_PER_DEG_LAT, b[0] * ls, b[1] * M_PER_DEG_LAT
        dx, dy = bx - ax, by - ay
        ll = dx * dx + dy * dy
        t = 0.0 if ll < 1e-12 else max(0.0, min(1.0, ((mx - ax) * dx + (my - ay) * dy) / ll))
        dist = math.hypot(ax + dx * t - mx, ay + dy * t - my)
        if dist < best[0]:
            best = (dist, (acc + t * sl) / total)
        acc += sl
    return int(round(best[1] * ((1 << MARKER_BITS) - 1)))


# --------------------------------------------------------------------------- pack building
def parse_id(cid: str):
    m = ID_RE.match(cid)
    if not m or str(int(m.group(2))) != m.group(2) or str(int(m.group(3))) != m.group(3):
        raise ValueError(f"curve id {cid!r} must look like '<group>-<int>-<int>' with no zero padding on the numbers")
    a, b = int(m.group(2)), int(m.group(3))
    if a >= 1 << 24 or b >= 1 << 24:
        raise ValueError(f"curve id {cid!r}: each number must be below 16,777,216")
    return m.group(1), a, b


def build_pack(records, out_path, tol_m=0.5, workers=4, keep_unwarnable=False):
    """records: iterable of dicts (schema in README.md). Writes out_path, returns a stats dict."""
    kept = []
    dropped = 0
    for rec in records:
        if not keep_unwarnable and not can_warn(rec):
            dropped += 1
            continue
        kept.append(rec)
    jobs = [(r["coordinates"], tol_m) for r in kept]
    if workers > 1:
        with mp.Pool(workers) as pool:
            fits = pool.map(fit_record, jobs, chunksize=256)
    else:
        fits = [fit_record(j) for j in jobs]

    groups = {}
    entries = []
    radius_inexact = 0
    for rec, fit in zip(kept, fits):
        prefix, a, b = parse_id(rec["id"])
        gkey = (prefix, rec.get("county") or "")
        groups.setdefault(gkey, None)
        rcode, exact = quantize_radius(rec["radius_ft"])
        radius_inexact += 0 if exact else 1
        marker = rec.get("marker")
        if marker is None and "lat" in rec:
            marker = (rec["lat"], rec["lon"])
        mcode = _marker_code(rec["coordinates"], marker) if marker else (1 << MARKER_BITS) // 2
        entries.append({"gkey": gkey, "a": a, "b": b, "name": rec.get("road_name") or "",
                        "paved": 1 if road_surface_paved(rec.get("surface", "")) else 0,
                        "rcode": rcode, "defl": max(0, min(511, int(round(rec.get("deflection_deg") or 0)))),
                        "marker": mcode, "fit": fit})
    for i, gkey in enumerate(sorted(groups)):
        groups[gkey] = i

    tiles = {}
    for e in entries:
        tiles.setdefault(e["fit"]["tile"], []).append(e)

    names = {}
    group_stats = {}
    max_ext_lat = max_ext_lon = 0.0
    tile_dir = BitWriter()
    tile_blobs = []
    prev_key = 0
    prev_first = (0, 0, 0)
    for tkey in sorted(tiles):
        curves = sorted(tiles[tkey], key=lambda e: (groups[e["gkey"]], e["a"], e["b"]))
        key = (tkey[0] << 16) | tkey[1]
        w = BitWriter()
        names_before = len(names)
        prev_name = None
        prev_id = None
        first = None
        for idx, e in enumerate(curves):
            gi = groups[e["gkey"]]
            if idx == 0:
                first = (gi, e["a"], e["b"])
            else:
                w.zz(gi - prev_id[0])
                w.zz(e["a"] - prev_id[1])
                w.zz(e["b"] - prev_id[2])
            prev_id = (gi, e["a"], e["b"])
            n = e["name"]
            if n not in names:
                names[n] = len(names)
                w.eg(1)
            elif prev_name == n:
                w.eg(0)
            else:
                w.eg(names[n] + 2)
            prev_name = n
            f = e["fit"]
            w.bits(f["q"][0], POS_BITS)
            w.bits(f["q"][1], POS_BITS)
            w.bits(f["heading"], HEADING_BITS)
            w.bits(e["paved"], 1)
            w.bits(e["rcode"], 16)
            w.bits(e["defl"], 9)
            w.bits(e["marker"], MARKER_BITS)
            w.eg(len(f["pieces"]) - 1)
            for lc, tc in f["pieces"]:
                w.eg(lc, 3)
                w.zz(tc, 3)
            pts, _ = decode_path(f["slat"], f["slon"], f["heading"], f["pieces"])
            lats = [p[1] for p in pts]
            lons = [p[0] for p in pts]
            max_ext_lat = max(max_ext_lat, max(lats) - f["slat"], f["slat"] - min(lats))
            max_ext_lon = max(max_ext_lon, max(lons) - f["slon"], f["slon"] - min(lons))
            g = group_stats.setdefault(e["gkey"], [90.0, -90.0, 180.0, -180.0, 0])
            g[0] = min(g[0], min(lats)); g[1] = max(g[1], max(lats))
            g[2] = min(g[2], min(lons)); g[3] = max(g[3], max(lons)); g[4] += 1
        blob = w.finish()
        tile_blobs.append(blob)
        tile_dir.eg(key - prev_key, 4)
        prev_key = key
        tile_dir.eg(len(curves) - 1)
        tile_dir.eg(len(blob), 4)
        tile_dir.eg(len(names) - names_before)
        tile_dir.zz(first[0] - prev_first[0])
        tile_dir.zz(first[1] - prev_first[1], 4)
        tile_dir.zz(first[2] - prev_first[2], 4)
        prev_first = first

    groups_blob = bytearray()
    for gkey, gi in sorted(groups.items(), key=lambda kv: kv[1]):
        st = group_stats.get(gkey, [0, 0, 0, 0, 0])
        for s in gkey:
            groups_blob += varint(len(s.encode())) + s.encode()
        groups_blob += struct.pack("<iiiiI", round(st[0] * 1e6), round(st[1] * 1e6),
                                   round(st[2] * 1e6), round(st[3] * 1e6), st[4])
    names_blob = bytearray()
    for n in sorted(names, key=names.get):
        names_blob += varint(len(n.encode())) + n.encode()
    sections = [bytes(groups_blob), bytes(names_blob), tile_dir.finish(), b"".join(tile_blobs)]
    offsets = []
    pos = HEADER_SIZE
    for s in sections:
        offsets.append(pos)
        pos += len(s)
    header = struct.pack(
        HEADER_FMT, MAGIC, VERSION, POS_BITS, HEADING_BITS, MARKER_BITS, int(round(TILE_DEG * 1e4)), len(groups),
        len(entries), len(tiles), len(names),
        int(math.ceil(max_ext_lat * 1e6)) + 2, int(math.ceil(max_ext_lon * 1e6)) + 2,
        int(round(LEN_UNIT_M * 1000)), int(round(TURN_UNIT_DEG * 1000)), int(round(RADIUS_UNIT_FT * 1000)))
    header += struct.pack("<4I", *offsets)
    header = header.ljust(HEADER_SIZE, b"\0")
    with open(out_path, "wb") as fh:
        fh.write(header)
        for s in sections:
            fh.write(s)
    return {
        "records_in": len(kept) + dropped, "records_kept": len(kept), "dropped_unwarnable": dropped,
        "tiles": len(tiles), "names": len(names), "groups": len(groups),
        "radius_signature_not_preservable": radius_inexact,
        "bytes_total": pos, "bytes_header": HEADER_SIZE, "bytes_groups": len(sections[0]),
        "bytes_names": len(sections[1]), "bytes_dir": len(sections[2]), "bytes_tiles": len(sections[3]),
        "fit_err_over_tol": sum(1 for f in fits if f["fit_err"] > tol_m),
    }


# --------------------------------------------------------------------------- reference reader
@dataclass
class Pack:
    data: bytes
    groups: list = field(default_factory=list)       # (prefix, county, minlat, maxlat, minlon, maxlon, count) micro-degrees
    names: list = field(default_factory=list)
    tiles: list = field(default_factory=list)        # (key, count, byte_offset, name_base, first_id)
    curve_count: int = 0
    max_ext: tuple = (0, 0)

    def curves(self):
        for tile in self.tiles:
            yield from self.read_tile(tile)

    def read_tile(self, tile):
        key, count, off, name_base, first = tile
        tile_lat = key >> 16
        tile_lon = key & 0xFFFF
        r = BitReader(self.data, off)
        next_new = name_base
        prev_name = None
        gi, a, b = first
        out = []
        scale = 1 << POS_BITS
        for idx in range(count):
            if idx:
                gi += r.zz()
                a += r.zz()
                b += r.zz()
            sym = r.eg()
            if sym == 0:
                name = prev_name
            elif sym == 1:
                name = next_new
                next_new += 1
            else:
                name = sym - 2
            prev_name = name
            qlat = r.bits(POS_BITS)
            qlon = r.bits(POS_BITS)
            heading = r.bits(HEADING_BITS)
            paved = r.bits(1)
            rcode = r.bits(16)
            defl = r.bits(9)
            marker = r.bits(MARKER_BITS)
            pieces = [(0, 0)] * (r.eg() + 1)
            for i in range(len(pieces)):
                pieces[i] = (r.eg(3), r.zz(3))
            slat = tile_lat * TILE_DEG - 90 + qlat * TILE_DEG / scale
            slon = tile_lon * TILE_DEG - 180 + qlon * TILE_DEG / scale
            pts, total = decode_path(slat, slon, heading, pieces)
            out.append({
                "id": f"{self.groups[gi][0]}-{a}-{b}", "county": self.groups[gi][1], "road_name": self.names[name],
                "paved": bool(paved), "radius_ft": rcode * RADIUS_UNIT_FT, "deflection_deg": float(defl),
                "marker_fraction": marker / ((1 << MARKER_BITS) - 1), "length_m": total,
                "pieces": pieces, "coordinates": pts,
            })
        return out


def read_pack(path) -> Pack:
    with open(path, "rb") as fh:
        data = fh.read()
    (magic, version, pos_bits, head_bits, marker_bits, tile_e4, group_count, curve_count, tile_count, name_count,
     ext_lat, ext_lon, _l, _t, _r) = struct.unpack_from(HEADER_FMT, data, 0)
    assert magic == MAGIC and version == VERSION
    offs = struct.unpack_from("<4I", data, struct.calcsize(HEADER_FMT))
    p = Pack(data=data, curve_count=curve_count, max_ext=(ext_lat, ext_lon))
    pos = offs[0]
    for _ in range(group_count):
        strs = []
        for _ in range(2):
            n, pos = read_varint(data, pos)
            strs.append(data[pos:pos + n].decode())
            pos += n
        vals = struct.unpack_from("<iiiiI", data, pos)
        pos += 20
        p.groups.append((strs[0], strs[1]) + vals)
    pos = offs[1]
    for _ in range(name_count):
        n, pos = read_varint(data, pos)
        p.names.append(data[pos:pos + n].decode())
        pos += n
    r = BitReader(data, offs[2])
    key = 0
    first = (0, 0, 0)
    byte_off = offs[3]
    name_base = 0
    for _ in range(tile_count):
        key += r.eg(4)
        count = r.eg() + 1
        length = r.eg(4)
        new_names = r.eg()
        first = (first[0] + r.zz(), first[1] + r.zz(4), first[2] + r.zz(4))
        p.tiles.append((key, count, byte_off, name_base, first))
        byte_off += length
        name_base += new_names
    return p
