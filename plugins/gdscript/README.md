# gdscript

Skills for designing and reviewing Godot 4 GDScript:

- `godot-architecture`: Node vs Resource vs RefCounted, scenes vs scripts, composition, SOLID, folders and naming.
- `godot-communication`: signals, await lifetimes, deferred calls, EventBus, autoloads and services, init order.
- `godot-patterns`: state machines, strategies, components, spawners and pools, builders, commands and undo.
- `godot-data-driven`: custom Resources and their traps, content databases, JSON/CSV with validation, saves, mods, splitting god classes.
- `godot-code-review`: a review checklist for scripts, scenes and shaders. Includes `find_implicit_states.py`, which lists flags and string modes that make a state machine nobody named.
- `godot-deslop`: write the smallest GDScript that works, and clean up generated or bloated code without changing behavior. Includes `find_slop.py`, a checker for noise the parser accepts.
- `godot-constraints`: install written rules in a project (Forbidden, Instead, Why, and a check for each), read by people and agents before changing it: a core file plus UI and input, audio and presentation, and physics and performance.
- `godot-strict-checks`: warning levels that make the parser reject made-up methods and untyped code, `check_project.py`, which compiles every script headlessly with the project's autoloads and warnings, for CI, and `check_scenes.gd`, which finds signal connections in scenes to methods or signals that don't exist.

`godot-deslop` and `godot-code-review` name `godot-strict-checks`, so install it with them. `godot-strict-checks` names `check_godot_project.py` from `godot-nodes-scenes` (the `godot` plugin) for broken paths and uids. The scripts need Python 3; `check_project.py` also needs Godot.

Install: `/plugin install gdscript@godot-agent` after `/plugin marketplace add dannroda/godot-agent-plugins`.
