extends SceneTree
## Lifecycle tests for behavior_ai.gd. Run from any project:
##   godot --headless --path PROJECT --script /path/to/test_behavior_ai.gd
## Prints one line per failure and exits 1 if any.

var AI: GDScript
var failed := 0


## Counts ticks and resets, so lifecycle bugs show up as numbers.
class Probe extends RefCounted:
	var ticks := 0
	var resets := 0
	var after: int
	var end: int

	func _init(ticks_to_finish: int, end_status: int) -> void:
		after = ticks_to_finish
		end = end_status


func _initialize() -> void:
	AI = load((get_script() as Script).resource_path.get_base_dir().path_join("behavior_ai.gd"))
	_test_lost_guard_aborts_action()
	_test_wait_takes_full_time_twice()
	_test_cooldown_survives_abort()
	_test_reactive_selector_preempts()
	_test_parallel_require_all()
	_test_utility()
	print("Results: %d failed" % failed)
	quit(1 if failed > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL: ", what)


## A leaf backed by a Probe; built from a subclass of the runtime's Leaf at run time.
func _probe(after: int, end: int = -1) -> RefCounted:
	var leaf_script := GDScript.new()
	leaf_script.source_code = """extends "%s".Leaf
var probe
func tick(_bb: Dictionary, _dt: float) -> int:
	probe.ticks += 1
	return probe.end if probe.ticks >= probe.after else 2
func reset() -> void:
	probe.ticks = 0
	probe.resets += 1
""" % AI.resource_path
	leaf_script.reload()
	var leaf: RefCounted = leaf_script.new()
	leaf.probe = Probe.new(after, AI.Status.SUCCESS if end == -1 else end)
	return leaf


func _test_lost_guard_aborts_action() -> void:
	var bb := {"sees": true}
	var chase := _probe(3)
	var guard: RefCounted = AI.Condition.new(func(b: Dictionary) -> bool: return b.sees)
	var sequence: RefCounted = AI.ReactiveSequence.new().add(guard).add(chase)
	_check(sequence.tick(bb, 0.1) == AI.Status.RUNNING, "chase runs while the guard holds")
	bb.sees = false
	_check(sequence.tick(bb, 0.1) == AI.Status.FAILURE, "lost guard fails the sequence")
	_check(chase.probe.ticks == 0 and chase.probe.resets == 1, "lost guard resets the running chase")


func _test_wait_takes_full_time_twice() -> void:
	var tree: RefCounted = AI.BehaviorTree.new(AI.Sequence.new().add(AI.Wait.new(0.3)))
	for run in 2:
		var ticks := 1
		while tree.tick(0.1) == AI.Status.RUNNING:
			ticks += 1
		_check(ticks == 3, "Wait(0.3) at dt 0.1 takes 3 ticks on run %d, took %d" % [run + 1, ticks])


func _test_cooldown_survives_abort() -> void:
	var attack := _probe(1)
	var cooldown: RefCounted = AI.Cooldown.new(1.0).wrap(attack)
	var tree: RefCounted = AI.BehaviorTree.new(cooldown)
	_check(tree.tick(0.1) == AI.Status.SUCCESS, "first attack goes through")
	cooldown.reset()  # the branch is aborted
	_check(tree.tick(0.1) == AI.Status.FAILURE, "cooldown still blocks after an abort")
	for i in 10:
		tree.tick(0.1)
	_check(attack.probe.resets >= 2, "attack runs again once the cooldown ends")


func _test_reactive_selector_preempts() -> void:
	var bb := {"alarm": false}
	var patrol := _probe(100)
	var alarm: RefCounted = AI.Condition.new(func(b: Dictionary) -> bool: return b.alarm)
	var root: RefCounted = AI.ReactiveSelector.new().add(alarm).add(patrol)
	_check(root.tick(bb, 0.1) == AI.Status.RUNNING, "patrol runs without an alarm")
	bb.alarm = true
	_check(root.tick(bb, 0.1) == AI.Status.SUCCESS and patrol.probe.resets == 1, "alarm preempts and resets patrol")


func _test_parallel_require_all() -> void:
	var fast := _probe(1)
	var slow := _probe(3)
	var parallel: RefCounted = AI.Parallel.new(AI.Policy.REQUIRE_ALL, AI.Policy.REQUIRE_ONE).add(fast).add(slow)
	var bb := {}
	_check(parallel.tick(bb, 0.1) == AI.Status.RUNNING, "parallel runs until all finish")
	parallel.tick(bb, 0.1)
	_check(parallel.tick(bb, 0.1) == AI.Status.SUCCESS, "REQUIRE_ALL succeeds once the slow child does")
	_check(fast.probe.resets >= 1 and fast.probe.ticks == 0, "a finished child isn't restarted")


func _test_utility() -> void:
	var curves: GDScript = AI.Curves
	_check(curves.compensate(0.0, 3) == 0.0, "compensation keeps a 0 as a veto")
	_check(curves.compensate(pow(0.8, 5), 5) > 0.5, "compensation lifts five factors of 0.8 from 0.33")
	_check(curves.inverse_lerp01(2.0, 20.0, 2.0) == 1.0, "inverse_lerp01 handles a > b")
	var near: RefCounted = AI.Consideration.new("near", func(b: Dictionary) -> float: return b.near, curves.linear)
	var melee: RefCounted = AI.UtilityAction.new("melee").with(near)
	var ranged: RefCounted = AI.UtilityAction.new("ranged", 0.5)
	var brain: RefCounted = AI.UtilityEvaluator.new().add(melee).add(ranged)
	_check(brain.select_best({"near": 1.0}) == melee, "argmax picks the best")
	_check(brain.select_best({"near": 0.47}) == melee, "inertia keeps a near-tie")
	_check(brain.select_best({"near": 0.0}) == ranged, "a vetoed action loses")
	var empty: RefCounted = AI.UtilityEvaluator.new().add(AI.UtilityAction.new("none", 0.0))
	_check(empty.select_best({}) == null, "nothing qualifies: null")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	_check(brain.select_softmax({"near": 1.0}, rng, 0.001) == melee, "softmax at a tiny temperature doesn't overflow")
