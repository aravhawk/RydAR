"""Measure (do not ship) an exact legacy-ID and vertex exception payload."""

import argparse
import json
import sqlite3
import struct
import sys
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from validate import WARNABLE_SQL


def varuint(buf, value):
    while value >= 128:
        buf.append((value & 127) | 128)
        value >>= 7
    buf.append(value)


def read_varuint(stream):
    value = shift = 0
    while (byte := next(stream)) >= 128:
        value |= (byte & 127) << shift
        shift += 7
    return value | (byte << shift)


def measure(path):
    ids = bytearray()
    exceptions = bytearray()
    last = -1
    coords = off_grid_curves = n_curves = 0
    word = struct.Struct("<d")
    with sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True) as db:
        for cid, geometry in db.execute(f"SELECT id, coordinates_json FROM curves WHERE {WARNABLE_SQL} ORDER BY rowid"):
            n_curves += 1
            key = cid.encode("utf-8")
            varuint(ids, len(key))
            ids.extend(key)
            has_exception = False
            for vertex in json.loads(geometry):
                for value in vertex:
                    bits = word.pack(value)
                    if bits != word.pack(round(value * 100000) / 100000):
                        varuint(exceptions, coords - last - 1)
                        exceptions.extend(bits)
                        last = coords
                        has_exception = True
                    coords += 1
            off_grid_curves += int(has_exception)

        ids_z, coordinates_z = zlib.compress(ids, 9), zlib.compress(exceptions, 9)
        keys = iter(zlib.decompress(ids_z))
        positions = iter(zlib.decompress(coordinates_z))
        end = object()
        scalar = 0
        position = read_varuint(positions) if exceptions else end
        count = 0
        for cid, geometry in db.execute(f"SELECT id, coordinates_json FROM curves WHERE {WARNABLE_SQL} ORDER BY rowid"):
            assert bytes(next(keys) for _ in range(read_varuint(keys))).decode() == cid
            for vertex in json.loads(geometry):
                for value in vertex:
                    if scalar == position:
                        recovered = bytes(next(positions) for _ in range(word.size))
                        count += 1
                        try:
                            position += 1 + read_varuint(positions)
                        except StopIteration:
                            position = end
                    else:
                        recovered = word.pack(round(value * 100000) / 100000)
                    assert recovered == word.pack(value), (cid, scalar)
                    scalar += 1
        assert next(keys, end) is end and position is end

    return {
        "curves": n_curves,
        "coordinate_scalars": coords,
        "curves_with_bitwise_coordinate_exceptions": off_grid_curves,
        "coordinate_scalar_exceptions": count,
        "legacy_ids_raw_bytes": len(ids),
        "legacy_ids_deflate_bytes": len(ids_z),
        "coordinate_exceptions_raw_bytes": len(exceptions),
        "coordinate_exceptions_deflate_bytes": len(coordinates_z),
        "additional_bytes_including_two_u32_stream_lengths": 8 + len(ids_z) + len(coordinates_z),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("shipped_sqlite", type=Path)
    print(json.dumps(measure(parser.parse_args().shipped_sqlite), indent=2))
