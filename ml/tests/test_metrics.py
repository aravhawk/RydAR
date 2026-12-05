import unittest

import numpy as np

from . import _path  # noqa: F401
import metrics


class Metrics(unittest.TestCase):
    def test_macro_f1_hand_computed(self):
        truth = np.array([0, 0, 0, 1, 1, 2])
        pred = np.array([0, 0, 1, 1, 1, 0])
        matrix = metrics.confusion(truth, pred, 3)
        self.assertEqual(matrix.tolist(), [[2, 1, 0], [0, 2, 0], [1, 0, 0]])
        # class0 P=2/3 R=2/3 F1=2/3; class1 P=2/3 R=1 F1=0.8; class2 F1=0
        self.assertAlmostEqual(metrics.macro_f1(truth, pred, 3), (2 / 3 + 0.8 + 0) / 3)

    def test_macro_f1_ignores_classes_without_true_examples(self):
        truth = np.array([0, 0, 1])
        pred = np.array([0, 2, 1])
        self.assertAlmostEqual(metrics.macro_f1(truth, pred, 3), (2 / 3 + 1.0) / 2)

    def test_ece_perfectly_calibrated_and_overconfident(self):
        truth = np.array([0, 0, 0, 0])
        self.assertAlmostEqual(metrics.ece(truth, np.array([0, 0, 0, 1]), np.full(4, 0.75)), 0.0)
        self.assertAlmostEqual(metrics.ece(truth, np.array([1, 1, 1, 1]), np.full(4, 0.9)), 0.9)

    def test_head_report_skips_unlabeled_rows_and_bootstrap_is_seeded(self):
        probs = np.array([[0.9, 0.1], [0.2, 0.8], [0.6, 0.4], [0.5, 0.5]])
        truth = [0, 1, -1, 1]
        groups = ["a", "a", "b", "c"]
        one = metrics.head_report(truth, probs, ("x", "y"), groups, resamples=50, seed=1)
        two = metrics.head_report(truth, probs, ("x", "y"), groups, resamples=50, seed=1)
        self.assertEqual(one["n"], 3)
        self.assertAlmostEqual(one["accuracy"], 2 / 3)
        self.assertEqual(one, two)
        low, high = one["ci95"]["accuracy"]
        self.assertLessEqual(low, one["accuracy"] + 1e-9)
        self.assertGreaterEqual(high, one["accuracy"] - 1e-9)
        self.assertEqual(one["ci95"]["clusters"], 2)


if __name__ == "__main__":
    unittest.main()
