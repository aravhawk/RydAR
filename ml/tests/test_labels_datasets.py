import csv
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

from . import _path  # noqa: F401
import datasets
from labels import MASK, parse_head_label


def write_image(path: Path, size=(64, 48), color=(90, 90, 90)):
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.new("RGB", size, color).save(path)


class LabelWords(unittest.TestCase):
    def test_unknown_words_are_masked_not_cant_tell(self):
        for word in ("", "unknown", "Unknown", None, "-1"):
            self.assertEqual(parse_head_label(0, word), MASK)
        self.assertEqual(parse_head_label(0, "cant_tell"), 2)
        self.assertEqual(parse_head_label(1, "snow-ice"), 3)

    def test_bad_word_raises(self):
        with self.assertRaises(ValueError):
            parse_head_label(2, "bumpy")


class Adapters(unittest.TestCase):
    def test_rscd_folders_mask_heads_the_set_does_not_label(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_image(root / "dry_gravel" / "a.jpg")
            write_image(root / "fresh_snow" / "b.jpg")
            write_image(root / "wet_asphalt_severe" / "c.jpg")
            write_image(root / "notaclass" / "d.jpg")
            rows = {Path(s.path).name: s.target for s in datasets.index_rscd(root)}
        self.assertEqual(rows["a.jpg"], (1, 0, MASK))
        self.assertEqual(rows["b.jpg"], (MASK, 3, MASK))
        self.assertEqual(rows["c.jpg"], (0, 1, 2))
        self.assertNotIn("d.jpg", rows)

    def test_rtk_masks_become_material_only_and_blocks_group_frames(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "RTK"
            for number, code in ((3, 1), (7, 3), (120, 2), (121, 0)):
                write_image(root / "image" / f"{number:09d}.png", (100, 80))
                mask = np.zeros((80, 100), dtype=np.uint8)
                mask[40:, 20:80] = code
                Image.fromarray(mask).save(root / "label" / f"{number:09d}.png") if (root / "label").mkdir(exist_ok=True) is None else None
            rows = {Path(s.path).stem: s for s in datasets.index_rtk(Path(tmp))}
        self.assertEqual(rows["000000003"].target, (0, MASK, MASK))
        self.assertEqual(rows["000000007"].target, (1, MASK, MASK))
        self.assertEqual(rows["000000120"].target[0], 0)
        self.assertNotIn("000000121", rows)
        self.assertEqual(rows["000000003"].group, rows["000000007"].group)
        self.assertNotEqual(rows["000000003"].group, rows["000000120"].group)

    def test_manifest_reads_unknown_as_mask_and_skips_blank_rows(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write_image(root / "a.jpg")
            write_image(root / "b.jpg")
            with (root / "labels.csv").open("w", newline="") as handle:
                writer = csv.writer(handle)
                writer.writerow(["image", "material", "friction", "uneven", "video", "lighting"])
                writer.writerow(["a.jpg", "unpaved", "unknown", "", "v1", "night"])
                writer.writerow(["b.jpg", "", "", "", "v1", "day"])
            rows = datasets.index_manifest(root)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0].target, (1, MASK, MASK))
        self.assertEqual(rows[0].group, "v1")
        self.assertEqual(rows[0].meta["lighting"], "night")
        self.assertEqual(rows[0].crop, datasets.DASH_CROP)


class Split(unittest.TestCase):
    def test_groups_never_straddle_the_cut(self):
        samples = [datasets.Sample(f"/x/{i}.png", (0, MASK, MASK), "rtk", group=f"g{i // 5}") for i in range(200)]
        train, val = datasets.split_samples(samples, 0.25, seed=3)
        self.assertTrue(val)
        self.assertEqual({s.group for s in train} & {s.group for s in val}, set())

    def test_split_is_deterministic_and_stratified(self):
        samples = [datasets.Sample(f"/x/{c}{i}.jpg", (0, 0, 0), "rscd", stratum=c) for c in "ab" for i in range(20)]
        first = datasets.split_samples(samples, 0.1, seed=5)
        second = datasets.split_samples(samples, 0.1, seed=5)
        self.assertEqual(first, second)
        self.assertEqual(sorted({s.stratum for s in first[1]}), ["a", "b"])


if __name__ == "__main__":
    unittest.main()
