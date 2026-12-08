# Roguelike floors, seeds, FOV and run state (depth)

Depth behind `SKILL.md` in GDScript. The generation algorithms themselves
(rooms and corridors, BSP, cellular caves, drunkard's walk, WFC, noise) and loot-table
mechanics belong to `procedural-gen`; this file covers what a roguelike demands of their
output.

Contents:
1. Floor acceptance checks
2. Seeds and RNG streams
3. Field of view: symmetric shadowcasting
4. Spawn budgets and out-of-depth threats
5. Per-run item identification
6. Run state and profile state

## 1. Floor acceptance checks

Run these on every generated floor and regenerate (with the next sub-seed) on failure. Log the
failure rate in a batch run: above a few percent, fix the generator instead.

```gdscript
func accept_floor(floor: Dictionary) -> bool:
    var reached := flood_fill(floor, floor["start"])      # 4- or 8-way, as movement allows
    if not reached.has(floor["stairs_down"]):
        return false
    for cell: Vector2i in floor["floor_cells"]:
        if not reached.has(cell):
            return false                                  # or carve/keep largest region
    for m: Dictionary in floor["monsters"]:
        if (floor["start"] as Vector2i).distance_to(m["pos"] as Vector2i) < SAFE_START:
            return false
    for lock: Dictionary in floor["locks"]:               # every key reachable without its door
        if not flood_fill(floor, floor["start"], lock["door"]).has(lock["key_pos"]):
            return false
    return true
```

A `SAFE_START` of 6-8 tiles keeps the first turn from being a death. On caves, keeping only
the largest connected region is the cheap way to satisfy the "every floor cell reachable" rule.

## 2. Seeds and RNG streams

```gdscript
static func sub_seed(run_seed: Variant, parts: Array) -> int:   # stable across processes/platforms
    var ctx := HashingContext.new()
    ctx.start(HashingContext.HASH_SHA256)
    ctx.update(JSON.stringify([run_seed, parts]).to_utf8_buffer())
    var digest := ctx.finish()
    return int(digest.decode_u64(0) & 0x7FFFFFFFFFFFFFFF)

func make_run_rngs(run_seed: int, depth: int) -> Dictionary:
    var map_rng := RandomNumberGenerator.new()
    map_rng.seed = sub_seed(run_seed, ["map", depth])     # floor layout
    var spawn_rng := RandomNumberGenerator.new()
    spawn_rng.seed = sub_seed(run_seed, ["spawn", depth]) # monsters and items at gen time
    var combat_rng := RandomNumberGenerator.new()
    combat_rng.seed = sub_seed(run_seed, ["combat"])      # hits and damage; consumed by play
    var loot_rng := RandomNumberGenerator.new()
    loot_rng.seed = sub_seed(run_seed, ["loot"])          # drops; consumed by play
    return {"map": map_rng, "spawn": spawn_rng, "combat": combat_rng, "loot": loot_rng}
```

Floor N then depends only on the seed and N, not on how many attacks happened on floors 1 to
N-1, so two players on the same seed see the same floors. Do not use a language's built-in
`hash()` for this: Python randomises string hashing per process. Daily runs use
`sub_seed("daily", utc_date)` so every player gets the same seed for the same UTC day.

## 3. Field of view: symmetric shadowcasting

Properties you want: **symmetric** (if floor tile A sees floor tile B, B sees A), no blind
corners, and walls that light up as you walk along them. Classic recursive shadowcasting (eight
octants, tiles shown if they touch the visible slope range) is fast but breaks symmetry.
*Symmetric shadowcasting* (Albert Ford, 2020) fixes it with one rule: a **floor** tile is
visible only if its **centre** lies inside the visible slope range; a **wall** tile is visible
if any part of it does.

```gdscript
# Scan each of the 4 quadrants (N, E, S, W) row by row, moving away from the origin.
# Slopes are num/den exact rationals (Vector2i(num, den)), not floats, so edges do not wobble.
static func _slope(num: int, den: int) -> Vector2i:
    return Vector2i(num, den)

static func _round_half_up(depth: int, slope: Vector2i) -> int:
    return floori((float(depth * slope.x) / float(slope.y)) + 0.5)

static func _round_half_down(depth: int, slope: Vector2i) -> int:
    return ceili((float(depth * slope.x) / float(slope.y)) - 0.5)

func scan(quadrant: int, depth: int, start: Vector2i, end: Vector2i) -> void:
    # First call: depth = 1, start = Vector2i(-1, 1), end = Vector2i(1, 1)
    var prev_wall := -1                          # -1 = unset, 0 = false, 1 = true
    for col in range(_round_half_up(depth, start), _round_half_down(depth, end) + 1):
        var wall := is_wall(quadrant, depth, col)
        var centre_inside := depth * start.x * end.y <= col * start.y * end.y and col * start.y * end.y <= depth * end.x * start.y
        if wall or centre_inside:
            mark_visible(quadrant, depth, col)
        if prev_wall == 1 and not wall:          # leaving a wall: narrow the start
            start = _slope(2 * col - 1, 2 * depth)
        if prev_wall == 0 and wall:              # hitting a wall: scan the gap before it
            scan(quadrant, depth + 1, start, _slope(2 * col - 1, 2 * depth))
        prev_wall = 1 if wall else 0
    if prev_wall == 0:                           # row ended on floor: continue outward
        scan(quadrant, depth + 1, start, end)
```

`round_half_up(x)` is `floor(x + 1/2)` and `round_half_down(x)` is `ceil(x - 1/2)`. The origin
tile is always visible and treated as not blocking. Stop recursing at the map edge or at your
light radius, and use a circular check (`dx*dx + dy*dy <= R*R`) for a round light rather than a
square one.

Test it: on random maps, compute FOV from every floor tile and assert that whenever A sees B,
B sees A. This version passes that test; classic recursive shadowcasting does not.

- Keep `explored` separately; render explored-but-not-visible cells dimmed.
- Recompute only when the viewer moves or a door or wall changes, not every frame.

## 4. Spawn budgets and out-of-depth threats

Give each floor a threat budget that grows with depth and spend it from the depth-filtered
monster list, instead of rolling a fixed monster count:

```gdscript
var budget: int = BASE_THREAT + THREAT_PER_DEPTH * depth
while budget > 0:
    var choices := MONSTERS.filter(func(m: Dictionary) -> bool:
        return int(m["min_depth"]) <= depth and int(m["threat"]) <= budget)
    if choices.is_empty():
        break
    if spawn_rng.randf() < OUT_OF_DEPTH_CHANCE:           # rare spike, e.g. 0.05
        var ood := MONSTERS.filter(func(m: Dictionary) -> bool:
            return int(m["min_depth"]) <= depth + 3)
        if not ood.is_empty():
            choices = ood
    var m: Dictionary = weighted_pick(choices, spawn_rng) # table mechanics: procedural-gen
    place_monster(m)
    budget -= int(m["threat"])
```

The budget keeps density readable at every depth, and the out-of-depth roll creates the
memorable "a dragon on floor 2" moments without making them common. Give items their own
budget so loot does not shrink when a floor rolls tough monsters.

## 5. Per-run item identification

Shuffle unidentified appearances per run so knowledge from the last run does not carry over:

```gdscript
var looks: Array[String] = ["murky", "fizzing", "violet", "smoky", "golden", "oily"]
var id_rng := RandomNumberGenerator.new()
id_rng.seed = sub_seed(run_seed, ["id"])
for i in range(looks.size() - 1, 0, -1):                  # seeded Fisher-Yates (not Array.shuffle)
    var j := id_rng.randi_range(0, i)
    var tmp := looks[i]
    looks[i] = looks[j]
    looks[j] = tmp
var appearance := {}                                      # e.g. &"healing" -> "violet" this run
for i in POTION_KINDS.size():
    appearance[POTION_KINDS[i]] = looks[i]
var known := {}                                           # kinds identified so far this run
```

Using an item, a scroll of identify or a shop price can reveal its kind. Give at least one
cheap, low-risk way to identify, or players stop using unknown items at all.

## 6. Run state and profile state

- **Run state** (floor, HP, inventory, seed, RNG states, identification table): exists only
  during the run. For strict permadeath, delete or invalidate the run save as soon as it is
  loaded, and write it again on save-and-quit. Write it atomically (see `save-systems`).
- **Profile state** (unlocks, best scores, run history, meta currency, difficulty-ladder
  level): persists across deaths. This is what a roguelite spends on meta-progression.
- Keep them in separate files so a wiped run never touches the profile.
