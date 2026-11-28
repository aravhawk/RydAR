"""Tests for tools/advisory_validation. Run: python3 -m pytest tools/tests -q"""
import csv
import json
import math
import sqlite3
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

import exif_extract
import radius_fit as rf
import validate as av
from synthetic import curve_polyline

LAT0, LON0 = 36.0, -94.0
M_LAT, M_LON = 110_540.0, 111_320.0 * math.cos(math.radians(LAT0))
REPO = Path(__file__).resolve().parents[2]

SCHEMA = """CREATE TABLE curves (id TEXT PRIMARY KEY, county TEXT, road_name TEXT, surface TEXT, radius_ft REAL,
deflection_deg REAL, length_m REAL, rd_class TEXT, rd_design TEXT, turn_dir TEXT, closed_loop INTEGER, quality_flags TEXT,
osm_maxspeed TEXT, lat REAL, lon REAL, min_lat REAL, max_lat REAL, min_lon REAL, max_lon REAL, coordinates_json TEXT)"""


def lonlat(xy, origin=(0.0, 0.0)):
    return [[LON0 + (x + origin[0]) / M_LON, LAT0 + (y + origin[1]) / M_LAT] for x, y in xy]


def add_curve(con, cid, road, surface, radius_m, xy, old_radius_ft=None, rotate=0.0, origin=(0.0, 0.0)):
    c, s = math.cos(rotate), math.sin(rotate)
    xy = np.asarray(xy) @ np.array([[c, s], [-s, c]])
    ll = lonlat(xy, origin)
    lons, lats = [p[0] for p in ll], [p[1] for p in ll]
    con.execute("insert into curves values (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                (cid, "Test", road, surface, old_radius_ft or radius_m / rf.FT, 90.0, 100.0, "County", "", "L", 0, "", None,
                 lats[0], lons[0], min(lats), max(lats), min(lons), max(lons), json.dumps(ll)))


@pytest.fixture()
def db(tmp_path):
    path = tmp_path / "curves.sqlite"
    con = sqlite3.connect(path)
    con.execute(SCHEMA)
    arc, _ = curve_polyline(100, 90, 5, 0.0, tangent_m=0.0)
    add_curve(con, "A", "East Rd", "paved", 100, arc, old_radius_ft=100 * 0.8 / rf.FT)
    cross = np.c_[np.zeros(30), np.arange(30) * 5.0] + [45.0, -60.0]
    add_curve(con, "B", "Crossing Rd", "paved", 100, cross, old_radius_ft=300)
    far, _ = curve_polyline(100, 90, 5, 0.0, tangent_m=0.0)
    add_curve(con, "C", "Far Rd", "unpaved", 100, far, origin=(5000.0, 0.0))
    con.commit()
    con.close()
    return path


def write_signs(tmp_path, rows, header="lat,lon,advisory_mph,photo_filename,heading,notes", comment=""):
    p = tmp_path / "signs.csv"
    p.write_text((comment + "\n" if comment else "") + header + "\n" + "\n".join(rows) + "\n")
    return p


def sign_row(x, y, mph, name="p.jpg", heading="", notes=""):
    return f"{LAT0 + y / M_LAT:.7f},{LON0 + x / M_LON:.7f},{mph},{name},{heading},{notes}"


def test_matches_nearest_curve_with_distance(db, tmp_path):
    p = write_signs(tmp_path, [sign_row(-30, 3, 25)])
    rows, summary = av.validate(p, db)
    r = rows[0]
    assert r["status"] == "matched" and r["curve_id"] == "A"
    assert 25 < float(r["distance_m"]) < 35
    assert summary["matched"] == 1 and summary["no_match"] == 0


def test_far_sign_is_no_match(db, tmp_path):
    rows, _ = av.validate(write_signs(tmp_path, [sign_row(-300, 0, 25)]), db)
    assert rows[0]["status"] == "no_match" and rows[0]["curve_id"] == ""


def test_distance_threshold_is_respected(db, tmp_path):
    p = write_signs(tmp_path, [sign_row(-80, 0, 25)])
    assert av.validate(p, db, max_dist_m=50)[0][0]["status"] == "no_match"
    assert av.validate(p, db, max_dist_m=120)[0][0]["curve_id"] == "A"


def test_ambiguous_when_two_curves_are_about_equally_close(db, tmp_path):
    rows, summary = av.validate(write_signs(tmp_path, [sign_row(25, -5, 25)]), db)
    assert rows[0]["status"] == "ambiguous" and rows[0]["ambiguous_with"] in ("A", "B")
    assert summary["ambiguous"] == 1 and summary["old_radius_rmin"].get("n", 0) == 0


def test_heading_rejects_crossing_road_and_behind(db, tmp_path):
    east = sign_row(40, -5, 25, heading=90)
    north = sign_row(40, -5, 25, heading=0)
    behind = sign_row(-30, 0, 25, heading=270)
    rows, _ = av.validate(write_signs(tmp_path, [east, north, behind]), db)
    assert (rows[0]["status"], rows[0]["curve_id"]) == ("matched", "A")
    assert (rows[1]["status"], rows[1]["curve_id"]) == ("matched", "B")
    assert rows[2]["status"] == "no_match"


def test_heading_accepts_compass_words_and_direction_column(tmp_path):
    p = write_signs(tmp_path, [f"{LAT0},{LON0},25,a.jpg,NE", f"{LAT0},{LON0},25,b.jpg,xx"], header="lat,lon,advisory_mph,photo_filename,direction")
    signs, _ = av.load_signs(p)
    assert signs[0]["heading"] == 45.0
    assert "error" in signs[1]


def test_bad_rows_are_reported_not_dropped(db, tmp_path):
    p = write_signs(tmp_path, ["abc,-94,25,x.jpg,,", sign_row(-30, 0, 25), "95,-94,25,y.jpg,,", f"{LAT0},{LON0},,z.jpg,,"])
    rows, summary = av.validate(p, db)
    assert summary["signs"] == 4 and summary["bad_row"] == 3 and summary["matched"] == 1
    assert all(r["status"] for r in rows)


def test_speeds_errors_and_agreement_arithmetic(db, tmp_path):
    p = write_signs(tmp_path, [sign_row(-30, 0, 25)])
    rows, summary = av.validate(p, db)
    r = rows[0]
    old_expected = rf.advisory_speed_mph(100 * 0.8 / rf.FT, "paved")
    assert r["rydar_old_mph"] == old_expected and r["error_old_mph"] == old_expected - 25
    new_expected = rf.advisory_speed_mph(r["new_radius_ft"], "paved")
    assert r["rydar_new_mph"] == new_expected
    assert abs(r["new_radius_ft"] * rf.FT - 100) < 8
    assert summary["old_radius_rmin"]["mean_signed_error_mph"] == old_expected - 25


def test_agreement_function_known_values():
    a = av.agreement([0, 4, -5, 9, -12])
    assert a["n"] == 5
    assert a["exact_pct"] == pytest.approx(20) and a["within_5_mph_pct"] == pytest.approx(60) and a["within_10_mph_pct"] == pytest.approx(80)
    assert a["mean_signed_error_mph"] == pytest.approx(-0.8) and a["median_signed_error_mph"] == 0
    assert a["mean_abs_error_mph"] == pytest.approx(6.0) and a["rydar_lower_than_sign_pct"] == pytest.approx(40)
    assert av.agreement([]) == {"n": 0}


def test_unpaved_surface_uses_unpaved_friction(db, tmp_path):
    p = write_signs(tmp_path, [sign_row(4970, 0, 20)])
    r = av.validate(p, db)[0][0]
    assert r["curve_id"] == "C"
    assert r["rydar_old_mph"] == rf.advisory_speed_mph(r["old_radius_ft"], "unpaved")


def test_reports_written_and_synthetic_banner(db, tmp_path):
    comment = "# FAKE-EXAMPLE-DATA: invented"
    p = write_signs(tmp_path, [sign_row(-30, 0, 25, "fake1.jpg")], comment=comment)
    rows, summary = av.validate(p, db)
    assert summary["synthetic"] is True
    av.write_reports(rows, summary, tmp_path / "out", p)
    md = (tmp_path / "out" / "report.md").read_text()
    assert md.startswith("> **SYNTHETIC EXAMPLE DATA")
    assert json.loads((tmp_path / "out" / "summary.json").read_text())["synthetic"] is True
    with open(tmp_path / "out" / "report.csv", newline="") as f:
        out = list(csv.DictReader(f))
    assert out[0]["curve_id"] == "A" and out[0]["photo_filename"] == "fake1.jpg"


def test_real_file_has_no_synthetic_banner(db, tmp_path):
    p = write_signs(tmp_path, [sign_row(-30, 0, 25)])
    rows, summary = av.validate(p, db)
    av.write_reports(rows, summary, tmp_path / "o", p)
    assert summary["synthetic"] is False and "SYNTHETIC" not in (tmp_path / "o" / "report.md").read_text()


def test_only_notes_filter(db, tmp_path):
    p = write_signs(tmp_path, [sign_row(-30, 0, 25, notes="W1-2"), sign_row(-30, 1, 25, notes="W1-6")])
    assert av.validate(p, db, only_notes="W1-[1-5]")[1]["signs"] == 1


def test_template_and_example_files():
    header = (REPO / "tools/advisory_validation/template.csv").read_text().strip()
    assert header == "lat,lon,advisory_mph,photo_filename,heading,notes"
    signs, synthetic = av.load_signs(REPO / "tools/advisory_validation/example_signs_FAKE.csv")
    assert synthetic and len(signs) >= 5 and all("error" not in s for s in signs)
    assert all(s["photo_filename"].startswith("FAKE_") for s in signs)


@pytest.mark.skipif(not (REPO / "ios/RydAR/curves.sqlite").exists(), reason="curves.sqlite not present")
def test_example_file_matches_the_curves_it_was_built_around():
    path = REPO / "tools/advisory_validation/example_signs_FAKE.csv"
    rows, summary = av.validate(path, REPO / "ios/RydAR/curves.sqlite")
    signs, _ = av.load_signs(path)
    assert summary["synthetic"] and summary["matched"] >= 6
    hits = sum(1 for r, s in zip(rows, signs) if r["status"] == "matched" and r["curve_id"] in s["notes"])
    assert hits >= 6


# ---- EXIF helper -----------------------------------------------------------------------------------

def make_photo(path, lat=None, lon=None, heading=None, ref="T"):
    im = Image.new("RGB", (8, 8), "gray")
    exif = Image.Exif()
    if lat is not None:
        gps = {1: "N" if lat >= 0 else "S", 2: (abs(int(lat)), int((abs(lat) % 1) * 60), ((abs(lat) % 1) * 60 % 1) * 60),
               3: "E" if lon >= 0 else "W", 4: (abs(int(lon)), int((abs(lon) % 1) * 60), ((abs(lon) % 1) * 60 % 1) * 60)}
        if heading is not None:
            gps[16] = ref
            gps[17] = heading
        exif[0x8825] = gps
    im.save(path, exif=exif)


def test_exif_reads_lat_lon_heading(tmp_path):
    make_photo(tmp_path / "a.jpg", 36.062000, -94.157500, 123.4)
    r = exif_extract.read_photo(tmp_path / "a.jpg")
    assert r["lat"] == pytest.approx(36.062, abs=1e-5) and r["lon"] == pytest.approx(-94.1575, abs=1e-5)
    assert r["heading"] == pytest.approx(123.4, abs=0.1) and r["note"] == ""


def test_exif_missing_gps_and_magnetic_heading(tmp_path):
    make_photo(tmp_path / "n.jpg")
    assert exif_extract.read_photo(tmp_path / "n.jpg")["lat"] is None
    make_photo(tmp_path / "m.jpg", 36.0, -94.0, 10.0, ref="M")
    assert "magnetic" in exif_extract.read_photo(tmp_path / "m.jpg")["note"]


def test_exif_cli_writes_csv_that_validate_reads(tmp_path, db):
    photos = tmp_path / "photos"
    photos.mkdir()
    make_photo(photos / "sign_0001_25mph.jpg", LAT0, LON0 - 30 / M_LON, 90.0)
    make_photo(photos / "nogps.jpg")
    (photos / "notes.txt").write_text("ignored")
    out = tmp_path / "signs.csv"
    exif_extract.main([str(photos), "-o", str(out), "--advisory-from-name"])
    with open(out, newline="") as f:
        rows = list(csv.DictReader(f))
    assert [r["photo_filename"] for r in rows] == ["nogps.jpg", "sign_0001_25mph.jpg"]
    assert rows[0]["lat"] == "" and "no GPS" in rows[0]["notes"]
    assert rows[1]["advisory_mph"] == "25" and rows[1]["heading"] == "90.0"
    result, summary = av.validate(out, db)
    assert summary["signs"] == 2 and summary["bad_row"] == 1 and summary["matched"] == 1
    assert [r for r in result if r["status"] == "matched"][0]["curve_id"] == "A"


def test_nz_validation_helpers():
    pytest.importorskip("pandas")
    pytest.importorskip("pyproj")
    pytest.importorskip("shapely")
    pytest.importorskip("geopandas")
    import nz_cas_validation as nz

    assert nz.norm("SH 25A") == "SH25A" and nz.norm("Cardona Valley Rd") == "CARDONAVALLEYRD"
    m = nz.metrics([0, 4, -6, 12])
    assert m["n"] == 4 and m["within_5_mph_pct"] == 50 and m["within_10_mph_pct"] == 75 and m["mean_signed_error_mph"] == pytest.approx(2.5)
    x, y = nz.TO_NZTM.transform(174.7633, -36.8485)
    assert 1.74e6 < x < 1.76e6 and 5.91e6 < y < 5.93e6
