import unittest

from .hpms import label_of


class HPMSRouteLabelTests(unittest.TestCase):
    def test_missing_route_signing_does_not_generate_a_label(self):
        for signing in (None, float("nan")):
            with self.subTest(signing=signing):
                self.assertEqual(label_of("UNNAMED", 17, signing), "")
        self.assertEqual(label_of("UNNAMED", 17, 3), "US 17")
