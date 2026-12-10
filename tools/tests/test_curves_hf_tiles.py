import gzip
import json
from pathlib import Path
import subprocess
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "curves_hf"))

import build_tiles as tiles
from measure_viewports import geojson_size


def feature(ident, coords, *, county="Benton", surface="paved", radius=123.456, road="Café Way"):
    return {
        "type": "Feature",
        "properties": {"id": ident, "county": county, "surface": surface, "radius_ft": radius,
                       "deflection_deg": 45.8, "road": road},
        "geometry": {"type": "LineString", "coordinates": coords},
    }


def dump(directory, state, features):
    directory.mkdir(exist_ok=True)
    with (directory / f"{state}.ndjson").open("wb") as stream:
        for f in features:
            stream.write(tiles.compact({"radius_exact": f["properties"]["radius_ft"],
                                        "marker": f["geometry"]["coordinates"][0], "feature": f}) + b"\n")


def contents(out, manifest):
    return {
        tuple(entry[:3]): json.loads(gzip.decompress(tiles.tile_path(out, *entry[:3]).read_bytes()))["c"]
        for entry in manifest["tiles"]
    }


def test_quadtree_splits_only_above_limit_and_keeps_whole_curves(tmp_path):
    inputs, out = tmp_path / "dump", tmp_path / "out"
    # Three middle vertices in one root quadrant; the other cell is a leaf.
    dump(inputs, "44", [
        feature("44001-1-0", [[177, -23], [-71.1, 45], [160, -35]], radius=95),
        feature("44001-1-1", [[-71.3, 45], [-71.1, 45]], radius=95.01),
        feature("44003-1-1", [[-71.2, 45], [-71.1, 45]], radius=24.1),
        feature("44003-1-0", [[110, 19], [111, 20]]),
    ])
    manifest = tiles.build(inputs, out, max_leaf=2, max_z=3, verify=True)
    decoded = contents(out, manifest)
    west_x, west_y = tiles.cell(-71.1, 45, 3)
    east_x, east_y = tiles.cell(111, 20, 1)
    assert set(decoded) == {(3, west_x, west_y), (1, east_x, east_y)}
    assert [row[0] for row in decoded[3, west_x, west_y]] == ["44003-1-1", "44001-1-0", "44001-1-1"]
    assert [row[2] for row in decoded[3, west_x, west_y]] == [24.1, 95, 95]
    assert manifest["tiles"][1][6:] == [-71.3, -35, 177, 45]
    assert sum(map(len, decoded.values())) == 4
    exact = tiles.build(inputs, tmp_path / "exact", max_leaf=4, verify=True)
    assert [(z, x, y, n) for z, x, y, n, *_ in exact["tiles"]] == [(0, 0, 0, 4)]


def test_delta_path_metadata_and_determinism(tmp_path):
    coords = [[-71.12345, 41.10001], [-71.12349, 41.10031], [-71.12002, 41.10003]]
    expected_path = [-7112345, 4110001, -4, 30, 347, -28]
    assert tiles.delta_path(coords) == expected_path
    lon = lat = 0
    expanded = []
    for dx, dy in zip(expected_path[::2], expected_path[1::2]):
        lon, lat = lon + dx, lat + dy
        expanded.append([lon / tiles.SCALE, lat / tiles.SCALE])
    assert expanded == coords
    inputs = tmp_path / "dump"
    records = [feature("44001-1-1", coords), feature("44001-1-2", coords, radius=99.98, road=None)]
    dump(inputs, "44", records)
    a, b = tmp_path / "a", tmp_path / "b"
    manifest = tiles.build(inputs, a, verify=True)
    dump(inputs, "44", reversed(records))
    assert tiles.build(inputs, b, verify=True) == manifest
    assert (a / "manifest.json").read_bytes() == (b / "manifest.json").read_bytes()
    assert manifest["schema"] == "rydar-curves-tiles"
    assert manifest["version"] == 1
    assert manifest["columns"] == ["id", "county", "radius_ft", "deflection_deg", "surface", "road", "path"]
    assert manifest["tile_fields"] == ["z", "x", "y", "n", "bytes", "sha256", "west", "south", "east", "north"]
    assert manifest["tile_path"] == "tiles/{z}/{x}/{y}.json.gz"
    assert manifest["coordinate_scale"] == 100000
    raw = tiles.tile_path(a, 0, 0, 0).read_bytes()
    assert raw == tiles.tile_path(b, 0, 0, 0).read_bytes()
    assert raw[4:8] == b"\0\0\0\0"
    assert b'"radius_ft"' not in gzip.decompress(raw)
    assert ',"Café Way",' in gzip.decompress(raw).decode()
    assert contents(a, manifest)[0, 0, 0] == [
        ["44001-1-2", "44001", 100, 46, 0, "", expected_path],
        ["44001-1-1", "44001", 123.5, 46, 0, "Café Way", expected_path],
    ]
    assert manifest["counties"] == {"44001": 2}
    assert manifest["totals"] == {"curves": 2, "tiles": 1, "bytes": len(raw)}
    report = json.loads((a / "report.json").read_bytes())
    assert report["states"] == {"RI": 2}
    assert report["bytes_per_tile"] == dict.fromkeys(("p50", "p95", "max"), len(raw))
    assert report["manifest_bytes"] == (a / "manifest.json").stat().st_size


def test_license_exclusions_precede_tiling_and_arkansas_retains_surface(tmp_path):
    inputs, legacy = tmp_path / "dump", tmp_path / "legacy"
    coords = [[-71.4, 41.8], [-71.3, 41.9]]
    dump(inputs, "44", [feature("44001-1-0", coords)])
    dump(inputs, "34", [feature("34001-1-0", coords)])
    legacy.mkdir()
    (legacy / "curves-arkansas-1.geojson").write_text(json.dumps({
        "type": "FeatureCollection",
        "features": [feature("007-1-0", coords), feature("007-1-1", coords, surface="unpaved")],
    }))
    out = tmp_path / "default"
    cmd = [sys.executable, tiles.__file__, "--dump-dir", str(inputs), "--out", str(out),
           "--arkansas-dir", str(legacy), "--max-leaf", "1", "--verify", "--exclude", "AR,NJ"]
    subprocess.run(cmd, capture_output=True, check=True)
    defaults = json.loads((out / "manifest.json").read_bytes())
    assert defaults["excluded_states"] == ["AR", "NJ"]
    assert defaults["states"] == ["RI"]
    assert defaults["source"]["arkansas_legacy"] is None
    assert defaults["tiles"][0][:4] == [0, 0, 0, 1]
    out = tmp_path / "included"
    actual = tiles.build(inputs, out, legacy, exclude=[], verify=True)
    assert actual["states"] == ["AR", "NJ", "RI"]
    assert actual["counties"] == {"05007": 2, "34001": 1, "44001": 1}
    assert actual["source"]["arkansas_legacy"]
    assert [(row[0], row[4]) for row in contents(out, actual)[0, 0, 0]] == [
        ("007-1-0", 1), ("007-1-1", 2), ("34001-1-0", 0), ("44001-1-0", 0),
    ]
    only = tiles.build(inputs, tmp_path / "only", legacy, exclude=["AR", "NJ"], only=["AR", "NJ"], verify=True)
    assert only["states"] == []


@pytest.mark.parametrize("extra", [[], ["--exclude", ""]])
def test_blank_or_missing_exclusion_includes_every_state(tmp_path, extra):
    inputs, legacy, out = tmp_path / "dump", tmp_path / "legacy", tmp_path / "out"
    coords = [[-71.4, 41.8], [-71.3, 41.9]]
    dump(inputs, "44", [feature("44001-1-0", coords)])
    dump(inputs, "34", [feature("34001-1-0", coords)])
    legacy.mkdir()
    (legacy / "curves-arkansas-1.geojson").write_text(json.dumps({"type": "FeatureCollection", "features": [feature("007-1-0", coords)]}))
    subprocess.run([sys.executable, tiles.__file__, "--dump-dir", str(inputs), "--out", str(out),
                    "--arkansas-dir", str(legacy), "--verify", *extra], capture_output=True, check=True)
    manifest = json.loads((out / "manifest.json").read_bytes())
    assert manifest["excluded_states"] == []
    assert manifest["states"] == ["AR", "NJ", "RI"]
    assert manifest["totals"]["curves"] == 3


def test_verify_cli_rejects_corrupted_tile(tmp_path):
    inputs, out = tmp_path / "dump", tmp_path / "out"
    dump(inputs, "44", [feature("44001-1-0", [[-71.4, 41.8], [-71.3, 41.9]])])
    tiles.build(inputs, out, verify=True)
    path = tiles.tile_path(out, 0, 0, 0)
    data = path.read_bytes()
    path.write_bytes(data[:-1] + bytes([data[-1] ^ 1]))
    result = subprocess.run([sys.executable, tiles.__file__, "--out", str(out), "--verify"], capture_output=True)
    assert result.returncode != 0
    assert b"SHA-256" in result.stderr


def test_verify_catches_duplicate_ids_across_leaves(tmp_path):
    inputs, out = tmp_path / "dump", tmp_path / "out"
    dump(inputs, "44", [feature("44001-1-0", [[-71.4, 41.8], [-71.3, 41.9]]),
                        feature("44001-1-0", [[71.4, -41.8], [71.3, -41.9]])])
    tiles.build(inputs, out, max_leaf=1)
    with pytest.raises(ValueError, match="Duplicate ID"):
        tiles.verify_tiles(out)


def test_external_sort_and_size_sanity(tmp_path, monkeypatch):
    monkeypatch.setattr(tiles, "SORT_BATCH", 100)
    inputs, out = tmp_path / "dump", tmp_path / "out"
    dump(inputs, "44", (
        feature(f"44001-1-{i}", [[-71.4 + i * .00005 + j * .00003, 41.8 + j*j * .00001] for j in range(16)],
                radius=100 + (i * 13) % 200)
        for i in range(1500)
    ))
    manifest = tiles.build(inputs, out, max_leaf=100, max_z=0, verify=True)
    assert manifest["totals"]["curves"] == 1500
    assert manifest["totals"]["tiles"] == 1
    assert manifest["totals"]["bytes"] < geojson_size(out, manifest["tiles"]) * .7
