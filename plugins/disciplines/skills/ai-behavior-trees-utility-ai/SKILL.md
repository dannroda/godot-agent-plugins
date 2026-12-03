---
name: ai-behavior-trees-utility-ai
description: >
  Behavior tree and utility AI runtime for Godot NPCs in GDScript: blackboard, reactive
  composites, decorators and response-curve scoring, with a headless test suite. Use when an enemy keeps chasing after losing
  sight, restarts its action every frame or flip-flops between choices. Not for FSMs, steering or
  pathfinding (`game-ai`).
---

# Behavior trees and Utility AI

A behavior tree (BT) gives an agent ordered, interruptible priorities; Utility AI scores every
option and picks the most wanted one. The runtime is one GDScript file,
`scripts/behavior_ai.gd` (`class_name BehaviorAI`), to copy into the project; the non-obvious part is the lifecycle contract (who resets what, and when), which is where almost
every BT bug lives.

## When to use

- Build or fix a reusable BT runtime: Blackboard, leaves, composites, decorators.
- Build a utility decider: curves, considerations, a selector with hysteresis.
- Combine them: a BT branch that hands a graded choice (which attack, which target) to utility.

**Not this skill:** choosing FSM vs BT, steering, A*, flow fields and perception belong to
`game-ai`. The agent that physically moves (`NavigationAgent2D/3D`) belongs to
`godot-2d-movement` and `godot-3d-essentials`.

## Workflow

1. **Read what exists.** Find the current AI code, its tick site and how it reads the world. If
   the project already ships a BT plugin (LimboAI or Beehave),
   extend it instead of adding a second runtime. Otherwise copy `scripts/behavior_ai.gd`.
2. **Pick the default shape: BT outside, utility inside.** The BT decides engage, flee or patrol;
   a utility node inside the engage branch picks how. Use utility at the top only when every
   top-level behavior is a graded trade-off (needs-driven villagers), because it is harder to
   debug and prone to thrashing.
3. **Design the blackboard first.** It is a `Dictionary`. Perception writes facts
   (`target_pos`, `health01`, `dist_to_player`); leaves read them. Nodes never hold references to each other.
4. **Choose memory or reactive per composite.** Priority selectors at the top are reactive so
   a higher branch can preempt; a `Sequence` whose first child is a guard condition must be a
   `ReactiveSequence`, or the guard stops being checked once the action runs.
5. **Normalize every utility input to 0..1** through a curve before combining; multiply with
   compensation so a 0 still vetoes.
6. **Tick on a decision cadence** (5-15 Hz for most NPCs) from an accumulator, staggered across
   agents. Movement and animation still run every frame.
7. **Prove it with a headless tick test** (below): script the Blackboard, tick N times and
   assert the status sequence and reset counts. Then draw the running leaf and per-action
   scores on screen while tuning.

## The lifecycle contract

Every node returns `SUCCESS`, `FAILURE` or `RUNNING`. Parents reset a child as soon as it returns
a terminal status and when they abandon it while `RUNNING`; the tree resets a terminal root.
`reset()` must be idempotent and must clear only execution-local state (timers, reservations),
never persistent state such as a cooldown deadline.

```gdscript
# Selector = fallback/OR: return the first child that isn't FAILURE.
# `current` (from Composite) remembers a RUNNING child so the next tick resumes there.
class Selector extends Composite:
	func tick(bb: Dictionary, dt: float) -> Status:
		while current < children.size():
			var status := children[current].tick(bb, dt)
			if status == Status.RUNNING:
				return status                 # resume here next tick
			children[current].reset()         # a terminal child can re-enter cleanly
			if status == Status.SUCCESS:
				current = 0
				return status
			current += 1
		current = 0
		return Status.FAILURE                 # every child failed
```

This is the memory variant: it cannot be preempted. `Sequence`, `ReactiveSelector`,
`ReactiveSequence`, `Parallel`, the decorators and `BehaviorTree` follow the same contract in
`scripts/behavior_ai.gd`; `references/behavior-tree-core.md` explains each one.

## Utility scoring in one snippet

```gdscript
const AI := preload("res://ai/behavior_ai.gd")  # where you copied it

# A consideration maps one raw fact to 0..1 through a response curve.
func score(bb: Dictionary) -> float:
	var near := AI.Curves.inverse_lerp01(bb.dist_to_player, 20.0, 2.0)            # near = 1
	var healthy := AI.Curves.sigmoid(bb.health01, 8.0, 0.4)                       # hurt = low
	# A 0 in any factor still vetoes the action; compensation stops each extra
	# consideration from dragging every score toward 0.
	return AI.Curves.compensate(near * healthy, 2)
```

Selection: argmax with an inertia bonus of about 0.05 for the running action is the default;
softmax (temperature about 0.2) when designers want variety without silly picks.

## Headless tick test

`scripts/test_behavior_ai.gd` is the runtime's own suite (`godot --headless --path PROJECT
--script test_behavior_ai.gd`, exits 1 on a failure). Write the agent's tests the same way: script
the blackboard, tick N times and assert statuses and reset counts, so lifecycle bugs show up as
numbers.

```gdscript
# Guard lost mid-action: the running action must be aborted, not resumed.
var bb := {"sees": true}
var chase := AI.MoveToTarget.new(6.0, 1.5)
var sequence := AI.ReactiveSequence.new() \
	.add(AI.Condition.new(func(b: Dictionary) -> bool: return b.sees)).add(chase)
bb.target_pos = Vector2(100, 0)
assert(sequence.tick(bb, 0.1) == AI.Status.RUNNING)
bb.sees = false
assert(sequence.tick(bb, 0.1) == AI.Status.FAILURE)
```

Cover at least: a `Wait` that runs twice in a row takes full time both runs; a lost guard
aborts its action; a cooldown still blocks after its branch is aborted; utility returns `null`
(and the caller copes) when every action scores 0. The suite covers all four.

## Gotchas

- **Guard not re-checked.** A memory `Sequence` resumes at its running child, so
  `[CanSeePlayer?, Chase]` chases forever after sight is lost. Use `ReactiveSequence`, or make
  the action fail when its Blackboard input disappears.
- **Priority never preempts.** A memory `Selector` at the root keeps resuming a running Patrol
  and never re-asks Attack. Top-level priority selectors are reactive, and they must `reset()`
  the branch they abandon or its move or animation keeps running.
- **Timed actions finish instantly the second time.** `Wait`/`Repeat` accumulators were not
  cleared because the parent skipped `reset()` on a terminal child.
- **Cooldown bypass.** A `Cooldown` that clears its ready-time in `reset()` lets an agent attack
  every time it flickers between branches. Keep the deadline across resets.
- **`Parallel` restarts finished children.** Re-ticking a child that already succeeded restarts
  it, and `RequireAll` then never sees all children succeed on one tick. Store per-child results.
- **Cooldown inside a `Sequence` makes the agent step back to patrol** for a tick each time it is
  blocked. Wrap it in `ForceSuccess` when "wait for the cooldown" should hold the branch.
- **Mixed ranges.** One consideration in 0..100 next to others in 0..1 dominates and makes
  weights meaningless. Clamp every curve output to 0..1.
- **Plain products sink with more considerations.** Five factors of 0.8 give 0.33. Apply the
  compensation factor (`Curves.compensate`), which keeps an exact 0 as a veto.
- **Inertia revives a vetoed action.** Add the hysteresis bonus only to positive raw scores.
- **Softmax overflows** at small temperatures (`exp(score / 0.01)` is infinity in float). Subtract
  the best score before `exp`.
- **Building the tree every tick.** Build it once at spawn (lambdas included) and keep `tick()`
  free of new arrays and dictionaries. For hundreds of agents, a typed fields class read by
  the leaves is faster than dictionary lookups.
- **Cost lives in the leaves.** Raycasts and path queries inside conditions dominate CPU; let
  perception cache facts on the Blackboard and pathfind on a timer.

## References

- `references/behavior-tree-core.md`: read when writing or reviewing the runtime itself
  (Blackboard, base classes, every composite including the reactive ones, `Parallel`,
  decorators, `BehaviorTree`).
- `references/utility-ai-system.md`: read when building the scorer (curve library,
  compensation, `Consideration`, `UtilityAction`, argmax and softmax selection).
- `references/practical-examples.md`: read when you need a full agent to adapt (guard
  Patrol/Combat BT, needs-driven villager, hybrid `UtilitySelectorNode`).
- `references/best-practices-and-pitfalls.md`: read when scaling to many agents or debugging
  (time-slicing, AI LOD, event-driven aborts, debug overlays, reproducible randomness).

## Related skills

- `game-ai`: decision-model choice, FSMs, steering, pathfinding, perception.

## Version notes

Last verified: 2026-12-03.

- `scripts/behavior_ai.gd` and its suite `scripts/test_behavior_ai.gd` run on Godot 4.7.2
  headless; `test_behavior_ai.py` runs the suite in CI.
- BT plugins worth extending instead of replacing (latest releases at check): LimboAI 1.8.1 and
  Beehave 2.9.3.
- Sources: compensation factor from Dave Mark and Mike Lewis, "Building a Better Centaur: AI at
  Massive Scale", GDC 2015 AI Summit (https://www.gdcvault.com/play/1021848); GitHub releases of
  limbonaut/limboai and bitbrain/beehave.
