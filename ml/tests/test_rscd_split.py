import unittest

from . import _path  # noqa: F401
import rscd_split


class Split(unittest.TestCase):
    def test_parse_name(self):
        self.assertEqual(rscd_split.parse_name("202202112215592-dry-gravel.jpg"), ("20220211", 22))
        self.assertEqual(rscd_split.parse_name("20220126.jpg")[0], "20220126")
        with self.assertRaises(ValueError):
            rscd_split.parse_name("abc.jpg")

    def test_clock_period(self):
        self.assertEqual(rscd_split.clock_period(12), "day")
        self.assertEqual(rscd_split.clock_period(18), "dawn_dusk")
        self.assertEqual(rscd_split.clock_period(23), "night")
        self.assertEqual(rscd_split.clock_period(None), "unknown")

    def test_assignment_covers_every_class_and_is_deterministic(self):
        days = [f"2022{m:02d}{d:02d}" for m in (1, 2, 3) for d in range(1, 21)]
        class_days = {
            "a": {d: 100 for d in days},
            "b": {d: 80 for d in days[::2]},
            "c": {d: 50 for d in days[:12]},
        }
        first, seed = rscd_split.assign_days(class_days)
        again, seed2 = rscd_split.assign_days(class_days)
        self.assertEqual((first, seed), (again, seed2))
        for counts in class_days.values():
            for side in ("val", "test"):
                self.assertGreaterEqual(sum(1 for d in counts if first[d] == side), rscd_split.MIN_DAYS)
        self.assertEqual(set(first.values()), {"train", "val", "test"})


if __name__ == "__main__":
    unittest.main()
