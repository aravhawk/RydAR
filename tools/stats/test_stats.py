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


if __name__ == "__main__":
    unittest.main()
