import json
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
from PIL import Image

from . import _path  # noqa: F401
import extract_frames
import label_server


class Extract(unittest.TestCase):
    def test_iso6709(self):
        self.assertEqual(extract_frames.parse_iso6709("+36.0625-094.1574+390.000/"), (36.0625, -94.1574))
        self.assertIsNone(extract_frames.parse_iso6709("garbage"))

    def test_gpx_interpolation_and_gaps(self):
        t0 = datetime(2026, 1, 1, 12, 0, 0, tzinfo=timezone.utc)
        t1 = datetime(2026, 1, 1, 12, 0, 10, tzinfo=timezone.utc)
        t2 = datetime(2026, 1, 1, 12, 5, 0, tzinfo=timezone.utc)
        points = [(t0, 36.0, -94.0), (t1, 36.1, -94.1), (t2, 37.0, -95.0)]
        mid = extract_frames.gpx_at(points, datetime(2026, 1, 1, 12, 0, 5, tzinfo=timezone.utc))
        self.assertAlmostEqual(mid[0], 36.05)
        self.assertAlmostEqual(mid[1], -94.05)
        self.assertIsNone(extract_frames.gpx_at(points, datetime(2026, 1, 1, 12, 2, 0, tzinfo=timezone.utc)))
        self.assertIsNone(extract_frames.gpx_at(points, datetime(2025, 1, 1, tzinfo=timezone.utc)))

    def test_duplicate_frames_are_dropped(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            rng = np.random.default_rng(1)
            base = rng.integers(0, 255, (72, 128, 3), dtype=np.uint8)
            other = rng.integers(0, 255, (72, 128, 3), dtype=np.uint8)
            frames = []
            for i, array in enumerate((base, base, other, other)):
                path = folder / f"f{i}.jpg"
                Image.fromarray(array).save(path, quality=95)
                frames.append((path, float(i)))
            kept = extract_frames.drop_duplicates(frames, 4.0)
            self.assertEqual([p.name for p, _ in kept], ["f0.jpg", "f2.jpg"])
            self.assertFalse((folder / "f1.jpg").exists())


class Server(unittest.TestCase):
    def make(self, tmp):
        folder = Path(tmp)
        (folder / "v").mkdir()
        for name in ("a", "b"):
            Image.new("RGB", (32, 24)).save(folder / "v" / f"{name}.jpg")
        (folder / "frames.csv").write_text(
            "image,video,t_sec,abs_time,lat,lon,gps_source\n"
            "v/a.jpg,v,0.00,,36.1,-94.1,gpx\nv/b.jpg,v,2.00,,36.2,-94.2,gpx\n"
        )
        return label_server.Store(folder)

    def test_validation(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = self.make(tmp)
            with self.assertRaises(ValueError):
                store.save({"image": "v/a.jpg", "material": "tarmac"})
            with self.assertRaises(ValueError):
                store.save({"image": "v/a.jpg"})
            with self.assertRaises(ValueError):
                store.save({"image": "../x.jpg", "material": "paved"})
            store.save({"image": "v/a.jpg", "skip": True})

    def test_resume_last_line_wins_and_export(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = self.make(tmp)
            store.save({"image": "v/a.jpg", "material": "paved", "friction": "dry", "lighting": "day"})
            store.save({"image": "v/a.jpg", "material": "unpaved", "friction": "wet", "uneven": "severe"})
            store.save({"image": "v/b.jpg", "skip": True})
            again = label_server.Store(Path(tmp))
            self.assertEqual(again.labels["v/a.jpg"]["material"], "unpaved")
            self.assertEqual(len(again.labels), 2)
            out = again.export()
            lines = out.read_text().splitlines()
            self.assertEqual(len(lines), 2)
            self.assertIn("unpaved,wet,severe,v,dash", lines[1])
            self.assertEqual(len((Path(tmp) / "labels.jsonl").read_text().splitlines()), 3)

    def test_export_round_trips_through_the_manifest_adapter(self):
        import datasets

        with tempfile.TemporaryDirectory() as tmp:
            store = self.make(tmp)
            store.save({"image": "v/a.jpg", "material": "paved", "uneven": "smooth", "weather": "fog"})
            store.export()
            rows = datasets.index_manifest(Path(tmp))
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0].target, (0, -1, 0))
            self.assertEqual(rows[0].meta["weather"], "fog")
            self.assertEqual(rows[0].group, "v")


if __name__ == "__main__":
    unittest.main()
