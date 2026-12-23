"""Batch orchestrator tests: python3 -m unittest discover -s tools/validation-lab/tests

The native tests run the real pinned harness binaries (build_arm.sh; LAB_BATCH_BIN_DIR, default ../.lab-work/batch-build)
on invented geometry. Without the binaries they are skipped and say so.
"""
import json, os, shutil, signal, subprocess, sys, tempfile, time, unittest

LAB = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(os.path.dirname(LAB))
sys.path.insert(0, LAB)
import batch  # noqa: E402
from batch import jload  # noqa: E402

BIN_DIR = os.environ.get("LAB_BATCH_BIN_DIR", os.path.join(os.path.dirname(ROOT), ".lab-work", "batch-build"))
BINS = {a: os.path.join(BIN_DIR, f"build-{a}", "release", "lab-harness") for a in ("ref", "cand")}
NATIVE = all(os.access(b, os.X_OK) for b in BINS.values())
GEOMETRIES, SHARD = 6, 100


def wtext(path, text):
    with open(path, "w") as f:
        f.write(text)


def rtext(path):
    with open(path) as f:
        return f.read()     # 600 episodes in 6 shards; the full design per geometry (2 x 5 x 10)


class Pure(unittest.TestCase):
    def test_ordinals_cover_the_design_once(self):
        seen = {batch.decode(o)[1:] for o in range(batch.PER_GEOMETRY)}
        self.assertEqual(len(seen), 100)
        self.assertEqual(batch.decode(250), (2, "reverse", 12.0, "clean"))

    def test_episode_is_independent_of_shard_and_order(self):
        g = batch.synthetic_geometry(1, 3)
        a = batch.episode(1, 345, g)
        batch.episode(1, 300, g)
        self.assertEqual(a, batch.episode(1, 345, g))
        self.assertNotEqual(a[0], batch.episode(2, 345, batch.synthetic_geometry(2, 3))[0])

    def test_geometries_are_distinct(self):
        keys = {(round(g["radius_ft"]), round(g["deflection_deg"]), g["turn"], g["anchor"]) for g in (batch.synthetic_geometry(1, i) for i in range(10000))}
        self.assertEqual(len(keys), 10000)

    def test_receipt_seal_detects_any_edit(self):
        r = batch.sealed_receipt({"a": 1, "b": [1, 2]})
        self.assertTrue(batch.check_receipt(r))
        r["b"][0] = 9
        self.assertFalse(batch.check_receipt(r))

    def test_capacity_fails_closed_below_floor_and_picks_extras_deterministically(self):
        d = tempfile.mkdtemp()
        inv = os.path.join(d, "inv.jsonl")
        def write(extra):
            with open(inv, "w") as f:
                for i in range(41):
                    f.write(json.dumps({"stratum": "DC", "key": f"p{i}", "eligible": True, "prior": True}) + "\n")
                for i in range(extra):
                    f.write(json.dumps({"stratum": "DC", "key": f"x{i}", "eligible": True, "prior": False}) + "\n")
                f.write(json.dumps({"stratum": "DC", "key": "bad", "eligible": False, "prior": False}) + "\n")
        write(5)
        self.assertEqual(batch.main(["capacity", inv, "--floor", "50"]), 1)          # 41 + 5 < 50: fail, no lowering
        write(12)
        out = os.path.join(d, "sel.json")
        self.assertEqual(batch.main(["capacity", inv, "--floor", "50", "--out", out]), 0)
        first = jload(out)["DC"]
        self.assertEqual((first["prior"], first["extra_taken"], first["selected"]), (41, 9, 50))
        batch.main(["capacity", inv, "--floor", "50", "--out", out])
        self.assertEqual(jload(out)["DC"]["extra_keys"], first["extra_keys"])
        self.assertNotIn("bad", first["extra_keys"])
        shutil.rmtree(d)


@unittest.skipUnless(NATIVE, f"native harness binaries not under {BIN_DIR}")
class Native(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp(prefix="rydar-batch-test-")
        cls.ref_run = cls.plan("ref-run")
        t0 = time.time()
        cls.rc = batch.main(["run", cls.ref_run, "--workers", "1"])
        cls.wall_1 = time.time() - t0
        _, cls.ref_out, cls.ref_problems = batch.collect(cls.ref_run)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    @classmethod
    def plan(cls, name):
        run = os.path.join(cls.tmp, name)
        batch.main(["plan", run, "--ref", BINS["ref"], "--cand", BINS["cand"], "--geometries", str(GEOMETRIES),
                    "--shard-size", str(SHARD)])
        return run

    def summary(self, out):
        return {k: out[k] for k in ("planned", "completed", "parity", "integrity", "engine_behaviour_ref_arm", "receipts_chain_sha256")}

    def test_1_native_smoke(self):
        o = self.ref_out
        self.assertEqual(self.rc, 0)
        self.assertEqual(self.ref_problems, 0)
        self.assertTrue(o["complete"])
        self.assertEqual(o["completed"]["episodes"], GEOMETRIES * 100)
        self.assertEqual(o["parity"], {"identical": GEOMETRIES * 100, "mismatch": 0})
        self.assertGreater(o["engine_behaviour_ref_arm"]["cues"], 0, "the real engine produced cues")
        self.assertEqual(batch.main(["verify", self.ref_run]), 0)
        print(f"\n[batch smoke] {GEOMETRIES * 100} episodes x 2 arms, 1 worker: {self.wall_1:.1f} s wall, "
              f"{2 * GEOMETRIES * 100 / self.wall_1:.1f} engine episodes/s, peak RSS {o['throughput']['peak_rss_mb_max']} MB, "
              f"{o['engine_behaviour_ref_arm']['fixes']} fixes/arm", file=sys.stderr)

    def test_2_multiworker_is_byte_identical(self):
        run = self.plan("multi")
        t0 = time.time()
        self.assertEqual(batch.main(["run", run, "--workers", "3"]), 0)
        wall = time.time() - t0
        _, out, problems = batch.collect(run)
        self.assertEqual(problems, 0)
        a, b = self.summary(out), self.summary(self.ref_out)
        a.pop("receipts_chain_sha256"); b.pop("receipts_chain_sha256")   # receipts carry timings, outputs do not
        self.assertEqual(a, b)
        for k in range(GEOMETRIES):
            r1 = jload(batch.receipt_path(run, k))
            r2 = jload(batch.receipt_path(self.ref_run, k))
            for key in ("episodes_sha256", "compare", "aggregate", "samples"):
                self.assertEqual(r1[key], r2[key], key)
        self.assertEqual(out["samples_bottom_k"], self.ref_out["samples_bottom_k"])
        print(f"\n[batch 3 workers] {wall:.1f} s wall vs {self.wall_1:.1f} s for 1 worker", file=sys.stderr)

    def test_3_killed_run_resumes_to_the_same_result(self):
        run = self.plan("killed")
        p = subprocess.Popen([sys.executable, os.path.join(LAB, "batch.py"), "run", run, "--workers", "2"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        rec = os.path.join(run, "receipts")
        while not any(f.endswith(".json") for f in os.listdir(rec)):
            time.sleep(0.05)
        os.killpg(p.pid, signal.SIGKILL)
        p.wait()
        done_before = len([f for f in os.listdir(rec) if f.endswith(".json")])
        self.assertLess(done_before, GEOMETRIES, "interrupted before finishing")
        wtext(os.path.join(rec, f"shard-{GEOMETRIES - 1:06d}.json.tmp-999"), '{"half":')   # torn write
        self.assertEqual(batch.main(["verify", run]), 1)
        self.assertEqual(batch.main(["run", run, "--workers", "2"]), 0)
        _, out, problems = batch.collect(run)
        self.assertEqual(problems, 0)
        self.assertEqual(out["engine_behaviour_ref_arm"], self.ref_out["engine_behaviour_ref_arm"])
        self.assertEqual(out["parity"], self.ref_out["parity"])
        self.assertFalse([f for f in os.listdir(rec) if ".tmp-" in f])

    def test_4_preexisting_corruption_is_rejected(self):
        run = os.path.join(self.tmp, "corrupt")
        shutil.copytree(self.ref_run, run)
        p = batch.receipt_path(run, 2)
        r = jload(p)
        r["aggregate"]["cues"] += 1                      # an edit after sealing
        wtext(p, json.dumps(r))
        self.assertEqual(batch.main(["verify", run]), 1)
        with self.assertRaises(SystemExit) as e:
            batch.main(["run", run])
        self.assertIn("corrupt receipt", str(e.exception))
        self.assertEqual(batch.main(["run", run, "--quarantine-corrupt", "--workers", "2"]), 0)
        self.assertEqual(batch.main(["verify", run]), 0)
        self.assertTrue(os.listdir(os.path.join(run, "receipts", "quarantine")))

    def test_5_missing_extra_duplicate_records_never_seal(self):
        run = self.plan("mutated")
        cfg = batch.load_config(run)

        def drop(sd):
            lines = rtext(os.path.join(sd, "cand.jsonl")).splitlines(True)
            wtext(os.path.join(sd, "cand.jsonl"), "".join(lines[1:] + [lines[3]] + [lines[4].replace('"id":"e', '"id":"x')]))
        self.assertFalse(batch.process_shard(run, cfg, 0, mutate=drop))
        st, r = batch.shard_state(run, cfg, 0)
        self.assertEqual(st, "failed")
        self.assertEqual(r["compare"]["cand"], {"missing": 1, "extra": 1, "duplicate": 1, "malformed": 0})
        self.assertEqual(batch.main(["verify", run]), 1)
        self.assertEqual(batch.main(["run", run, "--limit-shards", "1"]), 0)     # a failed shard is recomputed
        self.assertEqual(batch.shard_state(run, cfg, 0)[0], "sealed")

    def test_6_frozen_config_and_inputs(self):
        run = os.path.join(self.tmp, "frozen")
        shutil.copytree(self.ref_run, run)
        cfg = jload(os.path.join(run, "config.json"))
        cfg["seed"] = 2
        wtext(os.path.join(run, "config.json"), json.dumps(cfg))
        with self.assertRaises(SystemExit) as e:
            batch.main(["run", run])
        self.assertIn("frozen sha256", str(e.exception))
        with self.assertRaises(SystemExit):
            batch.main(["plan", self.ref_run, "--ref", BINS["ref"], "--cand", BINS["cand"]])

    def test_7_public_aggregate_has_no_coordinates_or_record_ids(self):
        out = os.path.join(self.tmp, "aggregate.json")
        batch.main(["report", self.ref_run, "--out", out])
        text = rtext(out)
        self.assertNotRegex(text, r'"e\d{9}"|SYN-\d|"(lat|lon|anchor|key|rank)"|-40\.\d{3}|-130\.\d{3}')
        self.assertIn("not measured", text)
        self.assertLess(len(text), 200_000)

    def test_8_real_curve_source_never_samples_traces(self):
        # curves-sqlite over the invented store: the code path for real curves, with no real data
        cand = os.path.join(self.tmp, "candidates.txt")
        wtext(cand, "SYN-00000\nSYN-00001\n")
        store = os.path.join(self.ref_run, "private", "synthetic-curves.sqlite")
        run = os.path.join(self.tmp, "curves-sqlite")
        batch.main(["plan", run, "--ref", BINS["ref"], "--cand", BINS["cand"], "--geometries", "1", "--shard-size", "100",
                    "--source", "curves-sqlite", "--store-sqlite", store, "--candidates", cand, "--cand-commit", "c98592e"])
        cfg = batch.load_config(run)
        self.assertFalse(cfg["public_samples"])
        self.assertEqual(cfg["arms"]["cand"]["source_commit"], "c98592e")
        self.assertEqual(batch.main(["run", run, "--workers", "1"]), 0)
        self.assertEqual(batch.shard_state(run, cfg, 0)[1]["samples"], [])
        _, out, problems = batch.collect(run)
        self.assertEqual(problems, 0)
        self.assertNotIn("samples_bottom_k", out)
        self.assertGreater(out["engine_behaviour_ref_arm"]["cues"], 0)
        with self.assertRaises(SystemExit):
            batch.main(["plan", os.path.join(self.tmp, "x"), "--ref", BINS["ref"], "--cand", BINS["cand"], "--source",
                        "curves-sqlite", "--store-sqlite", store, "--candidates", cand, "--public-samples"])


if __name__ == "__main__":
    unittest.main()
