"""Run: python3 -m unittest discover -s tools/stats"""

import re
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from curve_rules import can_warn, is_ramp_design, road_surface  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]


class CurveRules(unittest.TestCase):
    def test_surface_labels_match_screening_tests(self):
        for label in ["paved", "Paved", "p", "paved: asphalt", "paved asphalt", "paved: chip seal", "asphalt", "concrete", "chipnseal"]:
            self.assertEqual(road_surface(label), "paved", label)
        for label in ["", "unknown", "Unknown", "unpaved", "u", "unpaved gravel", "gravel", "dirt", None]:
            self.assertEqual(road_surface(label), "unpaved", label)

    def test_designs_match_trip_engine_tests(self):
        for design in ["", None, "SC", "DC", "Dual Carriage", "Single Carriageway", "Frontage Road"]:
            self.assertFalse(is_ramp_design(design), design)
        for design in ["At-Grade Ramp", "Driveway", "Traffic Circle"]:
            self.assertTrue(is_ramp_design(design), design)

    def test_can_warn(self):
        self.assertTrue(can_warn("", 0, 80, "County", ""))
        self.assertFalse(can_warn("", 0, 80, "Ramp", ""))
        self.assertFalse(can_warn("", 0, 80, "Private", "Single Carriageway"))
        self.assertFalse(can_warn("", 1, 200, "County", ""))
        self.assertFalse(can_warn("", 0, 49.9, "County", ""))
        self.assertTrue(can_warn("", 0, 50, None, None))
        self.assertFalse(can_warn("sparse_vertices_gt25m", 0, 200, "County", ""))
        self.assertFalse(can_warn(" ", 0, 200, "County", "At-Grade Ramp"))


class SwiftStillAgrees(unittest.TestCase):
    """The rules above are copies; these fail when the Swift they copy changes."""

    def test_trip_engine(self):
        source = (ROOT / "ios/RydAR/TripEngine.swift").read_text()
        body = re.search(r"func canWarn\(on curve: Curve\) -> Bool \{(.*?)\n\}", source, re.S).group(1)
        rules = [line.strip() for line in body.strip().splitlines()]
        self.assertEqual(rules, [
            "if !curve.qualityFlags.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }",
            "if curve.closedLoop { return false }",
            "if curve.radiusFeet < 50 { return false }",
            'if curve.roadClass.range(of: "private", options: .caseInsensitive) != nil { return false }',
            'if curve.roadClass.range(of: "ramp", options: .caseInsensitive) != nil { return false }',
            "if isRampDesign(curve.roadDesign) { return false }",
            "return true",
        ])
        allowed = re.search(r"let allowed = \[(.*?)\]", source, re.S).group(1)
        self.assertEqual(sorted(re.findall(r'"([^"]+)"', allowed)), sorted(["single carriageway", "dual carriageway", "frontage road", "sc", "dc", "dual carriage"]))

    def test_store_filters(self):
        source = (ROOT / "ios/RydAR/SQLiteCurveStore.swift").read_text()
        self.assertIn("quality_flags = '' AND closed_loop = 0 AND radius_ft >= 50", source)

    def test_screening_surface(self):
        source = (ROOT / "ios/RydAR/Screening.swift").read_text()
        self.assertIn('name == "p" || name == "paved" || name.hasPrefix("paved ") || name.hasPrefix("paved:")', source)
        self.assertIn('case "asphalt", "concrete", "chipnseal", "chip seal", "chipseal":', source)


class NationalCounts(unittest.TestCase):
    def setUp(self):
        import json
        import tempfile

        self.root = Path(tempfile.mkdtemp())
        (self.root / "data").mkdir()
        manifest = {"version": 1, "generated": "2026-11-29", "packs": [
            {"code": "AL", "curves": 9, "sha256": "ab", "bytes": 3, "source_extract_date": "2026-11-28"},
            {"code": "VA", "curves": 7, "source_extract_date": "2026-11-28"},
            {"code": "ZZ", "curves": 1},
        ]}
        counties = {"generated": "2026-11-29", "states": {
            "AL": {"curves": 9, "counties": [{"fips": "01001", "name": "Autauga", "curves": 4}, {"fips": "01003", "name": "Baldwin", "curves": 5}]},
        }}
        (self.root / "data/state-manifest.json").write_text(json.dumps(manifest))
        (self.root / "data/county-counts.json").write_text(json.dumps(counties))

    def test_manifest_counts_with_fips_keyed_counties(self):
        from national import load_external, state_entry

        records, provenance = load_external(self.root)
        self.assertNotIn("ZZ", records)
        self.assertEqual(set(provenance), {"manifest", "county_counts"})
        al = state_entry("AL", records["AL"], None)
        self.assertEqual((al["curves"], al["county_count"], al["status"]), (9, 2, "pack"))
        self.assertEqual(al["counties"]["01003"], {"name": "Baldwin", "curves": 5})
        self.assertIsNone(al["paved"])
        va = state_entry("VA", records["VA"], None)
        self.assertEqual((va["curves"], va["counties"], va["county_count"]), (7, None, None))

    def test_counties_that_do_not_sum_to_the_state_stop_the_run(self):
        import json
        from national import load_external

        path = self.root / "data/county-counts.json"
        data = json.loads(path.read_text())
        data["states"]["AL"]["counties"][0]["curves"] = 3
        data["states"]["AL"]["curves"] = 9
        path.write_text(json.dumps(data))
        with self.assertRaises(SystemExit):
            load_external(self.root)

    def test_a_state_with_no_data_has_no_number(self):
        from national import state_entry

        entry = state_entry("WA", None, None)
        self.assertEqual((entry["status"], entry["curves"], entry["paved"]), ("pending", None, None))

    def test_missing_inputs_leave_only_what_is_measured(self):
        import tempfile
        from national import load_external

        records, provenance = load_external(Path(tempfile.mkdtemp()))
        self.assertEqual((records, provenance), ({}, {}))


if __name__ == "__main__":
    unittest.main()
