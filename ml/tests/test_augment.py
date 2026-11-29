import random
import unittest

import numpy as np
from PIL import Image

from . import _path  # noqa: F401
import augment


def road(size=(96, 96)):
    rng = np.random.default_rng(0)
    return Image.fromarray(rng.integers(60, 160, (size[1], size[0], 3), dtype=np.uint8), "RGB")


class Augment(unittest.TestCase):
    def test_every_op_keeps_size_and_mode_and_changes_pixels(self):
        image = road()
        for name, op in augment.OPS.items():
            out = op(image, random.Random(4), 0.8)
            self.assertEqual(out.size, image.size, name)
            self.assertEqual(out.mode, "RGB", name)
            self.assertFalse(np.array_equal(np.asarray(out), np.asarray(image)), name)

    def test_seeded_runs_repeat(self):
        config = augment.load_config("strong")
        a = augment.apply(road(), config, random.Random(9))
        b = augment.apply(road(), config, random.Random(9))
        self.assertTrue(np.array_equal(np.asarray(a), np.asarray(b)))

    def test_none_preset_is_identity_and_bad_json_ops_are_rejected(self):
        image = road()
        self.assertTrue(np.array_equal(np.asarray(augment.apply(image, augment.load_config("none"), random.Random(1))), np.asarray(image)))
        import json, tempfile, pathlib

        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "a.json"
            path.write_text(json.dumps({"hail": {"p": 1}}))
            with self.assertRaises(ValueError):
                augment.load_config(str(path))

    def test_probability_zero_and_one(self):
        image = road()
        off = augment.apply(image, {"fog": {"p": 0.0}}, random.Random(1))
        on = augment.apply(image, {"fog": {"p": 1.0, "strength": [0.9, 0.9]}}, random.Random(1))
        self.assertTrue(np.array_equal(np.asarray(off), np.asarray(image)))
        self.assertGreater(np.asarray(on).mean(), np.asarray(image).mean())


if __name__ == "__main__":
    unittest.main()
