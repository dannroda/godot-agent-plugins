class_name BehaviorAI
extends RefCounted
## Behavior tree and utility AI runtime for Godot 4. Copy this file into the project.
## The blackboard is a plain Dictionary shared by every node of one agent: perception
## writes facts into it, leaves read them, and nodes never hold references to each other.
## Build a tree once at spawn and tick it on a decision cadence (5-15 Hz), not every frame.

enum Status { SUCCESS, FAILURE, RUNNING }
enum Policy { REQUIRE_ONE, REQUIRE_ALL }


# --- Node base and the reset contract ---------------------------------------------------

class BTNode extends RefCounted:
	## dt is the decision-step delta, which may differ from the frame delta.
	func tick(_bb: Dictionary, _dt: float) -> Status:
		return Status.FAILURE

	## Parents reset a child as soon as it returns SUCCESS or FAILURE, and when they abandon
	## it while RUNNING; BehaviorTree resets a terminal root. Clear execution-local state
	## (timers, reservations) only, never persistent state such as a cooldown deadline.
	## Calling it twice must be harmless.
	func reset() -> void:
		pass


class Leaf extends BTNode:
	pass


class Composite extends BTNode:
	var children: Array[BTNode] = []
	var current := 0  # memory composites resume at this RUNNING child

	func add(child: BTNode) -> Composite:
		children.append(child)
		return self

	func reset() -> void:
		current = 0
		for child in children:
			child.reset()


class Decorator extends BTNode:
	var child: BTNode

	func wrap(node: BTNode) -> Decorator:
		child = node
		return self

	func reset() -> void:
		child.reset()


# --- Leaves ------------------------------------------------------------------------------

## Instant predicate over the blackboard: SUCCESS or FAILURE, never RUNNING.
class Condition extends Leaf:
	var _test: Callable

	func _init(test: Callable) -> void:
		_test = test

	func tick(bb: Dictionary, _dt: float) -> Status:
		return Status.SUCCESS if _test.call(bb) else Status.FAILURE


## Distance check only; a real game also casts a ray for line of sight and caches the result.
class CanSeeTarget extends Leaf:
	var _range: float

	func _init(sight_range: float) -> void:
		_range = sight_range

	func tick(bb: Dictionary, _dt: float) -> Status:
		if not bb.has("target_pos"):
			return Status.FAILURE
		var offset: Vector2 = bb.target_pos - bb.get("position", Vector2.ZERO)
		return Status.SUCCESS if offset.length_squared() <= _range * _range else Status.FAILURE


## RUNNING until within arrive_radius of target_pos. In a game, drive a NavigationAgent2D or
## a CharacterBody2D here instead of writing the position back.
class MoveToTarget extends Leaf:
	var _speed: float
	var _arrive: float

	func _init(speed: float, arrive_radius: float) -> void:
		_speed = speed
		_arrive = arrive_radius

	func tick(bb: Dictionary, dt: float) -> Status:
		if not bb.has("target_pos"):
			return Status.FAILURE
		var position: Vector2 = bb.get("position", Vector2.ZERO)
		var offset: Vector2 = bb.target_pos - position
		if offset.length() <= _arrive:
			return Status.SUCCESS
		bb.position = position + offset.normalized() * minf(_speed * dt, offset.length())
		return Status.RUNNING


class Wait extends Leaf:
	var _duration: float
	var _elapsed := 0.0

	func _init(duration: float) -> void:
		_duration = duration

	func tick(_bb: Dictionary, dt: float) -> Status:
		_elapsed += dt
		return Status.RUNNING if _elapsed < _duration else Status.SUCCESS

	func reset() -> void:
		_elapsed = 0.0  # without this the second run finishes instantly


# --- Composites --------------------------------------------------------------------------

## AND: stops at the first child that isn't SUCCESS; resumes at a RUNNING child.
class Sequence extends Composite:
	func tick(bb: Dictionary, dt: float) -> Status:
		while current < children.size():
			var status := children[current].tick(bb, dt)
			if status == Status.RUNNING:
				return status
			children[current].reset()
			if status == Status.FAILURE:
				current = 0
				return status
			current += 1
		current = 0
		return Status.SUCCESS


## OR / fallback: returns the first child that isn't FAILURE; resumes at a RUNNING child.
class Selector extends Composite:
	func tick(bb: Dictionary, dt: float) -> Status:
		while current < children.size():
			var status := children[current].tick(bb, dt)
			if status == Status.RUNNING:
				return status
			children[current].reset()
			if status == Status.SUCCESS:
				current = 0
				return status
			current += 1
		current = 0
		return Status.FAILURE


## Re-asks every child from the first each tick, so a higher-priority child preempts a
## running lower one, which is reset.
class ReactiveSelector extends Composite:
	var _running := -1

	func tick(bb: Dictionary, dt: float) -> Status:
		for i in children.size():
			var status := children[i].tick(bb, dt)
			if status != Status.RUNNING:
				children[i].reset()
			if status == Status.FAILURE:
				continue
			if _running != -1 and _running != i:
				children[_running].reset()  # abort the old branch
			_running = i if status == Status.RUNNING else -1
			return status
		_running = -1
		return Status.FAILURE

	func reset() -> void:
		super()
		_running = -1


## Re-checks every child from the first each tick: when a guard in front stops succeeding,
## the running child behind it is reset. Put only conditions or cheap repeatable actions
## in front of the long-running child.
class ReactiveSequence extends Composite:
	var _running := -1

	func tick(bb: Dictionary, dt: float) -> Status:
		for i in children.size():
			var status := children[i].tick(bb, dt)
			if status != Status.RUNNING:
				children[i].reset()
			if status == Status.SUCCESS:
				continue
			if _running > i:
				children[_running].reset()  # an earlier child stopped us
			_running = i if status == Status.RUNNING else -1
			return status
		_running = -1
		return Status.SUCCESS

	func reset() -> void:
		super()
		_running = -1


## Ticks every unfinished child each step. It remembers which children finished: re-ticking
## one that succeeded would restart it, and REQUIRE_ALL would never see them all succeed.
class Parallel extends Composite:
	var _success: Policy
	var _failure: Policy
	var _results: Array[Status] = []  # RUNNING = unfinished

	func _init(success: Policy, failure: Policy) -> void:
		_success = success
		_failure = failure

	func tick(bb: Dictionary, dt: float) -> Status:
		var count := children.size()
		if _results.size() != count:
			_results.resize(count)
			_results.fill(Status.RUNNING)
		var successes := 0
		var failures := 0
		for i in count:
			if _results[i] == Status.RUNNING:
				_results[i] = children[i].tick(bb, dt)
				if _results[i] != Status.RUNNING:
					children[i].reset()
			if _results[i] == Status.SUCCESS:
				successes += 1
			elif _results[i] == Status.FAILURE:
				failures += 1
		var outcome := Status.RUNNING
		if (_failure == Policy.REQUIRE_ONE and failures > 0) or (_failure == Policy.REQUIRE_ALL and failures == count):
			outcome = Status.FAILURE
		elif (_success == Policy.REQUIRE_ONE and successes > 0) or (_success == Policy.REQUIRE_ALL and successes == count):
			outcome = Status.SUCCESS
		elif successes + failures == count:
			outcome = Status.FAILURE  # all done, no policy met
		if outcome != Status.RUNNING:
			reset()  # stops children still running and clears the record
		return outcome

	func reset() -> void:
		super()
		_results.fill(Status.RUNNING)


# --- Decorators --------------------------------------------------------------------------

class Inverter extends Decorator:
	func tick(bb: Dictionary, dt: float) -> Status:
		var status := child.tick(bb, dt)
		if status == Status.RUNNING:
			return status
		child.reset()
		return Status.FAILURE if status == Status.SUCCESS else Status.SUCCESS


## Optional step: a failure doesn't stop the Sequence it is in.
class ForceSuccess extends Decorator:
	func tick(bb: Dictionary, dt: float) -> Status:
		var status := child.tick(bb, dt)
		if status == Status.RUNNING:
			return status
		child.reset()
		return Status.SUCCESS


## Runs the child up to count times (0 or less = forever), restarting it on each SUCCESS.
class Repeat extends Decorator:
	var _count: int
	var _done := 0

	func _init(count: int) -> void:
		_count = count

	func tick(bb: Dictionary, dt: float) -> Status:
		var status := child.tick(bb, dt)
		if status == Status.RUNNING:
			return status
		child.reset()
		if status == Status.FAILURE:
			_done = 0
			return status
		_done += 1
		if _count > 0 and _done >= _count:
			_done = 0
			return Status.SUCCESS
		return Status.RUNNING

	func reset() -> void:
		super()
		_done = 0


## Lets the child run once per interval, on the blackboard clock bb.time (BehaviorTree keeps
## it). reset() keeps the deadline on purpose: an agent that flickers between branches must
## not attack every time it re-enters.
class Cooldown extends Decorator:
	var _seconds: float
	var _ready_at := -INF

	func _init(seconds: float) -> void:
		_seconds = seconds

	func tick(bb: Dictionary, dt: float) -> Status:
		var now: float = bb.get("time", 0.0)
		if now < _ready_at:
			return Status.FAILURE
		var status := child.tick(bb, dt)
		if status != Status.RUNNING:
			child.reset()
		if status == Status.SUCCESS:
			_ready_at = now + _seconds
		return status


## Owns the root and the blackboard; keeps the clock that Cooldown reads.
class BehaviorTree extends RefCounted:
	var root: BTNode
	var bb: Dictionary

	func _init(root_node: BTNode, blackboard: Dictionary = {}) -> void:
		root = root_node
		bb = blackboard

	func tick(dt: float) -> Status:
		bb.time = bb.get("time", 0.0) + dt
		var status := root.tick(bb, dt)
		if status != Status.RUNNING:
			root.reset()
		return status


# --- Utility AI --------------------------------------------------------------------------

## Response curves: t in 0..1 in, 0..1 out. Normalize a raw fact with inverse_lerp01 first.
## Invert any curve with 1.0 - curve(t).
class Curves:
	## 0 at a, 1 at b; works with a > b (near = 1 for a distance).
	static func inverse_lerp01(x: float, a: float, b: float) -> float:
		if is_equal_approx(a, b):
			return 1.0 if x >= b else 0.0
		return clampf((x - a) / (b - a), 0.0, 1.0)

	static func linear(t: float) -> float:
		return clampf(t, 0.0, 1.0)

	## exponent > 1: low until t is high; exponent < 1: rises fast early.
	static func polynomial(t: float, exponent: float) -> float:
		return clampf(pow(clampf(t, 0.0, 1.0), exponent), 0.0, 1.0)

	static func quadratic(t: float) -> float:
		return polynomial(t, 2.0)

	## Steep near 1: "only care when nearly full or empty".
	static func exponential(t: float, k := 4.0) -> float:
		return clampf((exp(k * clampf(t, 0.0, 1.0)) - 1.0) / (exp(k) - 1.0), 0.0, 1.0)

	## Soft threshold crossing 0.5 at mid; k is the steepness.
	static func sigmoid(t: float, k := 8.0, mid := 0.5) -> float:
		return 1.0 / (1.0 + exp(-k * (clampf(t, 0.0, 1.0) - mid)))

	static func smooth(t: float) -> float:
		return smoothstep(0.0, 1.0, t)

	## Dave Mark's compensation factor: a product of many factors no longer sinks toward 0
	## just for having more factors, and an exact 0 still vetoes.
	static func compensate(product: float, count: int) -> float:
		if count <= 1:
			return clampf(product, 0.0, 1.0)
		var make_up := (1.0 - product) * (1.0 - 1.0 / count)
		return clampf(product + make_up * product, 0.0, 1.0)


## One fact through one curve, giving a 0..1 factor. Holds no per-tick state.
class Consideration extends RefCounted:
	var name: String
	var _fact: Callable   # func(bb: Dictionary) -> float
	var _curve: Callable  # func(t: float) -> float

	func _init(consideration_name: String, fact: Callable, curve: Callable) -> void:
		name = consideration_name
		_fact = fact
		_curve = curve

	func evaluate(bb: Dictionary) -> float:
		return clampf(_curve.call(_fact.call(bb)), 0.0, 1.0)


class UtilityAction extends RefCounted:
	var name: String
	var weight := 1.0
	var considerations: Array[Consideration] = []
	var behavior: BTNode  # optional subtree to run when chosen (hybrid)

	func _init(action_name: String, action_weight := 1.0, subtree: BTNode = null) -> void:
		name = action_name
		weight = action_weight
		behavior = subtree

	func with(consideration: Consideration) -> UtilityAction:
		considerations.append(consideration)
		return self

	func score(bb: Dictionary) -> float:
		var product := 1.0
		for consideration in considerations:
			product *= consideration.evaluate(bb)
		return weight * Curves.compensate(product, considerations.size()) if considerations else weight


## Scores every action and picks one. Both selectors skip non-positive scores before adding
## inertia or weights, and return null when nothing qualifies: the caller must cope.
class UtilityEvaluator extends RefCounted:
	var actions: Array[UtilityAction] = []
	var _current: UtilityAction
	var _weights := PackedFloat64Array()

	func add(action: UtilityAction) -> UtilityEvaluator:
		actions.append(action)
		return self

	## Argmax; the current action gets a small bonus so near-ties don't flip-flop.
	func select_best(bb: Dictionary, inertia := 0.05) -> UtilityAction:
		var best: UtilityAction = null
		var best_score := -INF
		for action in actions:
			var score := action.score(bb)
			if score <= 0.0:
				continue  # inertia must not revive a vetoed action
			if action == _current:
				score += inertia
			if score > best_score:
				best_score = score
				best = action
		_current = best
		return best

	## Picks in proportion to exp(score / temperature); higher temperature = more variety.
	## Subtracting the best score first keeps exp() from overflowing at small temperatures.
	func select_softmax(bb: Dictionary, rng: RandomNumberGenerator, temperature := 0.2) -> UtilityAction:
		_weights.resize(actions.size())
		var top := -INF
		for i in actions.size():
			_weights[i] = actions[i].score(bb)
			top = maxf(top, _weights[i])
		if top <= 0.0:
			_current = null
			return null
		var t := maxf(temperature, 1e-4)
		var total := 0.0
		var last := -1
		for i in _weights.size():
			_weights[i] = exp((_weights[i] - top) / t) if _weights[i] > 0.0 else 0.0
			total += _weights[i]
			if _weights[i] > 0.0:
				last = i
		var roll := rng.randf() * total
		_current = actions[last]  # covers rounding at the top of the range
		for i in _weights.size():
			if _weights[i] > 0.0:
				roll -= _weights[i]
				if roll < 0.0:
					_current = actions[i]
					break
		return _current


## Hybrid: a BT leaf that lets utility pick how to do something (which attack) and runs the
## winner's behavior subtree. Switching winners resets the old subtree.
class UtilitySelector extends Leaf:
	var _evaluator: UtilityEvaluator
	var _inertia: float
	var _running: UtilityAction

	func _init(evaluator: UtilityEvaluator, inertia := 0.05) -> void:
		_evaluator = evaluator
		_inertia = inertia

	func tick(bb: Dictionary, dt: float) -> Status:
		var choice := _evaluator.select_best(bb, _inertia)
		if choice != _running:
			reset()
			_running = choice
		if _running == null or _running.behavior == null:
			return Status.FAILURE
		var status := _running.behavior.tick(bb, dt)
		if status != Status.RUNNING:
			reset()  # the subtree may be entered again
		return status

	func reset() -> void:
		if _running and _running.behavior:
			_running.behavior.reset()
		_running = null
