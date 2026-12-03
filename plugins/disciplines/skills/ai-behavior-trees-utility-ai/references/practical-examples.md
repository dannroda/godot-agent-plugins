# Practical examples: guard AI, villager needs, hybrid agent

Contents:
1. Enemy guard: Patrol and Combat behavior tree (`Patrol`, `AttackTarget`, the guard script)
2. Villager needs: Utility AI
3. Hybrid: a BT leaf that delegates a choice to utility (`UtilitySelector`)

Three templates that assemble `scripts/behavior_ai.gd` into real agents. Bind the movement and
attack leaves to the game's nodes, navigation and combat.

## 1. Enemy guard: Patrol → Combat behavior tree

Patrol waypoints until the player is seen, then close in and attack on a cooldown, and fall back
to patrol when the player escapes. Two game leaves complete the set:

```gdscript
# patrol.gd: walk a waypoint ring, pausing at each. Always RUNNING (a patrol never finishes).
class_name Patrol
extends BehaviorAI.Leaf

var _points: PackedVector2Array
var _speed: float
var _pause: float
var _index := 0
var _waited := 0.0


func _init(points: PackedVector2Array, speed := 120.0, pause := 1.0) -> void:
	_points = points
	_speed = speed
	_pause = pause


func tick(bb: Dictionary, dt: float) -> BehaviorAI.Status:
	var position: Vector2 = bb.position
	var goal := _points[_index]
	if position.distance_to(goal) > 4.0:
		bb.position = position.move_toward(goal, _speed * dt)
		return BehaviorAI.Status.RUNNING
	_waited += dt                                  # reached a waypoint: pause, then advance
	if _waited >= _pause:
		_waited = 0.0
		_index = (_index + 1) % _points.size()
	return BehaviorAI.Status.RUNNING


func reset() -> void:
	_waited = 0.0
```

```gdscript
# attack_target.gd: one swing. Wrap it in a Cooldown to rate-limit it.
class_name AttackTarget
extends BehaviorAI.Leaf


func tick(bb: Dictionary, _dt: float) -> BehaviorAI.Status:
	var target: Node = bb.get("target")
	if not is_instance_valid(target) or not target.has_method("take_damage"):
		return BehaviorAI.Status.FAILURE
	target.take_damage(10)
	return BehaviorAI.Status.SUCCESS
```

Assemble and drive it. Perception writes `target_pos` and `target` onto the blackboard; the tree
only decides, and the body moves to where the tree put `position`:

```gdscript
# guard.gd
extends CharacterBody2D

const AI := preload("res://ai/behavior_ai.gd")  # where you copied it
const DECISION_STEP := 0.1                         # decide at 10 Hz, not every frame

@export var patrol_route: PackedVector2Array
@onready var _vision: Area2D = $Vision

var _bb := {}
var _tree: AI.BehaviorTree
var _decision_timer := randf() * DECISION_STEP     # staggers guards across frames


func _ready() -> void:
	_tree = AI.BehaviorTree.new(
		AI.ReactiveSelector.new()                  # seeing the player preempts patrol
			.add(AI.ReactiveSequence.new()         # combat branch, higher priority
				.add(AI.CanSeeTarget.new(200.0))   # re-checked every tick
				.add(AI.MoveToTarget.new(160.0, 24.0))
				.add(AI.ForceSuccess.new().wrap(AI.Cooldown.new(0.8).wrap(AttackTarget.new()))))
			.add(Patrol.new(patrol_route)),        # fallback
		_bb)


func _physics_process(delta: float) -> void:
	var player := _visible_player()
	if player:
		_bb.target_pos = player.global_position
		_bb.target = player
	else:
		_bb.erase("target_pos")
		_bb.erase("target")
	_decision_timer += delta
	if _decision_timer >= DECISION_STEP:
		_bb.position = global_position
		_tree.tick(_decision_timer)
		_decision_timer = 0.0
	var goal: Vector2 = _bb.get("position", global_position)
	velocity = (goal - global_position) / DECISION_STEP   # reach the decided spot by the next decision
	move_and_slide()


func _visible_player() -> Node2D:
	for body in _vision.get_overlapping_bodies():
		if body.is_in_group("player"):
			return body
	return null
```

## 2. Villager needs: Utility AI

When behavior comes from competing needs rather than a fixed priority order, utility fits
better. A villager weighs hunger, fatigue and loneliness against opportunity and does the
most-wanted thing:

```gdscript
const AI := preload("res://ai/behavior_ai.gd")  # where you copied it


func build_villager_brain() -> AI.UtilityEvaluator:
	var fact := func(key: String) -> Callable:
		return func(bb: Dictionary) -> float: return bb.get(key, 0.0)
	# Each action: weight * combined considerations (all 0..1). Curves shape the want.
	var eat := AI.UtilityAction.new("eat", 1.2) \
		.with(AI.Consideration.new("hunger", fact.call("hunger01"),
			func(t: float) -> float: return AI.Curves.sigmoid(t, 10.0, 0.5))) \
		.with(AI.Consideration.new("has_food", fact.call("food01"), AI.Curves.linear))
	var sleep := AI.UtilityAction.new("sleep") \
		.with(AI.Consideration.new("fatigue", fact.call("fatigue01"), AI.Curves.quadratic)) \
		.with(AI.Consideration.new("night", fact.call("night01"), AI.Curves.smooth))
	var socialize := AI.UtilityAction.new("socialize", 0.8) \
		.with(AI.Consideration.new("lonely", fact.call("loneliness01"), AI.Curves.linear)) \
		.with(AI.Consideration.new("friends_near", fact.call("friends_near01"), AI.Curves.smooth))
	var work := AI.UtilityAction.new("work", 0.7) \
		.with(AI.Consideration.new("day", fact.call("day01"), AI.Curves.smooth)) \
		.with(AI.Consideration.new("rested",
			func(bb: Dictionary) -> float: return 1.0 - bb.get("fatigue01", 0.0), AI.Curves.linear))
	return AI.UtilityEvaluator.new().add(eat).add(sleep).add(socialize).add(work)


# Per decision step: pick and dispatch. Inertia stops the villager thrashing between near-ties.
func update_villager(brain: AI.UtilityEvaluator, bb: Dictionary) -> void:
	var choice := brain.select_best(bb, 0.05)
	if choice == null:
		return                       # nothing wanted: keep the game's idle behavior
	dispatch(choice.name)            # route "eat", "sleep"... to the gameplay handlers
```

## 3. Hybrid: a BT that delegates a choice to Utility AI

The behavior tree gives the top-level structure and priorities; a utility node makes a graded
sub-choice (which target, which attack) inside a branch. `BehaviorAI.UtilitySelector` is that
bridge: a leaf that owns a `UtilityEvaluator`, runs the winner's `behavior` subtree, and resets
the old subtree when the winner changes.

```gdscript
# Combat structured by a BT; "which attack" chosen by utility each tick.
var distance := func(near: float, far: float) -> Callable:
	return func(bb: Dictionary) -> float: return AI.Curves.inverse_lerp01(bb.dist_to_player, far, near)
var attack_choice := AI.UtilityEvaluator.new() \
	.add(AI.UtilityAction.new("melee", 1.0, MeleeCombo.new())
		.with(AI.Consideration.new("close", distance.call(40.0, 240.0), AI.Curves.smooth))) \
	.add(AI.UtilityAction.new("ranged", 1.0, FireVolley.new())
		.with(AI.Consideration.new("far", distance.call(560.0, 80.0), AI.Curves.smooth))
		.with(AI.Consideration.new("ammo", func(bb: Dictionary) -> float: return bb.ammo01, AI.Curves.linear)))

var hybrid := AI.BehaviorTree.new(
	AI.ReactiveSelector.new()
		.add(AI.ReactiveSequence.new()                   # keeps re-checking sight while attacking
			.add(AI.CanSeeTarget.new(480.0))
			.add(AI.UtilitySelector.new(attack_choice))) # BT picks "engage"; utility picks how
		.add(Patrol.new(route)),
	blackboard)
```

This layering is the recommended default for combat AI: keep the readable BT for engage vs
disengage vs patrol, and let utility handle the continuous trade-offs. Keep the utility set inside
one branch small so scoring stays cheap.
