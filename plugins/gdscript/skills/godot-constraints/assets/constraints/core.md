# Core constraints

Always apply these.

## Scene tree and coupling

1. **Forbidden:** reaching up or across the tree to call behavior (`get_parent().die()`, `$"../Sibling"`, `get_node("../../UI")`).
   - *Instead:* pass references down with typed `@export` properties, signal up, and use `%UniqueName` only inside the same scene.
   - *Why:* those paths break as soon as someone wraps, renames or moves a node in the editor.
2. **Forbidden:** using visual nodes as the gameplay state (`if anim.current_animation == "attack"`, a `Label`'s text as the score, a `Timer` as the cooldown's only record).
   - *Instead:* keep the state in script variables or a Resource, and drive the visuals from it.
   - *Why:* an artist renaming an animation or a designer changing a label changes the rules.
3. **Forbidden:** gameplay state in autoloads (`GameManager.player_hp`), and scenes that only run when an autoload has been set up first.
   - *Instead:* the level or the owning node holds the state and passes it down; autoloads stay stateless services.
   - *Why:* hidden global state causes init-order bugs, and the scene can't be run alone (F6).
4. **Forbidden:** building paths to scenes and assets at runtime (`load("res://levels/" + name + ".tscn")`).
   - *Instead:* a typed `@export` (`PackedScene`, `Texture2D`, `AudioStream`) set in the Inspector, or `preload("uid://…")` for a fixed one. The editor follows uids when a file moves.
   - *Why:* a built path breaks silently when someone moves or renames the file, and the export may leave it out.

## Typing and editor safety

5. **Forbidden:** untyped variables, parameters, returns and arrays.
   - *Instead:* explicit types (`var speed: float`, `Array[Enemy]`, `-> void`); `:=` only when the right side has a known type.
   - *Why:* untyped values move contract mistakes from the parser to a playtest.
6. **Forbidden:** values a designer will tune written as literals in code.
   - *Instead:* `@export`, `@export_range`, `@export_group`, or a Resource with the tuning set.
   - *Why:* every balance change otherwise needs a programmer.
7. **Forbidden:** a required `@export` that, when left empty, fails later during play.
   - *Instead:* in a `@tool` script, report it from `_get_configuration_warnings()` (and call `update_configuration_warnings()` when it changes); otherwise `assert()` it in `_ready()`.
   - *Why:* the warning icon in the Scene dock shows the broken wiring while editing.
8. **Forbidden:** a `@tool` script that changes gameplay state, spawns nodes or runs heavy loops in the editor.
   - *Instead:* return early from runtime code with `if Engine.is_editor_hint(): return`; in the editor, only preview and validate.
   - *Why:* whatever a tool script changes gets saved into the `.tscn` and shows up in the next diff.

## State and lifecycle

9. **Forbidden:** changing a `.tres` Resource at runtime to hold one instance's state (`stats.hp -= 1` on a shared `stats.tres`).
   - *Instead:* `duplicate()` it for that instance, or turn on `resource_local_to_scene`, or copy the values into a state object.
   - *Why:* Godot loads a `.tres` once and shares it, so every enemy loses the hit point.
10. **Forbidden:** connecting by method name strings (`connect("died", Callable(self, "_on_died"))`), and a short-lived listener that stays connected to a long-lived emitter.
    - *Instead:* `died.connect(_on_died)`. When the listener can be freed before the emitter (a node listening to an autoload), disconnect in `_exit_tree()`. Connections between nodes that die together need no cleanup: freeing either side removes them.
    - *Why:* strings escape the parser and renames; a stale listener on an autoload keeps receiving events.
11. **Forbidden:** continuing after an `await` without checking that the nodes involved still exist.
    - *Instead:* after the `await`, `if not is_instance_valid(target) or not is_inside_tree(): return`.
    - *Why:* a scene change or `queue_free()` during the wait makes the rest of the function act on freed objects.
12. **Forbidden:** physics or simulation in `_process()`, and continuous changes not scaled by `delta`.
    - *Instead:* simulation in `_physics_process(delta)`, visuals in `_process(delta)`, and everything continuous multiplied by `delta`.
    - *Why:* otherwise the game runs at a different speed on every machine.

## Git and shared files

13. **Forbidden:** binary scenes and resources (`.scn`, `.res`) for files people author, and committing `.godot/`.
    - *Instead:* `.tscn` and `.tres`; `.godot/` in `.gitignore`; commit each asset with its `.import` and each script with its `.uid`.
    - *Why:* binary files can't be diffed or merged, and `.godot/` is a cache rebuilt on each machine.
14. **Forbidden:** one large `.tscn` holding unrelated systems, level content and big inline sub-resources.
    - *Instead:* separate scenes and external `.tres` files, so people working on different things edit different files.
    - *Why:* two people editing the same `.tscn` get merge conflicts that Git can't resolve safely.
15. **Forbidden:** moving, renaming or deleting project files from the shell or a file manager while references to them exist.
    - *Instead:* the editor's FileSystem dock, which updates references. If a move outside the editor is unavoidable, move the `.uid`/`.import` with the file and fix the paths.
    - *Why:* references break, and the sidecar files are left behind.

## Verification

Commands come from the `gdscript` and `godot` skill plugins; run them from the project root.

- **Scripts compile with the project's strict warnings:** `python3 check_project.py .` (`godot-strict-checks`). Set the warning levels from that skill in `project.godot` first.
- **No broken references or leftover sidecars:** `python3 check_godot_project.py .` (`godot-nodes-scenes`).
- **Scene connections point at real methods and signals:** `godot --headless --path . --script check_scenes.gd` (`godot-strict-checks`).
- **No generated-code noise or hidden state machines:** `python3 find_slop.py .` (`godot-deslop`) and `python3 find_implicit_states.py .` (`godot-code-review`). Review each finding; they're candidates.
- **Editor safety:** open and close the scenes you touched without editing; `git status` shows nothing new.
- **Scenes run alone:** each scene you changed runs with F6.
- **Diff hygiene:** `git diff --cached --stat` shows no `.godot/`, `.scn` or `.res`, and every new asset or script has its `.import` or `.uid` next to it.
