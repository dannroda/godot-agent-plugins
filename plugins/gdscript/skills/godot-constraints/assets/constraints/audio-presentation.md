# Audio and presentation

## Audio

1. **Forbidden:** setting category volumes (music, effects, voice) by changing `volume_db` on each player.
   - *Instead:* route each player to a named bus (`bus` property) and change the bus: `AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(&"Music"), value)`.
   - *Why:* per-player volume fights the sound designer's mix and the settings sliders.
2. **Forbidden:** writing a 0–1 slider value straight into a volume in dB, or inventing a dB formula.
   - *Instead:* `set_bus_volume_linear()`, or `linear_to_db()` / `db_to_linear()`.
   - *Why:* dB is logarithmic; a linear mapping is silent for half the slider and jumps at the end.
3. **Forbidden:** playing a sound on a child player and then freeing its parent (`$Hit.play(); queue_free()`).
   - *Instead:* hide and disable the entity, free it on the player's `finished` signal, or play the sound from an owner that outlives it (a pooled audio service).
   - *Why:* freeing the parent frees the player, and the sound cuts off.

## Materials, shaders and animation

4. **Forbidden:** `set_shader_parameter()` on a shared `ShaderMaterial` for one object's effect (hit flash, dissolve, tint).
   - *Instead:* an `instance uniform` in the shader, set with `set_instance_shader_parameter()`.
   - *Why:* changing the shared material changes every object using it; duplicating it per object breaks batching.
5. **Forbidden:** heavy shaders or particle materials compiling the first time they appear during play.
   - *Instead:* show them once during a loading screen or transition (off-screen or behind it) so they compile before play.
   - *Why:* first-use compilation is a visible hitch at the worst moment.
6. **Forbidden:** code in `_process()` writing a property that an `AnimationPlayer` also animates on the same node.
   - *Instead:* put the procedural motion on a parent or child node, or blend both in an `AnimationTree`.
   - *Why:* the two writers fight every frame, and the artist's keys are lost.
7. **Forbidden:** effect tweens not owned by their node (`get_tree().create_tween()` for a node's own animation), and starting a tween on a property that another tween is still animating.
   - *Instead:* `create_tween()` on the node (it's bound to it), keep the reference, and `kill()` the old one before starting a new one on the same property.
   - *Why:* tweens that fight end on the wrong value, and an unbound tween errors when its node is freed.

## Verification

- **Buses:** muting each bus silences every sound of that category; nothing plays on Master by accident.
- **Per-instance effects:** triggering an effect on one instance leaves identical instances unchanged.
- **No cut-off sounds:** destroying an entity plays its sound to the end, and the orphan node count (`godot-debugging`) doesn't grow.
- **Rapid triggers:** triggering the same tween or animation many times quickly gives no errors and no jitter.
- **No first-use hitch:** a performance run (`godot-performance`) shows no spike the first time each effect appears.
