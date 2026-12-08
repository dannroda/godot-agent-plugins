---
name: "godot-debugging"
description: "Use when a Godot 4 game misbehaves and the cause isn't obvious: reproducing a bug headlessly from a terminal, reading errors and stack traces, the game's log files, players' crash reports, leaked and orphan nodes, collision and navigation overlays, breakpoints from the command line, and bisecting a regression. GDScript and scenes; for C++ extensions see `gdextension-debug`, for slowness see `godot-performance`."
---

# Debugging a Godot 4 game

Most time goes to a bug you can't reproduce, or to guessing at one you can. This skill gets a repeatable run first, then narrows it down with the tools the engine already has. Checked on Godot 4.7.2.

## 1. Reproduce it from a terminal

A bug that only happens "sometimes, in the editor" is the hardest kind. Make a run that fails every time and prints why:

- A `SceneTree` script that loads the scene, drives it and prints the state you suspect (`godot-gdscript-headless-testing` has the runner pattern):

```gdscript
extends SceneTree

func _initialize() -> void:
	var level := (load("res://levels/level_3.tscn") as PackedScene).instantiate()
	root.add_child(level)
	for frame in 300:
		await physics_frame
	print("player at ", level.get_node(^"Player").global_position)
	quit()
```

```bash
godot --headless --path . --script res://debug/repro_level_3.gd
```

- Randomness: seed it (`seed(1234)`, or a `RandomNumberGenerator` with a fixed `seed`) so the run is the same each time.
- Timing: `--fixed-fps 60` runs a fixed step per frame whatever the machine speed, so physics and timers repeat.
- Needs a window (rendering, input)? Run without `--headless`, and record the input with the driver in `godot-capture` to replay it.

When the repro fails, turn it into a test before fixing, so the bug can't come back silently.

## 2. Read what the engine already says

- **Errors and warnings print with a location.** `SCRIPT ERROR:` lines carry the `res://` file and line, plus a GDScript backtrace in debug builds. Read the first error, not the last; the rest are often consequences.
- `push_error()` and `push_warning()` don't stop the game. Search the output for `ERROR:` after every run.
- `print_stack()` prints the call stack at that line; `get_stack()` returns it as an array to log. In a release build they're empty unless `debug/settings/gdscript/always_track_call_stacks` is on.
- `print_rich("[color=red]…[/color]")` for output you need to spot in a long log.
- **Log files.** On desktop, Godot writes the output to `user://logs/godot.log` (`debug/file_logging/enable_file_logging.pc` is on by default) and keeps the last five (`max_log_files`). `user://` for a project is under `~/.local/share/godot/app_userdata/<project name>/` on Linux, `%APPDATA%\Godot\app_userdata\<project name>\` on Windows, and `~/Library/Application Support/Godot/app_userdata/<project name>/` on macOS; or a custom folder if `application/config/use_custom_user_dir` is set. Ask players for this file with every bug report.
- **Crashes.** The engine prints a native backtrace and `debug/settings/crash_handler/message` on a crash. A script error is not a crash; a crash in a release build with no script error points at an engine bug or a GDExtension (`gdextension-debug`).

## 3. Look at the running game

- **Remote scene tree.** While the game runs from the editor, the Scene dock's **Remote** tab shows the live tree, and selecting a node shows its current properties in the Inspector. Check here whether a node exists, where it is, and what value a property really has, before adding prints.
- **Overlays:** `--debug-collisions` draws collision shapes and `--debug-navigation` draws navigation meshes (Debug menu in the editor). Most "it walks through the wall" and "it never collides" bugs are visible here: a shape that's offset, disabled, or on the wrong layer.
- **Breakpoints.** `breakpoint` in GDScript stops there when run from the editor. From a terminal, `-b res://player.gd::42,res://enemy.gd::10` sets them for a run connected to the editor's debugger (`--remote-debug tcp://127.0.0.1:6007`). Remove `breakpoint` lines before committing.

## 4. Leaks and orphans

- At exit, `WARNING: N ObjectDB instances were leaked at exit` means objects nobody freed. Run with `--verbose` to list each one (`Leaked instance: Node:…`). The usual cause is `remove_child()` without `queue_free()`.
- During the game, `Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)` counts nodes outside the tree; if it keeps growing, `Node.print_orphan_nodes()` lists them. Watch the Monitors tab of the debugger for the same number over time.
- A `RefCounted` that never frees usually has a reference cycle; break it with `weakref()` (`godot-architecture`).

## 5. Narrow it down

- **Halve the scene.** Disable half the nodes or systems (`process_mode = PROCESS_MODE_DISABLED`), check whether the bug stays, and repeat on the half that has it.
- **Bisect a regression.** If it worked in an older commit, `git bisect` with the headless repro as the test: `git bisect run godot --headless --path . --script res://debug/repro.gd`, where the script calls `quit(1)` when the bug shows. Re-import between commits if assets changed (`godot --headless --import --path .`).
- **Check the assumption, not the symptom.** Print the value that the failing line depends on, one step before it fails: the collision layer, the node path, the signal connection (`is_connected()`), the `process_mode`, whether the game is paused.

## Common causes worth checking first

| Symptom | Check |
|---|---|
| A signal handler never runs | Connected to the right instance? A connection in the `.tscn` to a renamed method (`check_scenes.gd` in `godot-strict-checks`)? Emitted before the listener connected? |
| `null` on an `@onready` var | The node path changed, or the script runs on a different scene than the one edited |
| Works in the editor, not in the export | Files loaded by a built path that the export doesn't include, a missing resource filter, or `res://` written at runtime (read-only in exports) |
| Works once, fails on the second run of a level | State in an autoload or a static var not reset, or a `.tres` modified at runtime (`godot-data-driven`) |
| Stops when the game is paused or at a scene change | `process_mode`, timers created with `create_timer(t)` that keep running, or `await` on a freed node (`godot-communication`) |
