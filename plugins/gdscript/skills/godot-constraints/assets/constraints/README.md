# Project constraints

Rules for anyone changing this Godot 4 project, people and coding agents alike. They don't prescribe an architecture; each one stops a pattern that breaks quietly and names the built-in Godot or Git alternative.

Read `core.md` before any change. Then read each domain file whose row matches what you're touching:

| Touching | Read | Covers |
|---|---|---|
| Any `.gd`, `.tscn`, `.tres`, or a commit | [core.md](core.md) | Scene coupling, typing, exports and `@tool`, shared Resources, signals and `await`, Git hygiene |
| `Control` nodes, themes, text, `InputMap`, menus, pause, scene changes | [ui-input.md](ui-input.md) | Containers, themes, `mouse_filter`, input routing, focus, deferred tree changes, pausing |
| Audio players and buses, materials and shaders, particles, `AnimationPlayer`, tweens | [audio-presentation.md](audio-presentation.md) | Buses, volume sliders, sounds cut off, per-instance shader values, warmup, animation and tween ownership |
| Physics bodies, shapes, layers, raycasts, per-frame code | [physics-performance.md](physics-performance.md) | Unit scale, moving rigid bodies, named layers, queries in the physics step, hot paths |

## Rules about the rules

1. **Read the matching files before editing**, not after. A finding in review costs a rewrite.
2. **Apply the smallest fix a rule names**, inside the existing structure. A constraint is not a reason for a refactor, a new folder or a new abstraction.
3. **A change isn't done because it runs.** Run the checks under **Verification** in each file you read; most are one command.
4. **To break a rule on purpose**, say why in a comment on that line. To change a rule, edit the file in its own commit with the reason; don't work around it silently.
