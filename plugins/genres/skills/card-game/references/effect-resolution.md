# Card effect resolution and structure (depth)

Detail behind `SKILL.md` in GDScript. Models how card effects resolve, how
triggers stack, and how deck construction shapes the game.

Contents:
1. Effects as data and an interpreter
2. The resolution queue or stack
3. Triggers and keywords
4. Targeting
5. Deckbuilder versus constructed
6. Shuffle fairness and per-engine RNG calls
7. Mana and resource curves

## 1. Effects as data + an interpreter

Define a small vocabulary of **operations**; every card is a list of them. Adding a card means
adding data, not code. This keeps cards testable and prevents per-card spaghetti.

```gdscript
# A handful of ops cover most card games. Extend deliberately.
var ops: Dictionary = {
    "damage":   func(fx: Dictionary, ctx: Dictionary) -> void: deal_damage(ctx["target"], int(fx["amount"])),
    "heal":     func(fx: Dictionary, ctx: Dictionary) -> void: heal(ctx["target"], int(fx["amount"])),
    "draw":     func(fx: Dictionary, ctx: Dictionary) -> void: draw(ctx["owner"], int(fx["amount"])),
    "gain_res": func(fx: Dictionary, ctx: Dictionary) -> void: add_resource(ctx["owner"], int(fx["amount"])),
    "summon":   func(fx: Dictionary, ctx: Dictionary) -> void: summon(ctx["owner"], StringName(fx["unit_id"])),
    "buff":     func(fx: Dictionary, ctx: Dictionary) -> void: add_modifier(ctx["target"], fx["mod"]),
    "destroy":  func(fx: Dictionary, ctx: Dictionary) -> void: move_to_discard(ctx["target"]),
}

func resolve_effect(fx: Dictionary, ctx: Dictionary) -> void:
    var fn: Callable = ops[String(fx["op"])]
    fn.call(fx, ctx)
```

## 2. The resolution queue / stack

When effects can trigger other effects (e.g. "when a creature dies, draw a card"), resolve
through an explicit structure so order is deterministic:

- **Queue (FIFO):** effects resolve in the order they were added. Intuitive for simple games.
- **Stack (LIFO):** the most recently added effect resolves first — this is how trading card
  games model "responses" (the last thing said happens first). Choose one and document it.

```gdscript
# Stack model: pushing during resolution lets responses resolve first.
var stack: Array[Dictionary] = []
const MAX_PUSHES := 100                  # per player action; stops A-triggers-B-triggers-A loops

func push_effect(fx: Dictionary, ctx: Dictionary) -> void:
    stack.append({"fx": fx, "ctx": ctx})

func resolve_stack() -> void:
    var pushes := 0
    while not stack.is_empty():
        var item: Dictionary = stack.pop_back()    # LIFO: last in resolves first
        resolve_effect(item["fx"], item["ctx"])    # may push more (triggers)
        pushes += 1
        if pushes > MAX_PUSHES:
            stack.clear()
            push_warning("trigger loop stopped")
            break
```

Decide simultaneity rules up front: when several triggers fire at once, order them by a fixed
rule (active player first, then by timestamp) so outcomes are reproducible.

## 3. Triggers and keywords

- **Triggers:** "when X happens, do Y" (on-play, on-death, on-draw, start/end of turn). Register
  listeners by event; when the event fires, push the triggered effects onto the queue/stack.
- **Keywords:** named, reusable abilities (e.g. taunt/guard, lifesteal, poison/DoT, shield).
  Implement each once as a modifier or trigger and tag cards with it — never re-implement per card.

```gdscript
# Event bus: triggers subscribe; effects fire when the event is published.
signal card_event(kind: StringName, payload: Dictionary)

func _on_creature_died(ev: Dictionary) -> void:
    for t: Dictionary in triggers_for(&"on_death", ev):
        push_effect(t, ctx_for(t, ev))
```

## 4. Targeting

- Resolve targets at the moment of resolution (or at play, per your rules) and **validate** them
  — a target may have left the zone or died before the effect resolves; define "fizzle" behavior.
- Make playing a card **atomic**: validate cost + legal targets first, then pay and commit. A
  cancelled or illegal play must leave zones exactly as they were.

## 5. Deckbuilder vs. constructed

| | Constructed (TCG/CCG) | Deckbuilder (in-run) |
|---|---|---|
| Deck built | Before the game, from a collection | During play (draft/buy cards) |
| Variance | Mulligans, draw order | Reshuffle of a growing deck each "shuffle" |
| Power growth | Fixed deck | Deck thins/grows; combos emerge mid-run |
| Persistence | Collection + decklists | Run state plus a profile of unlocks |

In a roguelike deckbuilder, the deck *is* the build: adding/removing cards mid-run is the core
progression. Keep run state separate from any meta-collection (see `save-systems`); the run
map (paths of fights, elites, shops, rests, events) and post-win difficulty ladders work as in
any roguelite, but the deck itself is the character sheet.

## 6. Shuffle fairness and consistency

- Use a correct **Fisher–Yates** shuffle. Two common hand-rolled versions are biased: sorting
  with a random *comparator* (`sort(cmp=random)`), and swapping each index with any index
  `0..n-1` instead of `0..i`. Both make some deck orders more likely than others.
- Watch the range convention of the RNG call you use (table below). Picking `j` from `0..i-1`
  instead of `0..i` gives Sattolo's algorithm, which never leaves a card in place: also biased.
- Seed the RNG if you want reproducible runs, replays, or deterministic undo, and save the
  generator's **state** (not just the seed) with the run so a reload continues the same sequence.
- A small-state PRNG cannot reach every order of a large deck (52 cards have about 2^226
  orderings; a 64-bit state reaches at most 2^64). That is fine for games; it only matters if you
  promise "every shuffle equally likely" for money or tournaments.
- For digital games, players perceive true-random as "streaky". Some games use a *pity* /
  smoothing system (e.g. bound how long before a needed resource appears). Decide intentionally;
  document it so balance math accounts for it.

```gdscript
func shuffle_cards(cards: Array, rng: RandomNumberGenerator) -> void:   # Fisher-Yates
    for i in range(cards.size() - 1, 0, -1):
        var j := rng.randi_range(0, i)           # j in 0..i, both ends included
        var tmp: Variant = cards[i]
        cards[i] = cards[j]
        cards[j] = tmp
```

| Engine | Seedable generator | Integer in `0..i` inclusive | Built-in shuffle |
|--------|--------------------|-----------------------------|------------------|
| Godot 4.7 | `RandomNumberGenerator` (`seed`, `state`) | `rng.randi_range(0, i)` | `Array.shuffle()` uses the **global** seed, not your instance |

The global `randi()` is one shared generator; anything else that calls it (particles, AI)
consumes values and breaks replay. Give the deck its own generator instance.

## 7. Mana / resource curves

- The **resource curve** (how much you can spend by turn N) paces power. Cheap cards early,
  expensive payoffs later.
- A deck's **cost distribution** (its "curve") determines consistency: too top-heavy and you
  can't act early; too cheap and you run out of gas. Balance card power against cost so a
  higher cost reliably buys more impact, with rarer cards bending the rule.
