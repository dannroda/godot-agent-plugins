#!/usr/bin/env python3
"""Flags Godot 4 import settings that cost memory, size or quality by mistake.

    python3 check_imports.py PROJECT_DIR

Reads the project's .import files and asset headers; doesn't need Godot.
Skips addons/, hidden folders (.godot/) and folders with a .gdignore. Prints
FILE: RULE: message and exits 1 when it finds something.
"""
import configparser
import re
import struct
import sys
import wave
from pathlib import Path

MUSIC_WORDS = re.compile(r"(^|[/_\-. ])(music|bgm|soundtrack|ost|theme|ambien(t|ce)|loop)s?([/_\-. ]|$)", re.I)
MAX_TEXTURE = 4096       # over this, some mobile and web GPUs can't load the texture
LONG_WAV_SECONDS = 10.0  # WAV is uncompressed: ~10 MB a minute at 44.1 kHz stereo 16-bit
PIXEL_ART_SIDE = 128     # a project of mostly small sprites is probably pixel art
PIXEL_ART_MIN_COUNT = 10


def files_of(project):
    ignored = {p.parent for p in project.rglob(".gdignore")}
    for file in sorted(project.rglob("*")):
        parts = set(file.relative_to(project).parts)
        hidden = any(part.startswith(".") for part in file.relative_to(project).parent.parts)  # Godot skips these too
        if file.is_file() and not hidden and "addons" not in parts and not any(d in file.parents for d in ignored):
            yield file


def read_import(path):
    if not path.is_file():
        return {}  # not imported yet
    config = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        config.read_string(path.read_text(encoding="utf-8", errors="replace"))
    except configparser.Error:
        return {}
    return {key: value.strip('"') for key, value in config["params"].items()} if "params" in config else {}


def image_size(path):
    """(width, height) for PNG and JPEG files, else None."""
    with open(path, "rb") as f:
        head = f.read(32)
        if head[:8] == b"\x89PNG\r\n\x1a\n":
            return struct.unpack(">II", head[16:24])
        if head[:2] != b"\xff\xd8":
            return None
        f.seek(2)
        while (marker := f.read(2)) and marker[0] == 0xFF:
            length = struct.unpack(">H", f.read(2))[0]
            if marker[1] in (0xC0, 0xC1, 0xC2):  # start of frame: height, then width
                height, width = struct.unpack(">xHH", f.read(5))
                return width, height
            f.seek(length - 2, 1)
    return None


def wav_seconds(path):
    try:
        with wave.open(str(path)) as w:
            return w.getnframes() / w.getframerate()
    except (wave.Error, EOFError):
        return None  # compressed or unusual WAV: Python can't read the header


def project_filter_is_nearest(project):
    text = (project / "project.godot").read_text(encoding="utf-8", errors="replace")
    return re.search(r"^textures/canvas_textures/default_texture_filter\s*=\s*0\s*$", text, re.M) is not None


def check(project):
    """Returns (res:// path, rule, message) for each finding."""
    found = []
    small_sprites = 0
    is_3d = False
    for file in files_of(project):
        res = "res://" + file.relative_to(project).as_posix()
        ext = file.suffix.lower()
        if ext == ".tscn" and 'type="Camera3D"' in file.read_text(encoding="utf-8", errors="replace"):
            is_3d = True  # small images there are icons and UI, not pixel art
        params = read_import(file.with_name(file.name + ".import")) if ext in (".png", ".jpg", ".jpeg", ".wav", ".ogg", ".mp3") else {}
        if ext in (".png", ".jpg", ".jpeg") and (size := image_size(file)):
            if max(size) > MAX_TEXTURE and params.get("process/size_limit", "0") == "0":
                found.append((res, "big-texture", f"{size[0]}x{size[1]}: some mobile and web GPUs stop at {MAX_TEXTURE}; "
                              "set process/size_limit, shrink it or split it"))
            if max(size) <= PIXEL_ART_SIDE:
                small_sprites += 1
        if ext in (".ogg", ".mp3", ".wav") and MUSIC_WORDS.search(res):
            loops = params.get("loop") == "true" if ext != ".wav" else params.get("edit/loop_mode", "0") not in ("0", "1")
            if params and not loops:
                found.append((res, "music-no-loop", "looks like music but doesn't loop: turn on loop in the Import dock "
                              "(fine if it should play once)"))
        if ext == ".wav" and (seconds := wav_seconds(file)) and seconds > LONG_WAV_SECONDS:
            found.append((res, "long-wav", f"{seconds:.0f} s of uncompressed WAV: Ogg Vorbis for music and ambience, WAV for short effects"))
    if small_sprites >= PIXEL_ART_MIN_COUNT and not is_3d and not project_filter_is_nearest(project):
        found.append(("res://project.godot", "pixel-art-filter",
                      f"{small_sprites} images of {PIXEL_ART_SIDE} px or less, but the default texture filter is Linear: "
                      "if this is pixel art, set rendering/textures/canvas_textures/default_texture_filter to Nearest"))
    return found


def main(argv):
    if len(argv) != 1 or not (Path(argv[0]) / "project.godot").is_file():
        print(__doc__.strip())
        return 2
    found = check(Path(argv[0]))
    for res, rule, message in found:
        print(f"{res}: {rule}: {message}")
    print(f"{len(found)} finding(s)", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
