# Dungeon and level generation

Contents: A. rooms and corridors; B. BSP; C. random-walk and cellular caves;
D. wave function collapse; connectivity validation; distribution control for
loot and spawns.

Four families cover most 2D level generation. All write into a plain grid
(`0 = wall`, `1 = floor`, or tile ids for WFC) that a tile pass renders later.
All take a seeded RNG.

## A. Rooms and corridors

Simple, readable, gives recognizable rooms. Place rectangles, then connect.

```gdscript
static func generate_rooms(width: int, height: int, rng: RandomNumberGenerator, attempts: int = 200, rmin: int = 4, rmax: int = 9) -> Dictionary:
    var grid: Array[Array] = []
    for _y in height:
        var row: Array[int] = []
        row.resize(width)
        row.fill(0)
        grid.append(row)
    var rooms: Array[Rect2i] = []
    for _i in attempts:
        var rw := rng.randi_range(rmin, rmax)
        var rh := rng.randi_range(rmin, rmax)
        var rx := rng.randi_range(1, width - rw - 1)
        var ry := rng.randi_range(1, height - rh - 1)
        var rect := Rect2i(rx, ry, rw, rh)
        var overlaps := false
        for o: Rect2i in rooms:
            if rect.grow(1).intersects(o):       # keep at least one tile between rooms
                overlaps = true
                break
        if overlaps:
            continue
        _carve_room(grid, rect)
        if not rooms.is_empty():                 # connect to the previously placed room
            var c := rect.get_center()
            var p := rooms[-1].get_center()
            _carve_h(grid, p.x, c.x, p.y)        # horizontal leg
            _carve_v(grid, p.y, c.y, c.x)        # vertical leg -> L-shaped corridor
        rooms.append(rect)
    return {"grid": grid, "rooms": rooms}
```

For more interesting connectivity than "chain the rooms", connect rooms via a
minimum spanning tree of their centers, then add a few extra edges for loops.

## B. BSP (binary space partitioning)

Splits space recursively, guaranteeing rooms never overlap and tile the map. Good
for structured, building-like dungeons.

```gdscript
static func bsp(node: Dictionary, rng: RandomNumberGenerator, depth: int, min_size: int = 8) -> void:
    var rect: Rect2i = node["rect"]
    if depth == 0 or (rect.size.x < min_size * 2 and rect.size.y < min_size * 2):
        node["room"] = _random_room_inside(rect, rng)   # leaf: place one room
        return
    var left_rect: Rect2i
    var right_rect: Rect2i
    if rect.size.x > rect.size.y:                       # split the longer axis
        var cut := rng.randi_range(min_size, rect.size.x - min_size)
        left_rect = Rect2i(rect.position, Vector2i(cut, rect.size.y))
        right_rect = Rect2i(rect.position + Vector2i(cut, 0), Vector2i(rect.size.x - cut, rect.size.y))
    else:
        var cut := rng.randi_range(min_size, rect.size.y - min_size)
        left_rect = Rect2i(rect.position, Vector2i(rect.size.x, cut))
        right_rect = Rect2i(rect.position + Vector2i(0, cut), Vector2i(rect.size.x, rect.size.y - cut))
    var left := {"rect": left_rect}
    var right := {"rect": right_rect}
    bsp(left, rng, depth - 1, min_size)
    bsp(right, rng, depth - 1, min_size)
    node["children"] = [left, right]
    _connect(_pick_room(left), _pick_room(right), rng)  # join siblings
```

Connect siblings as the recursion unwinds, so every region links to its sibling
and the whole tree stays connected.

## C. Random-walk / cellular caves

Organic caverns. Either carve with a drunkard's walk, or seed noise then smooth
with cellular automata.

```gdscript
# Drunkard's walk: a digger wanders, carving floor, until enough is open.
static func drunkard(width: int, height: int, rng: RandomNumberGenerator, target_ratio: float = 0.45, max_steps: int = -1) -> Array[Array]:
    assert(width >= 3 and height >= 3 and target_ratio >= 0.0 and target_ratio <= 1.0)
    var goal := int(width * height * target_ratio)
    var capacity := (width - 2) * (height - 2)
    assert(goal <= capacity, "target exceeds the carveable interior")
    if max_steps < 0:
        max_steps = capacity * 100
    var grid: Array[Array] = []
    for _y in height:
        var row: Array[int] = []
        row.resize(width)
        row.fill(0)
        grid.append(row)
    var pos := Vector2i(width / 2, height / 2)
    var carved := 0
    var dirs: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
    for _step in max_steps:
        if carved == goal:
            return grid
        if int(grid[pos.y][pos.x]) == 0:
            grid[pos.y][pos.x] = 1
            carved += 1
        var d: Vector2i = dirs[rng.randi_range(0, 3)]
        pos.x = clampi(pos.x + d.x, 1, width - 2)   # cardinal steps keep floor 4-connected
        pos.y = clampi(pos.y + d.y, 1, height - 2)
    push_error("target not reached within max_steps")
    return []

# Cellular automata smoothing: a cell becomes wall if most neighbors are walls.
static func smooth(grid: Array[Array], width: int, height: int, steps: int = 4) -> Array[Array]:
    for _s in steps:
        var next_grid: Array[Array] = []
        for row: Array in grid:
            next_grid.append(row.duplicate())
        for y in range(1, height - 1):
            for x in range(1, width - 1):
                var walls := 0
                for dy in [-1, 0, 1]:
                    for dx in [-1, 0, 1]:
                        if int(grid[y + dy][x + dx]) == 0:
                            walls += 1
                next_grid[y][x] = 0 if walls >= 5 else 1   # 5/9 majority rule
        grid = next_grid
    return grid
```

`target_ratio` counts the whole map; the solid border cannot be carved. Impossible
targets fail immediately. A feasible target can still exhaust the random walk's
step budget: report that failure or retry with an explicit new seed/budget rather
than treating a partial cave as a finished map. Smoothing can split regions, so
validate connectivity again after applying it.

## D. Wave function collapse (tile adjacency rules)

WFC fills a grid so every pair of neighbours obeys adjacency rules you give it
(simple-tiled model). Each cell starts with every tile possible; repeat:
**observe** the undecided cell with the fewest options, **collapse** it to one
tile by weight, then **propagate** — shrink neighbours to tiles still compatible,
spreading until nothing changes. An empty cell is a contradiction: restart (or
backtrack).

```gdscript
const DIRS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]

# weights: Dictionary { tile_id: float }
# allowed: Dictionary { [tile_id, dir_idx]: Dictionary { neighbor_tile_id: true } }
static func wfc(width: int, height: int, weights: Dictionary, allowed: Dictionary, rng: RandomNumberGenerator, max_restarts: int = 20) -> Array[Array]:
    var all_tiles: Array = weights.keys()
    all_tiles.sort()
    for _attempt in max_restarts:
        var cells: Array[Array] = []
        var stack: Array[Vector2i] = []
        for y in height:
            var row: Array[Dictionary] = []
            for x in width:
                var domain := {}
                for t in all_tiles:
                    domain[t] = true
                row.append(domain)
                stack.append(Vector2i(x, y))
            cells.append(row)

        var failed := false
        while not failed:
            while not stack.is_empty() and not failed:
                var c: Vector2i = stack.pop_back()
                for d in DIRS.size():
                    var n := c + DIRS[d]
                    if n.x < 0 or n.x >= width or n.y < 0 or n.y >= height:
                        continue
                    var support := {}
                    for t in (cells[c.y][c.x] as Dictionary).keys():
                        for ok_tile in (allowed[[t, d]] as Dictionary).keys():
                            support[ok_tile] = true
                    var target: Dictionary = cells[n.y][n.x]
                    var narrowed := {}
                    for t in target.keys():
                        if support.has(t):
                            narrowed[t] = true
                    if narrowed.size() != target.size():
                        if narrowed.is_empty():
                            failed = true            # contradiction: restart
                            break
                        cells[n.y][n.x] = narrowed
                        stack.append(n)
            if failed:
                break
            var min_opts := 1 << 30
            var candidates: Array[Vector2i] = []
            for y in height:
                for x in width:
                    var sz: int = (cells[y][x] as Dictionary).size()
                    if sz > 1:
                        if sz < min_opts:
                            min_opts = sz
                            candidates = [Vector2i(x, y)]
                        elif sz == min_opts:
                            candidates.append(Vector2i(x, y))
            if candidates.is_empty():
                var out: Array[Array] = []
                for y in height:
                    var row: Array = []
                    for x in width:
                        row.append((cells[y][x] as Dictionary).keys()[0])
                    out.append(row)
                return out
            var pick: Vector2i = candidates[rng.randi_range(0, candidates.size() - 1)]
            var opts: Array = (cells[pick.y][pick.x] as Dictionary).keys()
            opts.sort()                              # sorted: Dictionary order must be stable
            var w_arr := PackedFloat32Array()
            for t in opts:
                w_arr.append(float(weights[t]))
            var chosen = opts[rng.rand_weighted(w_arr)]
            cells[pick.y][pick.x] = {chosen: true}
            stack = [pick]
    push_error("no WFC solution within max_restarts")
    return []
```

- Author symmetric rules: if B may sit east of A, A must be allowed west of B.
  Both directed constraints are propagated; conflicting rules can make the grid unsatisfiable.
- Option count is the simplest "entropy"; the weighted Shannon entropy of the
  remaining options is the usual refinement. Either way the grid grows outward
  from the first collapse, so tile **weights** decide the overall mix.
- Pre-collapse fixed cells (border = wall, an entrance tile) and propagate from
  them before the loop to steer layouts.
- WFC guarantees local rules only. Run the connectivity check below on the
  result like any other generator.

## Connectivity validation (do this every time)

Generation can isolate regions. Flood-fill from the spawn; if floor tiles remain
unreached, either discard the map, dig a tunnel to the nearest reached tile, or
keep only the largest region.

```gdscript
static func reachable_floor(grid: Array, start: Vector2i) -> Dictionary:    # assumes solid wall border
    var seen := {}
    var stack: Array[Vector2i] = [start]
    while not stack.is_empty():
        var p: Vector2i = stack.pop_back()
        if seen.has(p) or int(grid[p.y][p.x]) == 0:
            continue
        seen[p] = true
        stack.append_array([p + Vector2i.RIGHT, p + Vector2i.LEFT, p + Vector2i.DOWN, p + Vector2i.UP])
    return seen        # compare seen.size() to total floor count; reconnect the rest
```

Also validate: a path from spawn to exit exists (reuse `game-ai` A*), the spawn
tile is safe, and key items aren't behind locks they themselves gate.

## Distribution control for loot/spawns

Pure weighted rolls produce streaks (ten commons in a row). Two fixes:

- **Bag / deck**: fill a bag with items in proportion to weights, shuffle, draw
  without replacement, refill when empty. Guarantees the rate over a window.
- **Pity timer**: track rolls since the last rare; once a threshold is passed,
  force or boost the rare's chance. Common in gacha/loot systems.

Keep these in the seeded RNG too, so drop sequences stay reproducible.
