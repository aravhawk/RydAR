"""python3 -m unittest discover -s tools/validation-lab/tests

Reruns the synthetic website demo through both pinned engine builds and checks the committed export. The builds
come from tools/validation-lab/build_arm.sh (LAB_WORK, default ../.lab-work); without them the test is skipped.
"""
import os, subprocess, sys, unittest

LAB = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(os.path.dirname(LAB))
WORK = os.environ.get("LAB_WORK", os.path.join(os.path.dirname(ROOT), ".lab-work"))
BINS = {a: os.path.join(WORK, f"build-{a}", "release", "lab-harness") for a in ("ref", "cand")}


@unittest.skipUnless(all(os.access(b, os.X_OK) for b in BINS.values()), f"engine builds not under {WORK}")
class Demo(unittest.TestCase):
    def test_committed_demo_matches_a_fresh_two_build_run(self):
        r = subprocess.run([sys.executable, os.path.join(LAB, "synth_demo.py"), "--check", "--ref", BINS["ref"], "--cand", BINS["cand"]],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
