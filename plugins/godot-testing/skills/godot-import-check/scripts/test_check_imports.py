#!/usr/bin/env python3
"""Tests for check_imports.py. Run: python3 test_check_imports.py"""

import os
import shutil
import struct
import sys
import tempfile
import unittest
import wave
import zlib
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_imports  # noqa: E402


def png(path, width, height):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\x00" + b"\x00\x00\x00\xff" * width for _ in range(height))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def wav(path, seconds):
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(8000)
        w.writeframes(b"\x00\x00" * int(8000 * seconds))


def imported(path, params):
    path.with_name(path.name + ".import").write_text("[remap]\n\nimporter=\"x\"\n\n[params]\n\n" + params)


class CheckImportsTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root)
        (self.root / "project.godot").write_text("config_version=5\n")
        (self.root / "music").mkdir()

    def rules(self):
        return sorted(rule for _, rule, _ in check_imports.check(self.root))

    def test_reports_each_rule(self):
        png(self.root / "sky.png", 8192, 16)
        for i in range(10):
            png(self.root / f"tile{i}.png", 16, 16)
        (self.root / "music" / "theme.ogg").write_bytes(b"OggS")
        imported(self.root / "music" / "theme.ogg", "loop=false\n")
        wav(self.root / "rain.wav", 12)
        imported(self.root / "rain.wav", "edit/loop_mode=2\n")
        self.assertEqual(self.rules(), ["big-texture", "long-wav", "music-no-loop", "pixel-art-filter"])

    def test_settings_that_fix_them_pass(self):
        png(self.root / "sky.png", 8192, 16)
        imported(self.root / "sky.png", "process/size_limit=4096\n")
        for i in range(10):
            png(self.root / f"tile{i}.png", 16, 16)
        (self.root / "project.godot").write_text(
            "config_version=5\n\n[rendering]\n\ntextures/canvas_textures/default_texture_filter=0\n")
        (self.root / "music" / "theme.ogg").write_bytes(b"OggS")
        imported(self.root / "music" / "theme.ogg", "loop=true\n")
        wav(self.root / "hit.wav", 0.3)
        self.assertEqual(self.rules(), [])

    def test_3d_projects_have_no_pixel_art_hint(self):
        for i in range(10):
            png(self.root / f"icon{i}.png", 16, 16)
        (self.root / "main.tscn").write_text('[gd_scene format=3]\n\n[node name="Cam" type="Camera3D"]\n')
        self.assertEqual(self.rules(), [])

    def test_skips_addons_hidden_and_gdignored_folders(self):
        for folder in ("addons/x", ".cache", "export"):
            (self.root / folder).mkdir(parents=True)
            png(self.root / folder / "huge.png", 8192, 8)
        (self.root / "export" / ".gdignore").write_text("")
        self.assertEqual(self.rules(), [])
        self.assertEqual(check_imports.main([str(self.root)]), 0)


if __name__ == "__main__":
    unittest.main()
