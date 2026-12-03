---
name: "godot-import-check"
description: "Use when checking a Godot 4 project's import settings for mistakes that cost memory, download size or quality: textures too big for mobile and web GPUs, music that doesn't loop, long uncompressed WAV files, and pixel art blurred by the Linear filter. Includes a checker script that reads the .import files without Godot."
---

# Godot import check

Import settings live in the `.import` file beside each asset, so a wrong one never shows up in a code review and only shows up in the game: blurry sprites, music that stops after one play, a web build that won't load a texture. This skill checks them. Checked on Godot 4.7.2.

## Run the checker

```bash
python3 scripts/check_imports.py path/to/project
```

It reads the `.import` files and the image and WAV headers; it doesn't need Godot. It skips `addons/`, hidden folders such as `.godot/` and folders with a `.gdignore`, and exits 1 when it finds something. Assets that haven't been imported yet only get the size checks: run `godot --headless --import --path path/to/project` first.

| Rule | Finds | Fix |
|---|---|---|
| `big-texture` | A PNG or JPEG over 4096 px on a side, with no size limit | Set `process/size_limit` in the Import dock, shrink the source, or split it. Desktop GPUs take 16384, but some phones and browsers stop at 4096. |
| `music-no-loop` | An Ogg, MP3 or WAV under a path that says music, bgm, theme, ambience or loop, imported without looping | Turn on **Loop** in the Import dock (`loop=true`; for WAV, a `loop_mode` other than Detect or Disabled), then **Reimport**. Fine to keep if the track should play once. |
| `long-wav` | A WAV over 10 seconds | Ogg Vorbis for music and ambience; keep WAV for short effects, where it costs no decoding. |
| `pixel-art-filter` | Ten or more images of 128 px or less in a 2D project whose default texture filter is Linear | If it's pixel art, Project Settings → Rendering → Textures → Canvas Textures → Default Texture Filter → Nearest. |

Each finding is a candidate: read it before changing anything. A splash screen can be big on a desktop-only game, and small icons in a high-resolution UI aren't pixel art.

## Change import settings safely

- Change them in the Import dock and press **Reimport**, or edit the `[params]` section of the `.import` file and run `godot --headless --import --path project`. Never edit the files under `.godot/imported/`; they're regenerated.
- To change many files at once, select them in the FileSystem dock; the Import dock edits them together. For defaults on future imports, use **Preset → Set as Default**.
- Commit the `.import` files: they're part of the project. `.godot/` is not.
- After changing texture settings, check the result with `godot-visual-test`. After changing compression or size limits, measure with `godot-performance`.
