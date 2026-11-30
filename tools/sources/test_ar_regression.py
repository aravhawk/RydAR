import sqlite3
import unittest

from . import ar_regression


class ShippedArkansasRegression(unittest.TestCase):
    def test_warnable_population(self):
        with sqlite3.connect(f"file:{ar_regression.SHIPPED}?mode=ro", uri=True) as db:
            self.assertEqual(db.execute(f"SELECT COUNT(*), SUM({ar_regression.validate.WARNABLE_SQL}) FROM curves").fetchone(), (168357, 153309))
