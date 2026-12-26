"""Run in both PR CI and the AV2 plan job before it publishes stage outputs."""

import json
import unittest
from pathlib import Path

TRIGGER = Path(__file__).resolve().parents[1] / "bendahead/ci/trigger.json"


class AV2TriggerTests(unittest.TestCase):
    def test_committed_trigger_is_inert(self):
        trigger = json.loads(TRIGGER.read_text(encoding="utf-8"))
        self.assertIsInstance(trigger, dict)
        self.assertEqual(trigger.get("stage"), "none", "AV2 pushes must keep the holdout sealed")
        # Run IDs are copied into GITHUB_OUTPUT and could introduce extra output lines.
        self.assertNotIn("extract_run", trigger)
        self.assertNotIn("train_run", trigger)
