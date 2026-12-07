import json
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

from . import _path  # noqa: F401
import datasets
import eval_arkansas
from labels import HEAD_CLASSES


class EvalFromPredictions(unittest.TestCase):
    def test_report_matches_hand_counts(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            rows = [
                ("a.jpg", "paved", "dry", "day", "v1"),
                ("b.jpg", "paved", "wet", "day", "v1"),
                ("c.jpg", "unpaved", "dry", "night", "v2"),
                ("d.jpg", "unpaved", "unknown", "night", "v2"),
            ]
            lines = ["image,material,friction,uneven,group,lighting"]
            for name, material, friction, light, group in rows:
                Image.new("RGB", (16, 16)).save(root / name)
                lines.append(f"{name},{material},{friction},unknown,{group},{light}")
            (root / "labels.csv").write_text("\n".join(lines) + "\n")
            samples = datasets.index_manifest(root)

            def one_hot(head, index, conf):
                n = len(HEAD_CLASSES[head])
                row = np.full(n, (1 - conf) / (n - 1))
                row[index] = conf
                return row

            # material predictions: a right, b right, c wrong, d right. friction: a right, b wrong, c right.
            preds = [
                np.concatenate([one_hot(0, 0, 0.9), one_hot(1, 0, 0.8), one_hot(2, 0, 0.5)]),
                np.concatenate([one_hot(0, 0, 0.9), one_hot(1, 0, 0.8), one_hot(2, 0, 0.5)]),
                np.concatenate([one_hot(0, 0, 0.9), one_hot(1, 0, 0.8), one_hot(2, 0, 0.5)]),
                np.concatenate([one_hot(0, 1, 0.9), one_hot(1, 0, 0.8), one_hot(2, 0, 0.5)]),
            ]
            flat = np.stack(preds)
            report = eval_arkansas.evaluate(samples, flat, resamples=20, cond_resamples=10, min_n=3, seed=1)
            material = report["overall"]["material"]
            self.assertEqual(material["n"], 4)
            self.assertAlmostEqual(material["accuracy"], 0.75)
            self.assertEqual(material["confusion_rows_truth_cols_pred"][:2], [[2, 0, 0], [1, 1, 0]])
            friction = report["overall"]["friction"]
            self.assertEqual(friction["n"], 3)
            self.assertAlmostEqual(friction["accuracy"], 2 / 3)
            self.assertEqual(report["overall"]["uneven"]["n"], 0)
            night = report["by_condition"]["lighting"]["night"]
            self.assertEqual(night["frames"], 2)
            self.assertTrue(night["small_sample"])
            self.assertAlmostEqual(night["material"]["accuracy"], 0.5)
            text = eval_arkansas.to_markdown(report, "T", {"x": "y"})
            self.assertIn("Small test set", text)
            self.assertIn("| material | 4 | 0.750", text)

    def test_predictions_csv_round_trip(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            Image.new("RGB", (16, 16)).save(root / "a.jpg")
            (root / "labels.csv").write_text("image,material,friction,uneven\na.jpg,paved,dry,smooth\n")
            samples = datasets.index_manifest(root)
            flat = np.array([[0.7, 0.2, 0.1, 0.4, 0.3, 0.2, 0.05, 0.05, 0.5, 0.2, 0.2, 0.1]])
            path = root / "p.csv"
            eval_arkansas.write_predictions(path, samples, flat)
            np.testing.assert_allclose(eval_arkansas.read_predictions(path, samples), flat, atol=1e-6)


if __name__ == "__main__":
    unittest.main()
