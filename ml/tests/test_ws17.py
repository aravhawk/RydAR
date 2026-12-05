import csv
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

from ml.tests import _path  # noqa: F401

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ws17"))

import slices  # noqa: E402

try:
    import torch  # noqa: E402

    import gpu_aug  # noqa: E402
except ImportError:  # CI installs numpy and pillow only
    torch = None


@unittest.skipIf(torch is None, "torch is not installed")
class GpuAugTests(unittest.TestCase):
    def test_every_op_keeps_shape_and_range(self):

        x = torch.rand(4, 3, 64, 64)
        s = torch.full((4,), 0.8)
        for name, op in gpu_aug.OPS.items():
            y = op(x.clone(), s).clamp(0, 1)
            self.assertEqual(y.shape, x.shape, name)
            self.assertTrue(torch.isfinite(y).all(), name)

    def test_presets_are_valid_and_none_is_identity_without_flip(self):
        x = torch.rand(2, 3, 32, 32)
        self.assertTrue(torch.equal(gpu_aug.augment(x, "none", flip=False), x))
        for preset in gpu_aug.PRESETS.values():
            self.assertTrue(set(preset) <= set(gpu_aug.OPS))

    def test_augment_changes_images_under_strong_preset(self):
        torch.manual_seed(0)
        x = torch.rand(16, 3, 64, 64)
        y = gpu_aug.augment(x, "strong2", flip=False)
        self.assertGreater(float((x - y).abs().mean()), 0.001)


class SliceTests(unittest.TestCase):
    def test_risk_coverage_improves_when_confident_calls_are_right(self):
        rows = []
        for i in range(100):
            confident = i < 80
            p = [0.95, 0.05] if confident else [0.55, 0.45]
            truth = "paved" if (confident or i % 2 == 0) else "unpaved"
            rows.append({"image": f"a{i}_0.jpg", "material": truth, "friction": "unknown", "uneven": "unknown", "group": f"g{i % 5}",
                         "p_material_paved": p[0], "p_material_unpaved": p[1], "p_material_cant_tell": 0.0,
                         **{f"p_friction_{c}": 0.2 for c in slices.CLASSES[1]}, **{f"p_uneven_{c}": 0.25 for c in slices.CLASSES[2]}})
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "p.csv"
            with path.open("w", newline="") as handle:
                writer = csv.DictWriter(handle, fieldnames=list(rows[0].keys()))
                writer.writeheader()
                writer.writerows(rows)
            preds = slices.Preds(path)
            rc = slices.risk_coverage(preds, 0)
            self.assertEqual(rc["100"]["accuracy"], 0.9)
            self.assertEqual(rc["80"]["accuracy"], 1.0)
            numbers = slices.head_numbers(preds, 0)
            self.assertEqual(numbers["n"], 100)
            self.assertAlmostEqual(numbers["accuracy"], 0.9)
            self.assertEqual(slices.head_numbers(preds, 1)["n"], 0)


if __name__ == "__main__":
    unittest.main()
