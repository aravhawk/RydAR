"""Readers for the real fixtures that are already committed in the app's test sources.

ios/RydARTests/RydUFixtures.swift   RYDU files built from OpenStreetMap records (40 curves of DC and RI) plus their export lines
ios/RydARTests/StatePackFixture.swift   a 605 byte RYDC pack of 10 Oklahoma City curves
"""
import base64
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "compact"))


def swift_string(path, name):
    text = Path(path).read_text()
    match = re.search(r"static let " + re.escape(name) + r' = "(.*?)"\n', text, re.S)
    if not match:
        raise KeyError(name)
    return match.group(1)


def rydu_mini():
    return base64.b64decode(swift_string(ROOT / "ios/RydARTests/RydUFixtures.swift", "miniBase64"))


def mini_export_curves():
    """The 40 curves the mini RYDU file was built from, as dicts with lon/lat vertices."""
    text = (ROOT / "ios/RydARTests/RydUFixtures.swift").read_text()
    block = re.search(r'miniExpected = """\n(.*?)\n"""', text, re.S).group(1)
    curves = []
    for line in block.splitlines():
        field = line.split("\t")
        numbers = [int(x) for x in field[11].split()]
        coords = [(numbers[i] / 1e5, numbers[i + 1] / 1e5) for i in range(0, len(numbers), 2)]
        curves.append({
            "fips": field[0], "county": field[4], "road": field[5], "paved": field[6] == "1",
            "radius_ft": float(field[10]), "coordinates": coords,
            "state": "DC" if field[4] == "District of Columbia" else "RI",
        })
    return curves


def oklahoma_pack_bytes():
    return base64.b64decode(swift_string(ROOT / "ios/RydARTests/StatePackFixture.swift", "oklahomaBase64"))


def oklahoma_curves():
    import rydc
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory) / "OK.rydc"
        path.write_bytes(oklahoma_pack_bytes())
        out = []
        for curve in rydc.read_pack(str(path)).curves():
            coords = [(float(a), float(b)) for a, b in curve["coordinates"]]
            if abs(coords[0][0]) <= 90 and abs(coords[0][1]) > 90:
                coords = [(b, a) for a, b in coords]
            out.append({**curve, "coordinates": coords})
        return out
