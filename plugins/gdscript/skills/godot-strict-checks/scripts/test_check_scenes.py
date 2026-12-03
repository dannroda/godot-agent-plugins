#!/usr/bin/env python3
"""Tests for check_scenes.gd against a real headless Godot. Run: python3 test_check_scenes.py"""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

GODOT = os.environ.get("GODOT", "godot")
CHECK = str(Path(__file__).resolve().parent / "check_scenes.gd")

FILES = {
    "project.godot": "config_version=5\n",
    "base.gd": "class_name Base extends Node2D\nsignal hit\nfunc on_base() -> void:\n\tpass\n",
    "player.gd": "extends Base\nfunc _on_timer_timeout() -> void:\n\tpass\n",
    "child.tscn": '[gd_scene format=3]\n\n[node name="Child" type="Area2D"]\n',
    "main.tscn": """[gd_scene format=3]

[ext_resource type="Script" path="res://player.gd" id="1"]
[ext_resource type="PackedScene" path="res://child.tscn" id="2"]

[node name="Main" type="Node2D"]
script = ExtResource("1")

[node name="Timer" type="Timer" parent="."]

[node name="Child" parent="." instance=ExtResource("2")]

[connection signal="timeout" from="Timer" to="." method="_on_timer_timeout"]
[connection signal="timeout" from="Timer" to="." method="on_base"]
[connection signal="hit" from="." to="Timer" method="start"]
[connection signal="body_entered" from="Child" to="." method="queue_free"]
""",
    "ignored/.gdignore": "",
    "ignored/broken.tscn": "not a scene",
    "addons/x/broken.tscn": "not a scene",
}


@unittest.skipUnless(shutil.which(GODOT), "Godot not on PATH")
class CheckScenesTest(unittest.TestCase):
    def run_check(self, extra):
        root = Path(tempfile.mkdtemp())
        self.addCleanup(lambda: shutil.rmtree(root))
        for name, text in {**FILES, **extra}.items():
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).write_text(text)
        subprocess.run([GODOT, "--headless", "--import", "--path", str(root)], capture_output=True, timeout=120)
        result = subprocess.run([GODOT, "--headless", "--path", str(root), "--script", CHECK],
                                capture_output=True, text=True, timeout=120)
        return result.returncode, [line for line in result.stdout.splitlines() if line.startswith("res://")], result.stdout

    def test_clean_project_passes(self):
        self.assertEqual(self.run_check({})[:2], (0, []))

    def test_reports_each_problem(self):
        broken = FILES["main.tscn"] + (
            '[connection signal="timeout" from="Timer" to="." method="_on_timer_timout"]\n'
            '[connection signal="body_entred" from="Child" to="Timer" method="start"]\n')
        code, lines, out = self.run_check({
            "main.tscn": broken,
            "other.tscn": '[gd_scene format=3]\n\n[ext_resource type="Texture2D" path="res://gone.png" id="1"]\n\n'
                          '[node name="S" type="Sprite2D"]\ntexture = ExtResource("1")\n',
        })
        self.assertEqual(code, 1)
        self.assertEqual(sorted(line.split(": ")[1] for line in lines), ["missing-method", "missing-signal"])
        self.assertTrue(any("_on_timer_timout" in line for line in lines))
        self.assertIn("1 scene(s) skipped", out)  # other.tscn: its texture is gone


if __name__ == "__main__":
    unittest.main()
