# Behavior Tree core: blackboard, nodes, leaves, composites, decorators

Contents:
1. Blackboard
2. Node base and the `reset()` contract
3. Base classes: leaf, composite, decorator
4. Condition leaves
5. Action leaves (`MoveToTarget`, `Wait`)
6. Composites: `Sequence`, `Selector`, `ReactiveSelector`, `ReactiveSequence`, `Parallel`
7. Decorators: `Inverter`, `ForceSuccess`, `Repeat`, `Cooldown`
8. Running the tree (`BehaviorTree`, fluent assembly)

The full runtime is `scripts/behavior_ai.gd` (`class_name BehaviorAI`; every node is an inner
class, so write `BehaviorAI.Sequence.new()`, or alias the file with
`const AI := preload("res://ai/behavior_ai.gd")` and write `AI.Sequence.new()`; a constant can't
alias a global class name).
This reference explains why each piece works the way it does; read the file for the code.

Contract in one line: every node's `tick(bb, dt)` returns `SUCCESS`, `FAILURE` or `RUNNING`, and
a parent decides what that means. Build the tree once at spawn; keep per-tick work free of new
arrays, dictionaries and lambdas.

## 1. Blackboard: the shared state

The blackboard is the agent's working memory, a plain `Dictionary` passed to every `tick()`.
Leaves read and write it; no node holds a reference to another. That indirection is what lets the
same `MoveToTarget` serve chase, patrol and flee subtrees, and what makes subtrees reusable
across enemy types.

```gdscript
var bb := {"position": global_position, "health01": 1.0}
bb.target_pos = player.global_position     # perception writes facts
bb.erase("target_pos")                     # and removes them when they stop being true
```

Read optional facts with `bb.get("key", fallback)` and check presence with `bb.has("key")`; a
missing key read with `bb.key` is an error. For hundreds of agents that tick often, a typed
fields class (`class_name GuardMemory extends RefCounted` with `var target_pos: Vector2`) read by
the leaves avoids the hashing and is checked by the compiler; keep the dictionary when designers
add keys at runtime or you save the board.

## 2. The node base and status

```gdscript
enum Status { SUCCESS, FAILURE, RUNNING }

class BTNode extends RefCounted:
	func tick(_bb: Dictionary, _dt: float) -> Status:   # dt = decision-step delta
		return Status.FAILURE

	func reset() -> void:
		pass
```

Parents call `reset()` immediately after a child returns `SUCCESS` or `FAILURE`, and when they
abandon a `RUNNING` branch. The root follows the same rule in `BehaviorTree`. Reset must be
idempotent: an ancestor may reset an already-clean child again. Clear execution-local state
(timers, animations, reservations), while keeping persistent state such as a cooldown deadline.
Code that ticks a node directly takes on this parent responsibility.

## 3. Base classes

- `Leaf`: does the work, no children.
- `Composite`: `children: Array[BTNode]` and a `current` resume index for memory composites.
  `add(child)` returns the composite, so trees assemble fluently. Its `reset()` sets `current`
  to 0 and resets every child.
- `Decorator`: wraps one `child` (`wrap(node)` returns the decorator); its `reset()` resets the
  child.

To write a game leaf, extend `BehaviorAI.Leaf` and override `tick()` and, if it keeps state,
`reset()`.

## 4. Condition leaves: instant predicates

A condition reads the blackboard and returns `SUCCESS` or `FAILURE` in the same tick. It never
returns `RUNNING` and never changes game state.

```gdscript
var sees_player := AI.Condition.new(func(b: Dictionary) -> bool: return b.has("target_pos"))
var in_range := AI.CanSeeTarget.new(12.0)   # distance only; add a raycast in a real game
```

Create conditions once, when the tree is built: a lambda written inside `tick()` is a new
object every call.

## 5. Action leaves: multi-tick work that returns RUNNING

An action returns `RUNNING` until it completes, then `SUCCESS` (or `FAILURE` if it can't).
Returning `RUNNING` is what lets a walk, an animation or a timed wait span many ticks without the
parent restarting it.

- `MoveToTarget.new(speed, arrive_radius)` moves `position` toward `target_pos` and succeeds
  within the radius. In a game, drive a `NavigationAgent2D` or `CharacterBody2D` there instead
  of writing `position` back.
- `Wait.new(seconds)` is the canonical `RUNNING` action. Its `_elapsed` must be cleared in
  `reset()`, or the second run finishes instantly.

## 6. Composites: how child statuses combine

`Sequence` (AND) stops at the first child that isn't `SUCCESS`; `Selector` (OR, fallback)
returns the first child that isn't `FAILURE`. Both *remember* the `RUNNING` child and resume there
next tick: cheap, but nothing earlier is re-checked while it runs.

**Reactive variants** re-tick from the first child every tick:

- `ReactiveSelector`: an earlier (higher-priority) child that starts succeeding or running
  preempts the running branch, which is reset. Use it for the top of combat AI.
- `ReactiveSequence`: a guard in front is re-checked every tick; when it stops succeeding, the
  running child behind it is reset. Use it for "chase only while I can see the player". Put only
  conditions or cheap, repeatable actions in front of the long-running child, since they run
  every tick.

A reactive selector does not make its children reactive: a memory `Sequence` under it still
resumes at its running action without re-checking its own guard.

`Parallel.new(success_policy, failure_policy)` ticks every unfinished child each step and
resolves with `Policy.REQUIRE_ONE` or `Policy.REQUIRE_ALL` (failure is checked first; if every
child finished and no policy matched, it fails). Use it for "attack while strafing" or "play VFX
while moving". It stores each child's result: re-ticking a child that already succeeded would
restart it, and `REQUIRE_ALL` would then never see every child succeed on the same tick. When it
resolves, it resets itself, which stops children still running.

## 7. Decorators: wrap one child to change its meaning

- `Inverter`: `SUCCESS` and `FAILURE` swap; `RUNNING` passes through.
- `ForceSuccess`: an optional step; a failure doesn't stop the `Sequence` around it.
- `Repeat.new(count)`: restarts the child on each success, `count` times (0 or less = forever);
  a failure ends it.
- `Cooldown.new(seconds)`: the child may run once per interval, timed by the blackboard clock
  `bb.time`. It does not clear its deadline in `reset()`: otherwise an agent that flickers
  between branches attacks every time it re-enters.

## 8. Running the tree

`BehaviorTree.new(root, bb)` owns the root and the blackboard, advances `bb.time` and resets a
terminal root. Tick it on the decision cadence, not every frame: 5-15 Hz is plenty for most NPCs.

```gdscript
const AI := preload("res://ai/behavior_ai.gd")  # where you copied it

var tree := AI.BehaviorTree.new(
	AI.ReactiveSelector.new()
		.add(AI.ReactiveSequence.new()                       # combat branch, highest priority
			.add(AI.CanSeeTarget.new(12.0))                   # re-checked every tick
			.add(AI.MoveToTarget.new(6.0, 1.5))
			# ForceSuccess: while the cooldown blocks the swing, the guard holds position
			# instead of failing the branch and stepping back into Patrol for a tick.
			.add(AI.ForceSuccess.new().wrap(AI.Cooldown.new(0.8).wrap(AttackTarget.new()))))
		.add(Patrol.new(waypoints)),                         # fallback
	blackboard)
```

`Patrol` and `AttackTarget` are game-specific leaves; `references/practical-examples.md` defines
both.
