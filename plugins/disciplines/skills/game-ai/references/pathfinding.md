# Pathfinding: A* in full

Contents:
1. Complete A* in GDScript and its correctness points
2. Heuristics by movement type
3. Grid graph adapter (no corner cutting)
4. Admissibility self-test
5. When to use Godot `AStarGrid2D` or an engine navmesh instead
6. Performance notes

A* finds the shortest path on a **graph** (nodes + weighted edges). A grid is
just one kind of graph. The algorithm is the same whether nodes are tiles, rooms,
or navmesh polygons — only `neighbors()` and `cost()` change.

A* keeps a priority queue (the *frontier*) ordered by `f = g + h`, where `g` is
the known cost from the start and `h` is a heuristic estimate to the goal. It is
optimal **if** `h` never overestimates the true remaining cost (it is
*admissible*). With `h = 0`, A* degenerates to Dijkstra's algorithm.

## Complete A* in GDScript

```gdscript
class MinHeap:
    var _items: Array[Array] = []  # [priority: float, tie: int, node: Vector2i]

    func is_empty() -> bool:
        return _items.is_empty()

    func push(priority: float, tie: int, node: Vector2i) -> void:
        _items.append([priority, tie, node])
        var i := _items.size() - 1
        while i > 0:
            var parent := (i - 1) >> 1
            if _less(_items[i], _items[parent]):
                var tmp := _items[i]
                _items[i] = _items[parent]
                _items[parent] = tmp
                i = parent
            else:
                break

    func pop_node() -> Vector2i:
        var top: Vector2i = _items[0][2]
        var last: Array = _items.pop_back()
        if not _items.is_empty():
            _items[0] = last
            var i := 0
            var n := _items.size()
            while true:
                var left := 2 * i + 1
                var right := left + 1
                var smallest := i
                if left < n and _less(_items[left], _items[smallest]):
                    smallest = left
                if right < n and _less(_items[right], _items[smallest]):
                    smallest = right
                if smallest == i:
                    break
                var tmp := _items[i]
                _items[i] = _items[smallest]
                _items[smallest] = tmp
                i = smallest
        return top

    func _less(a: Array, b: Array) -> bool:
        return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1])


static func octile_heuristic(a: Vector2i, b: Vector2i) -> float:
    var dx := absi(a.x - b.x)
    var dy := absi(a.y - b.y)
    return float(dx + dy) + (sqrt(2.0) - 2.0) * float(mini(dx, dy))

static func a_star(graph: GridGraph, start: Vector2i, goal: Vector2i, h: Callable = octile_heuristic) -> Dictionary:
    var frontier := MinHeap.new()
    frontier.push(0.0, 0, start)
    var came_from: Dictionary = {start: start}   # sentinel: start maps to itself
    var cost_so_far: Dictionary = {start: 0.0}   # node -> best known g cost from start
    var counter := 0                             # stable tie-breaker

    while not frontier.is_empty():
        var current := frontier.pop_node()
        if current == goal:
            break                                # early exit: popped the goal, path is optimal

        for nxt: Vector2i in graph.neighbors(current):
            var new_cost: float = float(cost_so_far[current]) + graph.cost(current, nxt)
            # Relax: accept this edge only if it improves the best known cost.
            if not cost_so_far.has(nxt) or new_cost < float(cost_so_far[nxt]):
                cost_so_far[nxt] = new_cost
                counter += 1
                frontier.push(new_cost + float(h.call(nxt, goal)), counter, nxt)
                came_from[nxt] = current

    return {"came_from": came_from, "cost_so_far": cost_so_far}

static func reconstruct_path(came_from: Dictionary, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
    if not came_from.has(goal):
        return []                                # unreachable
    var path: Array[Vector2i] = []
    var node := goal
    while node != start:
        path.append(node)
        node = came_from[node]
    path.append(start)
    path.reverse()                               # came_from points backward; flip to start->goal
    return path
```

Key correctness points:

- **Check the goal when *popping*, not when pushing.** Testing on push breaks as
  soon as edges have varying cost; testing on pop is always correct.
- **Relaxation** (`new_cost < cost_so_far[nxt]`) lets a node be improved if a
  cheaper route is found later — essential with non-uniform movement costs.
- **Tie-breaker**: push a monotonic counter alongside the node so the heap never
  has to order two equal-`f` nodes by the node object itself.

## Heuristics by movement type

| Allowed moves | Heuristic | Formula (`dx=|ax-bx|`, `dy=|ay-by|`) |
|---|---|---|
| 4-directional grid | Manhattan | `dx + dy` |
| 8-directional grid | Octile | `(dx + dy) + (sqrt(2) - 2) * min(dx, dy)` |
| Any-angle / Euclidean space | Euclidean | `sqrt(dx*dx + dy*dy)` |

Scale the heuristic by the minimum step cost so it stays in the same units as
`g`. If `h` can exceed the true cost, A* is faster but returns non-optimal paths
(this is the "weighted A*" trade-off — use it deliberately, not by accident).

## Grid graph adapter

```gdscript
class GridGraph:
    var walls: Dictionary   # Vector2i -> true
    var w: int
    var h: int
    var diagonal: bool

    func _init(p_walls: Dictionary, width: int, height: int, allow_diagonal: bool = true) -> void:
        walls = p_walls
        w = width
        h = height
        diagonal = allow_diagonal

    func in_bounds(p: Vector2i) -> bool:
        return p.x >= 0 and p.x < w and p.y >= 0 and p.y < h

    func is_open(p: Vector2i) -> bool:
        return in_bounds(p) and not walls.has(p)

    func neighbors(p: Vector2i) -> Array[Vector2i]:
        var result: Array[Vector2i] = []
        for d: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
            if is_open(p + d):
                result.append(p + d)
        if diagonal:
            for d: Vector2i in [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
                # No corner cutting: both orthogonal neighbours must be open too.
                if is_open(p + d) and is_open(p + Vector2i(d.x, 0)) and is_open(p + Vector2i(0, d.y)):
                    result.append(p + d)
        return result

    func cost(a: Vector2i, b: Vector2i) -> float:
        var is_diag := a.x != b.x and a.y != b.y
        return sqrt(2.0) if is_diag else 1.0   # multiply by a terrain weight >= 1
```

The step costs must match the heuristic: octile assumes diagonal steps cost `sqrt(2)`.
If diagonals cost 1 the true distance is Chebyshev (`max(dx, dy)`) and octile
overestimates; on a 4-way grid (`diagonal=False`) switch the heuristic to Manhattan.
Terrain weights below 1 make any of these heuristics inadmissible.

## Admissibility self-test

Run this whenever the heuristic, step costs or terrain weights change. Dijkstra (`h = 0`) is
always optimal, so any grid where A* returns a higher cost means the heuristic overestimates.

```gdscript
static func check_admissible(trials: int = 50, size: int = 20, wall_ratio: float = 0.25, seed_val: int = 1) -> bool:
    var rng := RandomNumberGenerator.new()
    rng.seed = seed_val
    var zero_h := func(_a: Vector2i, _b: Vector2i) -> float: return 0.0
    for _t in trials:
        var walls := {}
        for _w in int(size * size * wall_ratio):
            walls[Vector2i(rng.randi_range(0, size - 1), rng.randi_range(0, size - 1))] = true
        var start := Vector2i.ZERO
        var goal := Vector2i(size - 1, size - 1)
        walls.erase(start)
        walls.erase(goal)
        var graph := GridGraph.new(walls, size, size, true)
        var a_cost: Dictionary = a_star(graph, start, goal)["cost_so_far"]
        var d_cost: Dictionary = a_star(graph, start, goal, zero_h)["cost_so_far"]
        if d_cost.has(goal):
            assert(absf(float(a_cost[goal]) - float(d_cost[goal])) < 1e-6)
    return true
```

## When to use an engine navmesh instead

Hand-rolled grid A* is ideal for 2D tile games and for understanding the
algorithm. For 3D worlds, arbitrary geometry, dynamic obstacle avoidance, and
agent radius/height, prefer the engine's baked navigation:

- **Godot** — `NavigationRegion2D/3D` + `NavigationAgent2D/3D`, querying
  `NavigationServer2D/3D` for paths. For a tile grid, the built-in `AStarGrid2D`
  already implements this file: set `region` and `cell_size`, set `diagonal_mode`
  (the default `DIAGONAL_MODE_ALWAYS` cuts wall corners) and the heuristics, call
  `update()`, and only then mark walls with `set_point_solid()` or
  `fill_solid_region()`, because `update()` clears every solid flag and weight. Read
  paths with `get_id_path(from, to)` or `get_point_path`; pass
  `allow_partial_path = true` to get the closest reachable cell instead of an empty
  array. `jumping_enabled` speeds searches up but ignores weight scales.

These handle path smoothing, off-mesh links, and crowd avoidance you would
otherwise reimplement. Use A* directly when the world is a discrete grid/graph or
when you need full control over the cost function.

## Performance notes

- Shrink the graph before optimizing the search: merge open areas, use waypoint
  graphs instead of dense grids, or precompute connected regions.
- Cap pathfinding work per frame (a budget of N searches), and queue the rest.
- For many agents heading to the same goal, compute one **flow field** (a
  Dijkstra pass from the goal outward) and have every agent follow the gradient,
  instead of running A* per agent.
