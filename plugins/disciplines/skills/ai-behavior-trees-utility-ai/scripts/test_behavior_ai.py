#!/usr/bin/env python3
"""Runs test_behavior_ai.gd in an empty project with a headless Godot. Run: python3 test_behavior_ai.py"""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

GODOT = os.environ.get("GODOT", "godot")
TEST = str(Path(__file__).resolve().parent / "test_behavior_ai.gd")


class BehaviorAITest(unittest.TestCase):
    def test_gdscript_suite(self):
        with tempfile.TemporaryDirectory() as project:
            Path(project, "project.godot").write_text("config_version=5\n")
            run = subprocess.run([GODOT, "--headless", "--path", project, "--script", TEST],
                                 capture_output=True, text=True, timeout=120)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertIn("Results: 0 failed", run.stdout)


if __name__ == "__main__":
    unittest.main()
