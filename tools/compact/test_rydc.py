import math
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rydc  # noqa: E402


def arc_record(cid, lat, lon, radius_m, deg, n=12):
    step = 5.0
    coords = []
    th = 0.0
    x = y = 0.0
    ls = rydc.M_PER_DEG_LAT * math.cos(math.radians(lat))
    for _ in range(n):
        coords.append([lon + x / ls, lat + y / rydc.M_PER_DEG_LAT])
        x += step * math.sin(th)
        y += step * math.cos(th)
        th += math.radians(deg) * (step / (radius_m * math.radians(deg)))
    return {"id": cid, "county": "Test", "road_name": "N Test Rd", "surface": "paved: asphalt", "radius_ft": radius_m * 3.28084,
            "deflection_deg": 33.4, "rd_class": "County", "rd_design": "Single Carriageway",
            "closed_loop": 0, "quality_flags": "", "lat": coords[n // 2][1], "lon": coords[n // 2][0],
            "coordinates": coords}


class RoundTrip(unittest.TestCase):
    def test_bits(self):
        w = rydc.BitWriter()
        vals = [(5, 0), (0, 3), (1000, 4), (123456, 4)]
        for v, k in vals:
            w.eg(v, k)
            w.zz(-v, k)
        r = rydc.BitReader(w.finish())
        for v, k in vals:
            self.assertEqual(r.eg(k), v)
            self.assertEqual(r.zz(k), -v)

    def test_pack_roundtrip(self):
        recs = [arc_record("005-1-0", 36.1, -94.1, 90, 40), arc_record("005-1-1", 36.1005, -94.1003, 150, 10),
                arc_record("005-2-7", 35.2, -93.0, 60, 70)]
        recs[1]["surface"] = "u"
        bad = dict(recs[0], id="005-9-9", quality_flags="closed_loop")
        with tempfile.TemporaryDirectory() as d:
            stats = rydc.build_pack(recs + [bad], os.path.join(d, "t.rydc"), workers=1)
            self.assertEqual(stats["dropped_unwarnable"], 1)
            pack = rydc.read_pack(os.path.join(d, "t.rydc"))
            got = {c["id"]: c for c in pack.curves()}
        self.assertEqual(set(got), {"005-1-0", "005-1-1", "005-2-7"})
        self.assertTrue(got["005-1-0"]["paved"])
        self.assertFalse(got["005-1-1"]["paved"])
        for rec in recs:
            c = got[rec["id"]]
            self.assertAlmostEqual(c["radius_ft"], rec["radius_ft"], delta=0.0101)
            self.assertEqual(c["deflection_deg"], 33.0)
            self.assertEqual(c["road_name"], "N Test Rd")
            ls = rydc.M_PER_DEG_LAT * math.cos(math.radians(rec["lat"]))
            for (lo, la), (lo2, la2) in zip(rec["coordinates"], c["coordinates"]):
                self.assertLess(math.hypot((lo - lo2) * ls, (la - la2) * rydc.M_PER_DEG_LAT), 0.8)

    def test_kinked_line_uses_corners_and_stays_in_tolerance(self):
        coords = [[-94.0 + i * 5e-5 * (1 if i < 6 else 0.3), 36.0 + (0 if i < 6 else (i - 5) * 4.5e-5)] for i in range(12)]
        rec = arc_record("005-3-0", 36.0, -94.0, 90, 40)
        rec["coordinates"] = coords
        rec["lat"], rec["lon"] = coords[4][1], coords[4][0]
        with tempfile.TemporaryDirectory() as d:
            stats = rydc.build_pack([rec], os.path.join(d, "k.rydc"), workers=1)
            got = list(rydc.read_pack(os.path.join(d, "k.rydc")).curves())[0]
        self.assertTrue(any(length == 0 for length, _ in got["pieces"]))
        self.assertEqual(stats["fit_err_over_tol"], 0)

    def test_radius_signature_preserved(self):
        for r in (50.0, 99.995, 149.999, 150.0, 285.37, 594.21):
            code, ok = rydc.quantize_radius(r)
            self.assertTrue(ok, r)
            self.assertLess(abs(code * 0.01 - r), 0.03)

    def test_id_rejects_padding(self):
        with self.assertRaises(ValueError):
            rydc.parse_id("007-01-3")


if __name__ == "__main__":
    unittest.main()
