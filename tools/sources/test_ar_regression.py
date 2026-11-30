import sqlite3
import unittest

import ar_regression
from validate import WARNABLE_SQL


class ShippedArkansasRegression(unittest.TestCase):
    def test_warnable_population(self):
        with sqlite3.connect(f"file:{ar_regression.SHIPPED}?mode=ro", uri=True) as db:
            self.assertEqual(db.execute(f"SELECT COUNT(*), SUM({WARNABLE_SQL}) FROM curves").fetchone(), (168357, 153309))
