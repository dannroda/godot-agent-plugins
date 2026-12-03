---
name: "godot-project-setup"
description: "Use when starting a Godot 4 project, or when first working in an existing one: for a new project, ask the key choices and create project.godot, Git files, folders, strict warnings and a first scene; for an existing project, take an inventory (version, renderer, Git, warnings, tests, CI, constraints, addons) and ask which checks to run and what to install before changing anything. Routes to the skills that do each part."
---

# Setting up a Godot 4 project

The first hour decides what's cheap later: a renderer that can't export to the web, warnings nobody turned on, no tests, files nobody can merge. This skill sets those up for a new project, and for an existing one finds what's missing and asks. Checked on Godot 4.7.2.

First look for `project.godot` in the folder (and one level down). None means a new project; one means an existing project.

## New project

### 1. Ask, in one message

- **Name**, and the folder.
- **2D or 3D.**
- **Renderer**, with the trade-off: Forward+ (desktop, best 3D), Mobile (phones and modest desktops), Compatibility (web export, old hardware; required for the web). Changing it later is possible but re-tests every shader and material.
- **Platforms**: desktop, web, Android, iOS.
- **Pixel art?** It changes the texture filter and stretch mode.
- **Solo, team, or a jam?** A jam gets the short version: skip CI and constraints unless asked.

### 2. Create the files

`project.godot`, the minimum the editor needs (it fills in the rest when opened):

```ini
config_version=5

[application]

config/name="New Game"
config/features=PackedStringArray("4.7", "Forward Plus")
```

- For Mobile, use `"Mobile"` in `config/features` and add `renderer/rendering_method="mobile"` under `[rendering]`. For Compatibility, `"GL Compatibility"` and `"gl_compatibility"`.
- Pixel art, under `[rendering]`: `textures/canvas_textures/default_texture_filter=0` (Nearest). Under `[display]`: `window/stretch/mode="viewport"` for strict pixel scaling, or `"canvas_items"` for sharp UI text over pixel art; set `window/size/viewport_width` and `viewport_height` to the game's base resolution.
- Raise the warnings from `godot-strict-checks` under `[debug]` now: on an empty project it costs nothing; later it costs a migration.
- Name the physics layers you already know (`[layer_names]`, `2d_physics/layer_1="world"`…), and add the Input Map actions for the core verbs, so code never uses numbers or raw keys.

`.gitignore` and `.gitattributes`, the same as the editor writes:

```gitignore
# Godot 4+ specific ignores
.godot/
/android/
```

```gitattributes
# Normalize EOL for all files that Git considers text files.
* text=auto eol=lf
```

Folders: start small and by feature, not by file type (`godot-architecture` covers the choices): a folder per game system (`player/`, `enemies/`, `ui/`), and `assets/` only for files shared across them. Don't create empty folders for later.

A main scene (`main.tscn` with a root node of the right type), set as `application/run/main_scene`. Then `git init` if the user wants it, `godot --headless --import --path .`, and the first commit.

### 3. Offer the rest

Ask which of these to add now (the default is the first two):

- A test runner with one passing test, and its exit code verified (`godot-gdscript-headless-testing`).
- A CI workflow that imports, runs the checks and the tests (below).
- Project constraints (`godot-constraints`).
- Translation setup, if the game will ship in more than one language (`godot-localization`).
- Export presets for the chosen platforms (`godot-export`).

## Existing project

**Change nothing until the user picks.** First take an inventory; reading is free.

### 1. Inventory

| What | Where to look |
|---|---|
| Godot version and renderer | `config/features` in `project.godot`; `rendering/renderer/rendering_method`. Compare with `godot --version`: opening the project in another version may upgrade its files (`godot-upgrade`) |
| Git | `git status`, `.gitignore` (is `.godot/` ignored?), `.gitattributes`, committed `.godot/` or `.scn`/`.res` files |
| Strict warnings | `[debug]` in `project.godot` (`godot-strict-checks`) |
| Tests | a `test/` or `tests/` folder, the GUT or GdUnit4 addon, a runner script |
| CI | `.github/workflows/`, other CI files |
| Rules for agents | a constraints folder, `AGENTS.md` or another agent instructions file |
| Addons | `addons/` and `[editor_plugins]` in `project.godot`; their versions against the Godot version |
| C# | a `.csproj` (`godot-csharp`) |
| Exports | `export_presets.cfg` |
| Main scene, autoloads, layer names, Input Map | `[application]`, `[autoload]`, `[layer_names]`, `[input]` |

Report it as a short table: what's there, what's missing, and anything risky (a committed `.godot/`, a version mismatch, an addon that doesn't support this Godot).

### 2. Ask what to run and what to install

Offer the choices as a list the user can pick several from, with what each one changes:

- **Run the checks (read-only).** A baseline report, with nothing changed:
  - `check_project.py` (`godot-strict-checks`): scripts that don't compile with the project's warnings;
  - `check_godot_project.py` (`godot-nodes-scenes`): broken paths, uids and leftover sidecar files;
  - `check_scenes.gd` (`godot-strict-checks`): scene connections to methods or signals that don't exist;
  - `find_slop.py` (`godot-deslop`) and `find_implicit_states.py` (`godot-code-review`): candidates for review;
  - `check_imports.py` (`godot-import-check`): import settings that cost memory, size or quality.
- **Strict warnings**, raised gradually (`godot-strict-checks`, "Existing projects").
- **A test runner** and a first test (`godot-gdscript-headless-testing`).
- **A CI workflow** (below).
- **Project constraints** (`godot-constraints`).
- **Git fixes**: `.gitignore` and `.gitattributes`, and removing a committed `.godot/` from the index (`git rm -r --cached .godot`), which rewrites nothing but needs a commit.

Do only what was picked, one commit per item, and report the result of each. If the checks find many problems, report counts per rule and the worst few; don't start fixing them unless asked.

## A CI workflow

For GitHub Actions; pin the same Godot version the project uses:

```yaml
name: CI
on: [push, pull_request]
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Install Godot
        run: |
          curl -sSfL -o godot.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip
          unzip -q godot.zip -d godot-bin
          mv godot-bin/Godot_v4.7.2-stable_linux.x86_64 godot-bin/godot
          echo "$PWD/godot-bin" >> "$GITHUB_PATH"
      - run: godot --headless --import --path .
      - run: python3 tools/check_project.py .
      - name: Tests
        timeout-minutes: 5
        run: godot --headless --path . --script res://tests/test_runner.gd
```

Copy the check scripts into the project (`tools/` here) so CI doesn't depend on where the skills are installed. Copy `check_project.py` together with `compile_scripts.gd`, which it runs from its own folder. Add the other checks the same way once the project passes them; a check that fails on every run gets ignored.
