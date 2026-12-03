# Physics and per-frame performance

## Bodies and collisions

1. **Forbidden:** non-uniform or changing scale on physics bodies and collision shapes.
   - *Instead:* keep bodies and `CollisionShape2D`/`3D` nodes at scale 1; resize the `Shape2D`/`Shape3D` resource, and scale only visual children.
   - *Why:* scaled shapes make the solver jitter and tunnel, and the visible hitbox stops matching the real one.
2. **Forbidden:** writing `global_position` or `global_transform` on an active `RigidBody2D`/`3D` during simulation.
   - *Instead:* forces and impulses (`apply_central_impulse()`), and teleports inside `_integrate_forces(state)` through `state.transform`.
   - *Why:* the solver overwrites or fights the write: snapping, missed collisions.
3. **Forbidden:** collision layers and masks as integer literals in code (`collision_mask = 5`).
   - *Instead:* name the layers in Project Settings → Layer Names, set them in the Inspector, and in code use `set_collision_mask_value(LAYER_ENEMY, true)` with named constants.
   - *Why:* a number says nothing, and it points at the wrong layer as soon as layers are reordered.

## Queries and hot paths

4. **Forbidden:** direct space queries (`intersect_ray()`, `intersect_shape()`) outside `_physics_process()`.
   - *Instead:* query in `_physics_process()`, or use `RayCast2D`/`3D` and `ShapeCast2D`/`3D` nodes, which update in the physics step.
   - *Why:* outside the step the space can be locked or out of date.
5. **Forbidden:** tree searches (`find_children()`, walking a large group) or `load()` in `_process()`/`_physics_process()`.
   - *Instead:* cache references in `_ready()`, react to `Area` and tree signals, and load big assets ahead with `ResourceLoader.load_threaded_request()`.
   - *Why:* per-frame searches and disk reads cost more with every node a designer adds.
6. **Forbidden:** off-screen or idle entities processing every frame.
   - *Instead:* `set_process(false)` / `set_physics_process(false)` while idle, or `VisibleOnScreenEnabler2D`/`3D`.
   - *Why:* the cost grows with the level, not with what the player sees.
7. **Forbidden:** identifying what you hit by its name (`body.name == "Player"`).
   - *Instead:* layers and masks to filter, then a type check (`body is Player`) or a component (`area as Hurtbox`).
   - *Why:* Godot renames duplicate instances (`Player2`, `@Player@3`), so name checks fail with more than one.

## Verification

- **Scale:** no physics body or collision shape has a scale other than 1, and the debugger shows no physics warnings.
- **Hot paths:** per-frame functions contain no integer masks, no tree searches and no `load()`.
- **Duplicates:** with several copies of the same entity spawned, collisions and filtering still work.
- **Idle cost:** a performance run (`godot-performance`) with many entities off screen costs about the same as with few.
