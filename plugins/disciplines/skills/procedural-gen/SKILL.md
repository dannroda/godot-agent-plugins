---
name: procedural-gen
description: >
  Procedural generation in Godot 4 (GDScript): seeded RNG,
  dungeon layouts, wave function collapse, noise terrain and loot tables. Use for a dungeon
  generator, WFC or Perlin terrain, or seeds that give different maps. Not for roguelike run
  structure (`roguelike`), deckbuilders (`card-game`) or painting tiles (`godot-tilemap`).
---

# Procedural generation

Generate levels, terrain and drops from rules and a seed. The property that matters most is
**determinism**: one seed reproduces one world, so bugs replay and players can share seeds.
This skill owns the algorithms and their validation; genre skills such as `roguelike` and
`survival-crafting` decide what to generate and when.

## When to use

- Map, dungeon, cave, terrain or item-drop generators, in any engine.
- Results that must reproduce from a seed (debugging, daily challenges, shareable worlds).
- Validating generated content: reachable rooms, a safe spawn, a path to the exit, no key behind
  its own lock.

**Not this skill:** run structure, permadeath and meta-progression (`roguelike`), deck and card
pools (`card-game`), drawing tiles (`godot-tilemap`), pathfinding over the
result (`game-ai`), hand-paced levels (`level-design`).

## Core workflow

1. **Own the randomness.** Create one seeded RNG and pass it to every function that makes a
   choice. Global random calls make results depend on call order and on other systems.
2. **Pick the technique for the content.** Continuous terrain: noise. Rooms and corridors: BSP
   or placement plus a spanning tree. Caves: random walk or cellular automata. Tile adjacency
   rules: WFC. Rarities: weighted tables.
3. **Generate into plain data** (a grid of ints, a list of rooms), separate from rendering, so it
   can be tested without the engine.
4. **Validate every result**: flood-fill connectivity from the spawn, spawn safety, a path to the
   exit, key order. Reject and regenerate with a derived seed, or repair.
5. **Tune with the seed fixed** so each parameter change is visible, then sweep many seeds to
   check the distribution and the failure rate.
6. **Run the seed sweep** (Pattern 4) and report its numbers.

## Patterns

### 1. Seeded RNG

```gdscript
func make_rng(seed_val: int) -> RandomNumberGenerator:
    var rng := RandomNumberGenerator.new()
    rng.seed = seed_val              # dedicated instance, never global randi()/seed()
    return rng

func derive_rng(parent: RandomNumberGenerator, salt: String) -> RandomNumberGenerator:
    var sub := RandomNumberGenerator.new()
    sub.seed = hash(str(parent.randi(), ":", salt))
    return sub
```

Save `rng.state` to resume mid-sequence. Never call global `seed()` for generation: it seeds the
one generator every other script's `randi()` also draws from. Derive child RNGs per system
(layout, loot, decoration) so adding a decoration roll does not reshuffle the layout.

### 2. Reproducible seeds across updates

```gdscript
# Store a child seed per system and pin expected outputs in a headless test
# if a refactor must not change shared/daily seeds.
class SeededStream:
    var state: int

    func _init(seed_val: int) -> void:
        state = seed_val & 0xFFFFFFFF

    func next_u32() -> int:
        # 32-bit LCG masked to 0xFFFFFFFF stays non-negative in GDScript's signed 64-bit int.
        state = (state * 1664525 + 1013904223) & 0xFFFFFFFF
        return state

    func below(n: int) -> int:            # 0 <= result < n, without modulo bias
        var limit: int = 0x100000000 - (0x100000000 % n)
        var x := next_u32()
        while x >= limit:
            x = next_u32()
        return x % n
```

Use a dedicated PRNG like this (or save the generated grid itself) when seeds must survive
engine updates (daily challenges, seed-only saves, cross-platform shared seeds). Keeping values
masked to `0xFFFFFFFF` avoids signed 64-bit overflow differences in GDScript.

### 3. Weighted drop table

```gdscript
# table: Array of { "item": StringName, "weight": float }
func weighted_pick(rng: RandomNumberGenerator, table: Array[Dictionary]) -> StringName:
    var weights := PackedFloat32Array()
    for entry: Dictionary in table:
        weights.append(float(entry["weight"]))
    var idx := rng.rand_weighted(weights)
    return table[idx]["item"] if idx >= 0 else StringName()
```

`RandomNumberGenerator.rand_weighted()` handles total-weight summing and float edge cases. Pure
rolls produce streaks; for a guaranteed rate use a bag or pity timer
(`references/dungeon-generation.md`).

### 4. Seed sweep (determinism, connectivity, distribution)

```gdscript
# Run inside a headless SceneTree test (godot-gdscript-headless-testing).
static func sweep(generate: Callable, seeds: int = 200) -> Dictionary:
    var bad: Array[Array] = []
    var ratios: Array[float] = []
    var digests := {}
    for s in seeds:
        var grid: Array = generate.call(make_rng(s))
        if grid != generate.call(make_rng(s)):
            bad.append([s, "not deterministic"])
            continue
        var floor_cells: Array[Vector2i] = []
        for y in grid.size():
            var row: Array = grid[y]
            for x in row.size():
                if int(row[x]) != 0:
                    floor_cells.append(Vector2i(x, y))
        if floor_cells.is_empty():
            bad.append([s, "no floor"])
            continue
        if reachable_floor(grid, floor_cells[0]).size() != floor_cells.size():
            bad.append([s, "unreachable floor"])
        ratios.append(float(floor_cells.size()) / float(grid.size() * (grid[0] as Array).size()))
        digests[JSON.stringify(grid).sha1_text()] = true
    var report := {
        "seeds": seeds,
        "failure_count": bad.size(),
        "failures": bad.slice(0, 10),
        "distinct_maps": digests.size(),
    }
    print(report)
    return report
```

Run it in a fresh headless Godot process too: that catches reliance on global state or unsorted
`Dictionary` iteration order. Add the checks your game needs (spawn not in a hazard, exit
reachable, key before its door) as more `bad.append` lines.

## Check it

1. Run the seed sweep over at least 200 seeds: zero failures, and `distinct_maps` close to the
   seed count (a low number means the seed is not reaching the generator).
2. Run it again in a new process (`PYTHONHASHSEED` differs per run by default) and confirm the
   same digests for the same seeds.
3. If seeds are shared or saved, pin the first outputs of the PRNG in a test (Pattern 2).
4. For engine-side generators, port the sweep to a headless test (Godot: follow
   `godot-gdscript-headless-testing`) and print the same report.
5. Ask the user to play a handful of named seeds and report any map that felt broken, samey or
   unfair, with its seed, so you can replay it.

## Gotchas

- **Global RNG inside generation** makes worlds unreproducible the moment call order changes.
- **Iterating a set or dict of strings** (Python `rng.choice(list(some_set))`) changes order per
  process because of hash randomization. Sort first.
- **Seeds that stop matching after an update.** Python guarantees only `random()` across
  versions (not `randint` or `choice`), .NET says `System.Random` may change between major
  versions, and Godot calls its PCG32 an implementation detail. Ship your own PRNG (Pattern 2)
  or save the generated result instead of the seed.
- **One stream for everything**: adding one decoration roll reshuffles every later room. Derive
  per-system child seeds.
- **Correlated noise fields**: elevation and moisture from the same seed and offset make biomes
  line up in bands. Reseed or offset each field.
- **Octave sums out of range**: divide by the summed amplitude, and know the library's range
  (FastNoiseLite and `noise.snoise` are about -1..1, `Mathf.PerlinNoise` about 0..1).
- **Flat noise at integer coordinates**: Perlin noise is 0 at every lattice point, so raw
  `noise(x, y)` at whole tile coordinates is constant. Scale by a non-integer frequency;
  FastNoiseLite applies its `frequency` (default 0.01) for you.
- **No connectivity check**: isolated rooms and caves. Flood-fill from the spawn and reject or
  reconnect, and re-check after smoothing passes, which can split regions.
- **Unbounded placement loops** ("keep trying until N rooms fit") can spin forever on a small
  grid. Cap attempts and accept fewer rooms.
- **WFC contradictions on every run** usually mean asymmetric adjacency rules: if B may sit east
  of A, A must be allowed west of B.

## References

- `references/dungeon-generation.md`: read when implementing rooms and corridors, BSP,
  drunkard's walk or cellular caves, wave function collapse, the `reachable_floor` flood fill,
  or bag and pity distributions in GDScript.
- `references/noise.md`: read when building terrain or biomes: frequency, octaves,
  redistribution, ridges and terraces, two-field biome lookup, island shaping, scatter
  placement, and seamless wraparound.

## Related skills

- `roguelike`, `survival-crafting`: genres that decide what to generate and when.
- `level-design`: authored pacing that generation complements, and the key-order check.
- `godot-tilemap`: painting the grid; `game-ai`: pathfinding over it.
- `save-systems`: storing the seed and generator version, or the generated result.

## Version notes

Last verified: 2026-11-11.

- Python `random`: only `random()` is guaranteed to repeat across versions for a given seed
  (https://docs.python.org/3/library/random.html#notes-on-reproducibility).
- .NET `System.Random`: the algorithm may change between major versions
  (https://learn.microsoft.com/en-us/dotnet/api/system.random).
- Godot 4.7 `RandomNumberGenerator`: PCG32 today, documented as an implementation detail;
  `rand_weighted` exists; `FastNoiseLite.frequency` defaults to 0.01
  (https://github.com/godotengine/godot/blob/4.7-stable/doc/classes/RandomNumberGenerator.xml).
- The seed sweep and SplitMix64 outputs were run on Python 3.12.
