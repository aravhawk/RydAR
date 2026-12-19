"""BendAhead tests. Standard library only, so they run without numpy or torch."""

import copy
import json
import math
import tempfile
import unittest
from pathlib import Path

from . import _path  # noqa: F401  (must run before the bendahead imports)
from bendahead import LICENSE_STATUS, evaluate, export, extract, split, synthetic, train
from bendahead import geometry as g
from bendahead.metrics import auroc, bend_table, catch_at
from bendahead.model import BendNet


def arc_road(radius, degrees, lead_in=120.0, lead_out=100.0, sign=1):
    pts = [(x, 0.0) for x in range(0, int(lead_in) + 1, 5)]
    for i in range(1, int(degrees) + 1):
        a = math.radians(i)
        pts.append((lead_in + radius * math.sin(a), sign * radius * (1 - math.cos(a))))
    ex, ey = pts[-1]
    h = sign * math.radians(degrees)
    pts += [(ex + d * math.cos(h), ey + d * math.sin(h)) for d in range(5, int(lead_out) + 1, 5)]
    return pts


def bends_of(points):
    rp, _ = g.resample(points, g.STEP_M)
    k = g.signed_curvature(rp)
    return k, g.detect_bends(k)


class Geometry(unittest.TestCase):
    def test_straight_road_has_no_bends(self):
        self.assertEqual(bends_of([(x, 0.0) for x in range(0, 400, 10)])[1], [])

    def test_arc_radius_turn_and_direction(self):
        for sign in (1, -1):
            _, bends = bends_of(arc_road(40, 90, sign=sign))
            self.assertEqual(len(bends), 1)
            b = bends[0]
            self.assertEqual(b.sign, sign)
            self.assertAlmostEqual(b.min_radius_m, 40, delta=3)
            self.assertAlmostEqual(b.deflection_deg, 90, delta=6)
            self.assertAlmostEqual(b.start, 120, delta=4)

    def test_resample_spacing_and_tags(self):
        pts, tags = g.resample([(0, 0), (10, 0), (10, 10)], 1.0, tags=["a", "b", "c"])
        self.assertEqual(len(pts), 21)
        for p, q in zip(pts, pts[1:]):
            self.assertAlmostEqual(math.dist(p, q), 1.0, places=9)
        self.assertEqual(tags[5], "a")
        self.assertEqual(tags[15], "b")

    def test_profile_sees_order_and_ablation_does_not(self):
        class Fixed:
            def uniform(self, a, b):
                return {(18, 35): 25, (90, 140): 110}[(a, b)]

        profiles, free = [], []
        for shape in synthetic.ORDER_ONLY:
            pts, _, _ = synthetic._road(shape, Fixed(), 1)
            k, bends = bends_of(pts)
            self.assertEqual(len(bends), 1)
            b = bends[0]
            profiles.append(g.profile(k, b.start, b.sign))
            free.append(g.order_free_profile(k, b))
        # Same radii in opposite order: the profiles disagree near entry...
        self.assertGreater(max(abs(a - b) for a, b in zip(*profiles)), 0.5)
        # ...and the order-free inputs agree up to how the synthetic arcs were sampled.
        self.assertLess(max(abs(a - b) for a, b in zip(*free)), 0.1)
        self.assertEqual(free[0], sorted(free[0]))

    def test_order_free_input_is_unchanged_by_driving_the_road_backwards(self):
        class Fixed:
            def uniform(self, a, b):
                return {(18, 35): 22, (90, 140): 120}[(a, b)]

        pts, _, _ = synthetic._road("tightens_late", Fixed(), 1)
        k, fwd = bends_of(pts)
        kr, back = bends_of(list(reversed(pts)))
        self.assertEqual((len(fwd), len(back)), (1, 1))
        a, b = g.order_free_profile(k, fwd[0]), g.order_free_profile(kr, back[0])
        self.assertLess(max(abs(x - y) for x, y in zip(a, b)), 0.05)
        pa, pb = g.profile(k, fwd[0].start, fwd[0].sign), g.profile(kr, back[0].start, back[0].sign)
        self.assertGreater(max(abs(x - y) for x, y in zip(pa, pb)), 0.5)

    def test_physics_advisory_matches_app_formula(self):
        # Screening.swift: V = sqrt(15 R_ft (e + f)) mph, low end e = -0.02, f = 0.15 paved
        r_m = 100.0
        mph = math.sqrt(15 * r_m * 3.28084 * 0.13)
        self.assertAlmostEqual(g.physics_advisory_mps(r_m), mph * 0.44704, places=9)


class Av2Map(unittest.TestCase):
    def test_lane_centerline_from_boundaries_and_city_names(self):
        from bendahead import av2_io

        seg = {"id": 7, "is_intersection": True, "successors": [8], "predecessors": [],
               "left_lane_boundary": [{"x": 0, "y": 2, "z": 0}, {"x": 10, "y": 2, "z": 0}],
               "right_lane_boundary": [{"x": 0, "y": -2, "z": 0}, {"x": 5, "y": -2, "z": 0}, {"x": 10, "y": -2, "z": 0}]}
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "log_map_archive_x.json"
            p.write_text(json.dumps({"lane_segments": {"7": seg}}))
            lanes = av2_io.load_map(p)
        lane = lanes["7"]
        self.assertEqual(lane["successors"], ["8"])
        self.assertTrue(lane["is_intersection"])
        self.assertAlmostEqual(lane["centerline"][0][1], 0.0)
        self.assertAlmostEqual(lane["centerline"][-1][0], 10.0)
        self.assertEqual(av2_io.normalize_city("dearborn"), "detroit")
        self.assertEqual(av2_io.normalize_city("WASHINGTON-DC"), "washington-dc")
        with self.assertRaises(ValueError):
            av2_io.normalize_city("boston")


class Labels(unittest.TestCase):
    cfg = split.manifest()["label"]

    def test_largest_drop(self):
        self.assertEqual(extract.largest_drop([10, 12, 9, 13, 8, 11]), (5, 3, 4))
        self.assertEqual(extract.largest_drop([1, 2, 3])[0], 0.0)

    def test_slowdown_onset_and_negative(self):
        s = [i * 1.0 for i in range(101)]  # 1 m per sample, entry at 80
        v = [12.0 if x < 50 else max(7.0, 12.0 - (x - 50) * 0.5) for x in s]
        lab, why = extract.label_pass(s, v, 80.0, self.cfg)
        self.assertIsNone(why)
        self.assertEqual(lab["y"], 1)
        self.assertAlmostEqual(lab["drop_mps"], 5.0)
        self.assertAlmostEqual(lab["onset_m"], 80 - 52)  # 1 m/s below the 12 m/s peak at s = 52
        lab, _ = extract.label_pass(s, [12.0 - x * 0.02 for x in s], 80.0, self.cfg)
        self.assertEqual(lab["y"], 0)
        self.assertIsNone(lab["onset_m"])

    def test_unusable_approaches(self):
        s = [50.0 + i for i in range(60)]
        self.assertEqual(extract.label_pass(s, [10.0] * 60, 80.0, self.cfg)[1], "short_approach")
        self.assertEqual(extract.label_pass(s, [10.0] * 60, 200.0, self.cfg)[1], "never_reached_entry")
        s = [float(i) for i in range(100)]
        self.assertEqual(extract.label_pass(s, [1.0] * 100, 80.0, self.cfg)[1], "stationary")


class NoLeak(unittest.TestCase):
    def test_features_do_not_depend_on_speed(self):
        scn = synthetic.make_world(seed=3, bends_per_city=4, passes_per_bend=1)[0]
        rows, _ = extract.extract_scenario(scn)
        self.assertTrue(rows)
        slow = copy.deepcopy(scn)
        tr = slow["tracks"]["veh"]
        tr["vx"] = [x * 0.4 for x in tr["vx"]]
        tr["vy"] = [y * 0.4 for y in tr["vy"]]
        rows2, _ = extract.extract_scenario(slow)
        self.assertEqual([r["features"] for r in rows], [r["features"] for r in rows2])
        self.assertEqual(set(rows[0]["features"]), {"profile", "profile_order_free", "scalars"})


class Metrics(unittest.TestCase):
    def test_catch_at_hand_computed(self):
        table = {"a": (0.9, 5, 10), "b": (0.8, 0, 10), "c": (0.1, 3, 10), "d": (0.2, 2, 10)}
        self.assertAlmostEqual(catch_at(table, 0.25), 0.5)   # top 1 of 4 bends: a has 5 of 10 slowdowns
        self.assertAlmostEqual(catch_at(table, 0.5), 0.5)    # a, b
        self.assertAlmostEqual(catch_at(table, 0.75), 0.7)   # a, b, d

    def test_catch_ties_do_not_depend_on_order(self):
        t1 = {"x": (1.0, 1, 1), "y": (1.0, 0, 1), "z": (0.0, 0, 1), "w": (0.0, 0, 1)}
        t2 = dict(reversed(list(t1.items())))
        self.assertEqual(catch_at(t1, 0.25), catch_at(t2, 0.25))

    def test_bend_table_means_scores(self):
        rows = [{"bend_key": "a", "label": {"slowdown": 1}, "s": 0.2}, {"bend_key": "a", "label": {"slowdown": 0}, "s": 0.4}]
        self.assertEqual(bend_table(rows, lambda r: r["s"])["a"][1:], (1, 2))
        self.assertAlmostEqual(bend_table(rows, lambda r: r["s"])["a"][0], 0.3)

    def test_auroc(self):
        self.assertAlmostEqual(auroc([0, 0, 1, 1], [0.1, 0.4, 0.35, 0.8]), 0.75)
        self.assertAlmostEqual(auroc([0, 1], [0.5, 0.5]), 0.5)


class Model(unittest.TestCase):
    def test_learns_a_separable_rule_and_round_trips(self):
        import random
        rng = random.Random(0)
        data = []
        for _ in range(400):
            x = [rng.uniform(-1, 1) for _ in range(5)]
            y = int(x[0] - x[3] > 0)
            data.append((x, y, 20.0 + 10 * x[1] if y else None))
        net = BendNet(5, 6, seed=1)
        net.fit(data, epochs=30, lr=0.01, l2=0.0, where_weight=0.5, batch=32, seed=1)
        acc = sum((net.predict(x)[0] > 0.5) == bool(y) for x, y, _ in data) / len(data)
        self.assertGreater(acc, 0.95)
        twin = BendNet.from_dict(json.loads(json.dumps(net.to_dict())))
        self.assertEqual(twin.sha256(), net.sha256())
        self.assertEqual(twin.predict(data[0][0]), net.predict(data[0][0]))


class SplitAndSeal(unittest.TestCase):
    def test_cities(self):
        m = split.manifest()
        self.assertEqual(set(m["train_cities"]) & set(m["sealed_cities"]), set())
        self.assertEqual(set(m["sealed_cities"]), {"pittsburgh", "washington-dc"})
        self.assertEqual(split.partition_for_city("pittsburgh"), "sealed")
        self.assertEqual(split.partition_for_city("miami"), "train")
        with self.assertRaises(ValueError):
            split.partition_for_city("boston")
        with self.assertRaises(PermissionError):
            split.load_sealed(Path("."), "pittsburgh", unseal=False)

    def test_end_to_end_lock_train_seal_export(self):
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            ex = d / "examples"
            synthetic.main(["--out", str(ex), "--bends-per-city", "40", "--passes-per-bend", "3", "--order-only"])
            lock = d / "lock.json"
            split.main(["lock", "--examples", str(ex), "--lock-path", str(lock)])
            with self.assertRaises(SystemExit):
                split.main(["lock", "--examples", str(ex), "--lock-path", str(lock)])  # locked once
            train.run(ex, d / "run", lock, quick=True)
            seal = d / "seal.jsonl"
            report = evaluate.run(ex, d / "run", d / "sealed", lock, seal)
            self.assertIn("pittsburgh", report["cities"])
            self.assertFalse(report["seal_reused"])
            self.assertTrue((d / "sealed" / "results.md").read_text().startswith("# BendAhead sealed evaluation"))
            # The same frozen run may be re-scored; a different one may not.
            evaluate.run(ex, d / "run", d / "sealed2", lock, seal)
            frozen = json.loads((d / "run" / "frozen.json").read_text())
            frozen["fixed_rule"]["name"] = "deflection"
            (d / "run" / "frozen.json").write_text(json.dumps(frozen, indent=2, sort_keys=True) + "\n")
            with self.assertRaises(SystemExit):
                evaluate.run(ex, d / "run", d / "sealed3", lock, seal)
            self.assertTrue(evaluate.run(ex, d / "run", d / "sealed3", lock, seal, reuse_seal=True)["seal_reused"])
            # Tampering with the split is caught.
            rows = list(split.read_jsonl(ex / "train" / "austin.jsonl.gz"))
            split.write_jsonl(ex / "train" / "austin.jsonl.gz", rows[1:])
            with self.assertRaises(RuntimeError):
                split.verify_lock(ex, lock)
            split.write_jsonl(ex / "train" / "austin.jsonl.gz", rows)
            # Export: research build only.
            info = export.export(d / "run", d / "ondevice")
            self.assertEqual(info["license_status"], "research-only")
            with self.assertRaises(SystemExit):
                export.export(d / "run", export.REPO / "ios" / "BendAhead")
            with self.assertRaises(SystemExit):
                export.export(d / "run", d / "public", public=True)

    def test_license_is_not_cleared(self):
        self.assertEqual(LICENSE_STATUS, "research-only")


if __name__ == "__main__":
    unittest.main()


try:
    import numpy  # noqa: F401
    HAVE_NUMPY = True
except ImportError:
    HAVE_NUMPY = False


@unittest.skipUnless(HAVE_NUMPY, "numpy paths are checked where numpy is installed (CI)")
class NumpyMatchesPython(unittest.TestCase):
    def test_numpy_trainer_matches_python(self):
        import random

        from bendahead.model import fit_numpy, predict_many
        rng = random.Random(4)
        data = []
        for _ in range(300):
            x = [rng.uniform(-1, 1) for _ in range(7)]
            y = int(x[0] + 0.5 * x[2] > 0.2)
            data.append((x, y, 15.0 + 8 * x[1] if y else None))
        a, b = BendNet(7, 5, seed=2), BendNet(7, 5, seed=2)
        a.fit(data, epochs=3, lr=0.01, l2=1e-3, where_weight=0.5, batch=32, seed=2)
        fit_numpy(b, data, epochs=3, lr=0.01, l2=1e-3, where_weight=0.5, batch=32, seed=2)
        for u, v in zip(a._flat(), b._flat()):
            self.assertAlmostEqual(u, v, places=9)
        p, o = predict_many(b, [d[0] for d in data[:20]])
        for i in range(20):
            self.assertAlmostEqual(p[i], b.predict(data[i][0])[0], places=12)
            self.assertAlmostEqual(o[i], b.predict(data[i][0])[1], places=9)

    def test_numpy_bootstrap_matches_python(self):
        import random

        from bendahead import metrics
        rng = random.Random(9)
        ta = {f"k{i}": (rng.random(), rng.randrange(4), 4) for i in range(60)}
        tb = {k: (rng.random(), v[1], v[2]) for k, v in ta.items()}
        fast = metrics.bootstrap_catch_diff(ta, tb, 0.1, 5, 50)
        real_np = metrics._np
        metrics._np = lambda: None
        try:
            slow = metrics.bootstrap_catch_diff(ta, tb, 0.1, 5, 50)
        finally:
            metrics._np = real_np
        self.assertAlmostEqual(fast[0], slow[0], places=12)
        self.assertAlmostEqual(fast[1], slow[1], places=12)


class RoadSequences(unittest.TestCase):
    def _road(self, plan, step=0.5):
        x = y = th = 0.0
        pts, kind = [(0.0, 0.0)], ["pre"]
        for length, k, tag in plan:
            for _ in range(int(length / step)):
                th += k * step
                x += step * math.cos(th)
                y += step * math.sin(th)
                pts.append((x, y))
                kind.append(tag)
        return pts, kind

    def test_end_heading_is_the_circle_tangent(self):
        from bendahead import road_sequences as rs
        r = 20.0
        pts = [(r * math.sin(t / 10), r * (1 - math.cos(t / 10))) for t in range(0, 30, 5)]
        self.assertAlmostEqual(rs._end_heading(pts, True), 0.0, places=9)
        self.assertAlmostEqual(g.wrap_angle(rs._end_heading(pts, False) - 2.5), 0.0, places=9)

    def test_hermite_fill_tracks_a_gentle_gap_better_than_a_chord(self):
        import random

        from bendahead import road_sequences as rs
        rng = random.Random(0)
        err = {"hermite": [], "chord": []}
        spurious = {"hermite": 0, "chord": 0}
        for _ in range(60):
            gap_r = rng.choice((1, -1)) * rng.uniform(183, 2000)
            plan = [(150, 0, "pre"), (60, 1 / rng.uniform(20, 80), "A"), (rng.uniform(20, 300), 1 / gap_r, "gap"),
                    (60, rng.choice((1, -1)) / rng.uniform(20, 80), "B"), (120, 0, "post")]
            pts, kind = self._road(plan)
            part = lambda tag: [p for p, k in zip(pts, kind) if k == tag][::10]  # noqa: E731
            A, B, post = part("A"), part("B"), part("post")
            truth = [p for p, k in zip(pts, kind) if k in ("A", "gap", "B", "post")][::10]
            fills = {"hermite": A + rs.hermite_fill(A[-1], rs._end_heading(A, False), B[0], rs._end_heading(B, True)) + B + post,
                     "chord": A + B + post}
            ref = None
            for name, poly in [("truth", truth)] + list(fills.items()):
                rp, _ = g.resample(poly, 1.0)
                k = g.signed_curvature(rp)
                bends = g.detect_bends(k)
                jb = min(range(len(rp)), key=lambda i: math.dist(rp[i], B[0]))
                hit = [b for b in bends if b.start - 20 <= jb <= b.end]
                if not hit:
                    continue
                prof = g.profile(k, hit[0].start, hit[0].sign)
                if name == "truth":
                    ref, n_ref = prof, len(bends)
                elif ref is not None:
                    err[name].append(sum(abs(a - b) for a, b in zip(ref, prof)) / len(prof))
                    spurious[name] += len(bends) > n_ref
        med = {k: sorted(v)[len(v) // 2] for k, v in err.items()}
        self.assertLess(med["hermite"], 0.05)
        self.assertLess(med["hermite"], med["chord"])
        self.assertEqual(spurious["hermite"], 0)

    def test_stitches_a_chain_and_keeps_only_warnable_curves(self):
        import sqlite3

        from bendahead import road_sequences as rs
        lat0, lon0 = 36.0, -94.0
        m_per_deg_lat = math.radians(1) * rs.EARTH_M
        m_per_deg_lon = m_per_deg_lat * math.cos(math.radians(lat0))
        pts, kind = self._road([(100, 0, "s"), (50, 1 / 40, "A"), (120, 0, "gap"), (50, -1 / 30, "B"), (100, 0, "s")])
        ll = lambda p: [lon0 + p[0] / m_per_deg_lon, lat0 + p[1] / m_per_deg_lat]  # noqa: E731
        A = [ll(p) for p, k in zip(pts, kind) if k == "A"][::10]
        B = [ll(p) for p, k in zip(pts, kind) if k == "B"][::10]
        with tempfile.TemporaryDirectory() as d:
            db = Path(d) / "c.sqlite"
            con = sqlite3.connect(db)
            con.execute("CREATE TABLE curves (id TEXT, county TEXT, road_name TEXT, surface TEXT, radius_ft REAL, deflection_deg REAL,"
                        " rd_class TEXT, rd_design TEXT, closed_loop INTEGER, quality_flags TEXT, coordinates_json TEXT)")
            con.execute("INSERT INTO curves VALUES ('007-3-10','Benton','Main St','paved',131,70,'','',0,'',?)", (json.dumps(A),))
            con.execute("INSERT INTO curves VALUES ('007-3-11','Benton','Main St','paved',98,95,'','',0,'',?)", (json.dumps(B),))
            con.execute("INSERT INTO curves VALUES ('007-3-12','Benton','Main St','paved',40,30,'','',0,'',?)", (json.dumps(B[-2:]),))
            con.commit()
            out = Path(d) / "s.jsonl.gz"
            summary = rs.export(rs.read_sqlite(db), out)
            rows = list(split.read_jsonl(out))
        self.assertEqual(summary["curves"], 2)  # radius 40 ft is not warnable (canWarn), so no sequence of its own
        fwd_b = next(r for r in rows if r["curve_id"] == "007-3-11" and r["direction"] == "forward")
        self.assertGreater(fwd_b["filled_m"], 60)               # the 120 m gap before B, filled
        self.assertAlmostEqual(fwd_b["known_before_m"], 80, delta=1)
        self.assertIsNotNone(fwd_b["bend"])
        self.assertAlmostEqual(fwd_b["bend"]["min_radius_m"], 30, delta=4)
        rev_a = next(r for r in rows if r["curve_id"] == "007-3-10" and r["direction"] == "reverse")
        self.assertAlmostEqual(rev_a["known_before_m"], 80, delta=1)  # driving back, B and the gap come first
