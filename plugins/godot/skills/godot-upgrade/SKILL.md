---
name: "godot-upgrade"
description: "Use when moving a Godot 4 project to a newer 4.x version (4.6 to 4.7, 4.7 to 4.8 and so on): reading each migration page, importing headlessly with the new binary, finding renamed or removed APIs, behavior and default changes that compile but play differently, C# and GDExtension rebuilds, and keeping the upgrade commit apart from the fixes. Lists the 4.6 to 4.7 changes. Not for Godot 3 to 4 (`godot-gdscript` covers porting)."
---

# Upgrading Godot 4.x

A minor 4.x upgrade is mostly safe, and the parts that aren't fall into two kinds: renamed or removed APIs, which the parser finds, and changed behavior or defaults, which compile and then play differently. This skill finds the first kind with tools and the second kind by reading. Checked on Godot 4.7.2.

## Steps

1. **Start clean.** Commit or stash everything, then branch. Note the current version: `config/features` in `project.godot` names it (`PackedStringArray("4.6", …)`).
2. **Read every migration page between the two versions**, one minor step at a time: `https://docs.godotengine.org/en/latest/tutorials/migrating/upgrading_to_godot_4.N.html`. Going from 4.5 to 4.7 means the 4.6 and the 4.7 pages. A version still in beta may have no page yet; then read its release notes and changelog instead. The 4.6 to 4.7 list is in `references/4.7.md`.
3. **Search the project for every listed name** (`grep -rn "tap_back_pos\|UPDATE_WIDTH_IN_PERCENT" --include=*.gd --include=*.cs --include=*.tscn --include=*.tres .`), including behavior changes. Write down which apply.
4. **Import with the new binary, headless:** `godot --headless --import --path .`. Parse errors show here first.
5. **Run the checks with the new binary:** `check_project.py` and `check_scenes.gd` from `godot-strict-checks`, `check_godot_project.py` from `godot-nodes-scenes`, then the project's tests (`godot-gdscript-headless-testing`). Fix what fails.
6. **C# and native code.** Bump the `Godot.NET.Sdk` version in the `.csproj` and rebuild; a change marked "C# binary incompatible" needs that rebuild even if no source changed. Rebuild GDExtensions against the matching godot-cpp (`gdextension-build`), and raise `compatibility_minimum` only if you use the new API.
7. **Check what compiles but changed.** For each behavior or default change that applies, look at it in the game: screenshots before and after with `godot-visual-test` (rendering, UI, line widths), a before and after measurement with `godot-performance`, and a short playtest of physics and input.
8. **Open the editor once** on the branch and let it update the project. Then commit in two steps: first the files the new version rewrote by itself (`project.godot`, re-saved `.tscn`/`.tres`, new `.uid` files), then the code fixes. Reviewing a fix is hard when it's mixed with hundreds of re-saved resources.
9. **Pin the version** where it's installed: CI, export templates, the team's editor. Don't edit scenes in the old editor after this: a newer `.tscn` may lose data when an older version saves it.

## What tools can't find

- **Defaults that changed.** A property that was never set keeps no value in the `.tscn`, so it takes the new default silently. When the project relied on the old one, set it explicitly.
- **Behavior changes.** Physics, rendering and input changes compile. Only reading the page and testing finds them.
- **Editor-only APIs** in `@tool` scripts and plugins: open the editor and watch the Output panel.
- **`addons/`.** Third-party plugins break most often. Check each one's release page for a version that supports the new Godot before upgrading.

## Downgrading

There is no supported way back. If the upgrade fails, discard the branch. Don't open the project in the old editor after the new one has saved it.
