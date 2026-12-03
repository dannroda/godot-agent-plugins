# What to test, and how to make it testable

The runner in `SKILL.md` gives a real exit code. This file covers the tests themselves: what is worth testing in a game, and how to write code so a test can reach it without a window, real time or luck. The rules, randomness, signal and input snippets were run in this runner, headless, on Godot 4.7.2; the door and save snippets stand for your own classes.

## Test the rules, not the nodes

The cheapest test needs no scene tree. Keep game rules (damage, inventory, scoring, wave tables) in a `RefCounted` or a static function, and let the node only forward input and show the result (`godot-architecture` covers the split):

```gdscript
# res://combat/damage.gd
class_name Damage

static func apply(hp: int, amount: int, armor: int) -> int:
	return maxi(hp - maxi(amount - armor, 1), 0)
```

```gdscript
func test_armor_never_blocks_everything() -> bool:
	assert_eq(Damage.apply(10, 3, 5), 9, "minimum 1 damage")
	assert_eq(Damage.apply(1, 50, 0), 0, "hp floors at 0")
	return true
```

Hundreds of these run in well under a second. Save scene tests for what only the scene can show.

## Make randomness and time inputs

- **Random:** pass a `RandomNumberGenerator` in, instead of calling `randi()`. The test gives it a fixed `seed`; the game gives it a random one.

```gdscript
static func roll_loot(table: Array[String], rng: RandomNumberGenerator) -> String:
	return table[rng.randi_range(0, table.size() - 1)]

func test_loot_is_repeatable() -> bool:
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 42
	b.seed = 42
	assert_eq(roll_loot(["a", "b", "c"], a), roll_loot(["a", "b", "c"], b), "same seed, same loot")
	return true
```

- **Time:** give logic a `tick(delta)` method and call it from `_process`. The test calls `tick(0.5)` four times instead of waiting two real seconds. Reserve real `await` on timers for testing the `Timer` wiring itself.

## Scene tests

Instantiate, add to `root`, let a frame run so `_ready` has fired, act, check, free:

```gdscript
func test_door_opens_with_key() -> bool:
	var door := (load("res://world/door.tscn") as PackedScene).instantiate() as Door
	root.add_child(door)
	await process_frame
	door.use(Inventory.with_items(["key"]))
	assert_eq(door.is_open, true, "door opens with key")
	door.queue_free()
	await process_frame
	return true
```

Free what the test creates, then check nothing leaked: compare `Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)` before and after the whole suite.

## Signals

Record emissions with a lambda that appends to an array (a lambda can't reassign a captured local, but it can change an array):

```gdscript
func test_died_emits_once() -> bool:
	var health := HealthComponent.new()
	var calls: Array = []
	health.died.connect(func() -> void: calls.append(true))
	health.take_damage(999)
	health.take_damage(999)
	assert_eq(calls.size(), 1, "died emitted once")
	health.free()
	return true
```

Check the count, not only that it fired: emitting twice is a common bug (`godot-code-review`).

## Input

Press actions in code, then let the frames run:

```gdscript
Input.action_press(&"jump")
await physics_frame
await physics_frame
Input.action_release(&"jump")
```

`Input.parse_input_event()` sends a full `InputEvent` (a key, a mouse click at a position) through `_input` and the GUI, for testing controls rather than gameplay.

## Saves

Round-trip in a scratch folder under `user://`, never over the player's real save:

```gdscript
const DIR := "user://test_saves"

func test_save_round_trip() -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var state := {"level": 3, "coins": 120}
	SaveGame.write(DIR + "/slot1.json", state)
	assert_eq(SaveGame.read(DIR + "/slot1.json"), state, "round trip")
	DirAccess.remove_absolute(DIR + "/slot1.json")
	return true
```

Also test loading a save from the previous version of the game (keep one as a fixture), and loading a truncated file: it must fail cleanly, not crash (`godot-data-driven`).

## What's worth a test in a game

- Every bug you fix: a test that failed before the fix.
- Rules with numbers: damage, economy, progression curves, wave tables.
- Anything that saves, loads or migrates.
- State machines: each allowed transition, and that forbidden ones are refused.
- Not worth it: that a sprite looks right (use `godot-visual-test`), or that a tuned value feels good (playtest it).

## Frameworks

The runner in `SKILL.md` needs no addon. When a project has hundreds of tests, wants test doubles (mocks, spies) or an editor panel, the GUT and GdUnit4 addons provide them. Check that the addon's release supports your exact Godot version before installing, and keep the CI exit-code check from `SKILL.md`: verify a broken test turns the job red.

### GdUnit4

Names below were checked against the GdUnit4 6.2.3 sources.

- **Running it:** `addons/gdUnit4/runtest.sh --godot_binary "$(which godot)" -a res://test` (or `runtest.cmd` on Windows). It refuses to run under `--headless` unless you add `--ignoreHeadlessMode`, because input simulation needs a display; in CI without one, use Xvfb or accept that input tests are skipped. Check the exit code the same way: break a test and see the job fail.
- **Structure:** suites extend `GdUnitTestSuite`; tests are `test_*` methods. Create what a test changes in `before_test()` and drop it in `after_test()`; `before()` runs once per suite, so keep only read-only fixtures there. Permutations go in one test with a `test_parameters` argument, or a fuzzer (`Fuzzers.rangei(...)`), instead of copies of the method.
- **Freeing:** wrap every `Node` or `Object` the test creates in `auto_free()`, and run scenes through `scene_runner("res://….tscn")`, not `add_child()`. GdUnit4 reports orphan nodes per test; treat them as failures.
- **Loaded Resources:** the same cache rule as the game: `duplicate(true)` a loaded `.tres` before changing it, or one test changes the next.
- **Input and time:** drive input through the runner (`simulate_action_press()`/`simulate_action_release()`, `simulate_key_pressed()`), release what you press, and wait with `await runner.simulate_frames(n)`, `await_func()` or `await_signal()`, never `OS.delay_msec()` or real timers. Every GdUnit4 call that waits must be awaited, or the test ends before it checks anything.
- **Signals:** call `monitor_signals(obj)` before the action that emits, then `await assert_signal(obj).is_emitted("died")`; a signal emitted before monitoring is lost.
- **Assertions:** `assert_int()`, `assert_float(...).is_equal_approx(expected, tolerance)` for computed floats, `assert_str()`, `assert_array()`, and not GDScript's `assert()`, which stops the run with no report. Mocks and spies (`mock()`, `spy()`, `verify()`) are created fresh in each test.
