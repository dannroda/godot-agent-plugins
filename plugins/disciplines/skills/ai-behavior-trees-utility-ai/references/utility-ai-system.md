# Utility AI system: curves, considerations, evaluator

Contents:
1. Response-curve library (`Curves`, including `compensate`)
2. Considerations
3. Scored actions and the compensation factor
4. The evaluator: argmax with hysteresis, softmax

Utility AI turns "which action do I want most right now?" into arithmetic: describe each
candidate action with a few considerations, map each raw fact through a response curve to 0..1,
combine them into a score, and select. The code is in `scripts/behavior_ai.gd`, next to the
behavior tree; `UtilityAction.behavior` holds an optional BT subtree for hybrids.

Golden rule: **every consideration outputs 0..1.** Mixing ranges (one 0..1, one 0..100) lets the
big one dominate and makes weights meaningless.

## 1. Response-curve library

Curves shape how a fact turns into desire. `t` is a 0..1 input (normalize a raw fact with
`inverse_lerp01` first); every output is 0..1. All are static functions on `BehaviorAI.Curves`.

| Curve | Shape | Use for |
|-------|-------|---------|
| `inverse_lerp01(x, a, b)` | 0 at `a`, 1 at `b`, works with `a > b` | normalizing a raw fact (distance 20 → 0, 2 → 1) |
| `linear(t)` | straight | proportional wants |
| `polynomial(t, e)`, `quadratic(t)` | low until `t` is high (`e > 1`), fast early (`e < 1`) | "only matters at the extreme" |
| `exponential(t, k = 4)` | steep near 1 | "only care when nearly full or empty" |
| `sigmoid(t, k = 8, mid = 0.5)` | S-curve crossing 0.5 at `mid` | a soft threshold (flee once health is under ~40 %) |
| `smooth(t)` | `smoothstep`, flat at both ends | a gentle default threshold |
| `compensate(product, count)` | see section 3 | combining factors |

Invert any curve with `1.0 - curve(t)`: desire to heal rises as health falls.

## 2. Considerations: one fact, one curve

A `Consideration` binds a fact reader to a curve and yields a 0..1 factor. Build them once and
reuse them; they hold no per-tick state. Both arguments are `Callable`s, so pass a lambda or a
static function such as `AI.Curves.smooth`.

```gdscript
const AI := preload("res://ai/behavior_ai.gd")  # where you copied it

var proximity := AI.Consideration.new("proximity",
	func(bb: Dictionary) -> float: return AI.Curves.inverse_lerp01(bb.dist_to_player, 20.0, 2.0),
	AI.Curves.smooth)

var my_health := AI.Consideration.new("my_health",
	func(bb: Dictionary) -> float: return bb.health01,
	func(t: float) -> float: return AI.Curves.sigmoid(t, 8.0, 0.35))   # low health -> low desire
```

## 3. Scored actions and the compensation factor

A `UtilityAction` scores as its weight times the combined considerations. An exact 0 vetoes the
action; near 0 is only a low preference. Plain multiplication punishes actions with more
considerations: five factors of 0.8 give 0.33. Dave Mark's compensation factor adds back part of
what each extra factor removed (five factors of 0.8 come out at about 0.5) and keeps 0 at 0:

```gdscript
static func compensate(product: float, count: int) -> float:
	if count <= 1:
		return clampf(product, 0.0, 1.0)
	var make_up := (1.0 - product) * (1.0 - 1.0 / count)
	return clampf(product + make_up * product, 0.0, 1.0)
```

```gdscript
var attack := AI.UtilityAction.new("attack", 1.2).with(proximity).with(my_health)
```

## 4. The evaluator: scoring and selection

`UtilityEvaluator` scores every action and picks one:

- `select_best(bb, inertia = 0.05)`: argmax, with a small bonus for the action already chosen
  (hysteresis) so agents commit instead of flip-flopping on near-ties.
- `select_softmax(bb, rng, temperature = 0.2)`: picks in proportion to
  `exp(score / temperature)`; higher temperature means more variety without silly picks. Pass a
  seeded `RandomNumberGenerator` so a replay makes the same choices.

Both skip actions whose raw score is 0 or less before adding inertia or weights, so inertia can't
revive a vetoed action. If nothing qualifies, they clear the current action and return `null`;
the caller must handle that. Softmax subtracts the best score before `exp()`: with a small
temperature `exp(score / 0.001)` overflows to infinity and the roll stops working.

Usage: score on every decision step, then run the winner's `behavior` (hybrid) or call its
handler. Draw each action's live score as a debug bar while tuning: utility bugs are almost always
a mis-shaped curve or an un-normalized fact, and both are obvious on screen.
