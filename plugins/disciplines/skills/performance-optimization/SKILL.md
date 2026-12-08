---
name: performance-optimization
description: >
  Finds and fixes game frame-rate problems by measurement in Godot: CPU- vs
  GPU-bound, then the biggest fix (draw calls, pooling, per-frame allocations). Use for low FPS, stutter, a
  first-use hitch, or requests to optimize or profile. Not for before/after benchmark harnesses
  (`godot-performance`), build size, physics jitter (`physics-tuning`) or network lag
  (`godot-multiplayer`).
---

# Performance optimization

The loop: **set a budget, measure, find the one bottleneck, fix it, measure again, report the
numbers.** Guesses usually target the wrong system, so nothing changes until a profiler or a
frame-time capture says where the time goes. This skill is the method and the fixes that recur;
Godot's profilers are listed below and in the reference.

## When to use

- The frame rate is low or uneven, or a target (60 FPS desktop, 30 or 60 on mobile) is missed.
- Hitches: first-time effects, loading mid-game, allocation spikes, big fights.
- Choosing what to optimize, setting budgets, or adding a performance check to CI.

**Not this skill:** physics stability (`physics-tuning`), install or download size, network latency (`godot-multiplayer`), shader maths
(`shader-programming`).

## Core workflow

1. **Turn the complaint into a number.** Target FPS gives the budget: 60 FPS is 16.67 ms, 30 is
   33.3 ms, 120 is 8.33 ms. Find a repeatable worst-case scene and save it (a test level, a
   recorded input, a fixed seed).
2. **Uncap before measuring.** VSync and frame caps hide headroom: a 4 ms frame and a 15 ms
   frame both show 60 FPS. Run with `--disable-vsync` (and `--max-fps 0`), then read
   frame time in ms, not FPS.
3. **Profile a release-like build on target hardware.** Editor and debug builds add overhead
   and skip compiler optimization; use a release export, or a debug export when you need the
   profiler attached, and say which.
4. **Split CPU from GPU.** Compare main-thread, render-thread and GPU time. The side closest to
   the frame time is the bottleneck; fixing the other side changes nothing.
5. **Fix the single biggest cost**, preferring doing less work (cache, partition space, run less
   often) over polishing a hot line. Then apply the matching fix below.
6. **Re-measure the same scene on the same machine**, three runs each, and keep or revert on
   the numbers.
7. **Set budgets** per subsystem and per asset so the fix stays fixed, and add the frame-time
   check to CI (pattern 3).
8. **Report** the scene, hardware, build type, before and after (average and p95 or p99 frame
   time), the bottleneck and the fix. Say what was measured headless or in the editor and what
   still needs the user's device.

## Patterns

### 1. Frame budget split

```text
@60 FPS = 16.67 ms. The slower of CPU frame and GPU frame sets the frame rate.
Example sub-budgets: gameplay/scripts ~5 ms · physics ~3 ms · render submit ~4 ms · UI ~2 ms · slack.
Mobile: keep 20-30% headroom so the game survives thermal throttling.
```

### 2. Where Godot reports the split

```text
Godot 4.7     : Debugger > Profiler (script and physics), Visual Profiler (CPU vs GPU render time
                per pass), Monitors (FPS, draw calls, memory, pipeline compilations).
                Performance.get_monitor(TIME_PROCESS) is the worst frame of the last second in
                SECONDS, refreshed once a second; time frames yourself for per-frame spikes.
# Whichever of CPU and GPU time is nearest the frame time is the bottleneck.
```

On phones, profile on a mid-range device: a capped desktop hides the problem.

### 3. Headless CPU frame-time check (Godot)

```gdscript
# tools/frame_stats.gd: CPU frame time of one scene, headless (no GPU work is measured).
# godot --headless --path . --script res://tools/frame_stats.gd -- res://levels/worst.tscn 600 16.6
extends SceneTree

func _initialize() -> void:
    var args := OS.get_cmdline_user_args()
    var scene_path := args[0] if args.size() > 0 else "res://main.tscn"
    var frames := int(args[1]) if args.size() > 1 else 600
    var budget_ms := float(args[2]) if args.size() > 2 else 16.6
    OS.low_processor_usage_mode_sleep_usec = 0          # headless otherwise sleeps ~6.9 ms a frame
    root.add_child(load(scene_path).instantiate())
    for i in 60:                                       # skip loading and first-use spikes
        await process_frame
    var ms := PackedFloat64Array()
    var last := Time.get_ticks_usec()
    for i in frames:
        await process_frame
        var now := Time.get_ticks_usec()
        ms.append((now - last) / 1000.0)               # whole frame: scripts, physics, engine
        last = now
    ms.sort()
    var avg := 0.0
    for v in ms:
        avg += v / ms.size()
    var p95 := ms[int(ms.size() * 0.95)]
    var p99 := ms[int(ms.size() * 0.99)]
    var over := ms.size() - ms.bsearch(budget_ms, false)
    print("FRAME avg=%.2fms p95=%.2fms p99=%.2fms max=%.2fms over_budget=%d/%d"
            % [avg, p95, p99, ms[-1], over, ms.size()])
    quit(1 if p95 > budget_ms else 0)
```

It exits 1 when p95 exceeds the budget, so it can gate CI for script and physics cost. Headless
mode has no renderer, so it says nothing about GPU time or draw calls; for those, ask the user to
run the game with `--disable-vsync --print-fps` or open the Visual Profiler and report the CPU and
GPU ms for the same scene. A shared or busy machine adds noise, so compare runs on one machine.

### 4. Object pooling (stop allocating and freeing in hot loops)

```gdscript
var _pool: Array[Node2D] = []                     # Node3D for 3D; both have `visible`
func acquire() -> Node2D:
    var n: Node2D = _pool.pop_back() if not _pool.is_empty() else bullet_scene.instantiate()
    n.set_process(true); n.visible = true
    return n
func release(n: Node2D) -> void:
    n.set_process(false); n.visible = false       # disable + hide; don't free
    _pool.append(n)
# Pre-warm at load. Also reset velocity, timers and signal connections on release.
```

### 5. Cut draw calls and state changes

```text
- Atlas textures and share materials so sprites and meshes batch.
- Identical meshes: MultiMesh / MultiMeshInstance2D/3D.
- Static geometry: static batching or baking. Bake lighting that does not move.
- Overdraw: fewer large overlapping transparent and particle layers.
- Fill-rate bound: lower render resolution or scale (2x pixel ratio is 4x the pixels).
Measure draw calls and GPU ms before and after; both should drop.
```

### 6. Kill per-frame allocations

```gdscript
# Reuse containers in hot loops instead of building new ones every frame.
var _targets: Array[Node2D] = []

func _physics_process(_delta: float) -> void:
    _targets.clear()                                  # not `var targets := []` each frame
    for body in _area.get_overlapping_bodies():       # _area cached in _ready()
        if body is Enemy:
            _targets.append(body)
# No string building, get_nodes_in_group() or find_children() in _process. Cache references once.
# In C#, also avoid LINQ and boxing in per-frame code: they feed the garbage collector.
```

## Gotchas

- **Measuring with VSync on.** The frame rate sits at the refresh rate until the frame is
  already over budget, so fixes look like they did nothing. Uncap, then read ms.
- **Reading `TIME_PROCESS` every frame in Godot.** It is the worst frame of the last second,
  updated once a second, so per-frame samples repeat one value. Time frames directly.
- **Shader and pipeline compile hitches** the first time an effect, enemy or material appears,
  often gone on the second run because the driver cached it. Godot 4.4+: watch the pipeline
  compilation monitors, load features early and keep hidden instances of spawned effects in the
  scene.
- **Thermal throttling on phones**: 60 FPS for two minutes, then a drop. Ask the user to run a
  15-minute session on the device and report frame time at the start and end; cap the frame rate
  and keep headroom.
- **Fixing the wrong side.** CPU micro-optimizations do nothing for a GPU-bound frame, and the
  reverse.
- **Instantiate and free in hot loops** cost more than reusing nodes. Pool them.
- **Editor numbers reported as results.** The editor distorts timings; quote an exported build.
- **No budgets.** Without per-subsystem ms and asset ceilings, performance regresses quietly.
- **Optimizing a prototype** before it is fun or measured adds complexity that may be thrown away.

## References

- `references/profiling-and-budgets.md`: read when you need a profiler walkthrough,
  the CPU-vs-GPU triage steps, a generic pool with prewarm and overflow policy, batching and
  instancing rules, allocation rules for GDScript and C#, do-less techniques (LOD,
  culling, time-slicing) or starting asset budgets.

## Related skills

- `physics-tuning`: fixed-step cost, sleeping bodies, broadphase layers.
- `godot-performance`: measure a Godot scene before and after each fix, to prove it helped.
- `shader-programming`: per-pixel cost of an effect; `godot-shaders` for Godot shader compiles.
- `godot-export`: building the release build you
  should profile.
- `procedural-gen`, `game-ai`: common CPU hotspots (generation, pathfinding) to defer or slice.

## Version notes

Last verified: 2026-11-30.

- Godot 4.7: `TIME_PROCESS` and `TIME_PHYSICS_PROCESS` are per-second maxima set in
  `main/main.cpp`; headless sleeps `low_processor_usage_mode_sleep_usec` per frame
  (`core/os/os.cpp`); CLI `--disable-vsync`, `--max-fps`, `--print-fps`. Pipeline
  precompilation and its monitors arrived in 4.4, the shader baker in 4.5
  (https://docs.godotengine.org/en/stable/tutorials/performance/pipeline_compilations.html).
  The frame-time script was run on 4.7.2 headless.
- RenderDoc 1.47 (2026-10-31) and Tracy 0.15.0 (2026-11-05): GitHub releases.
