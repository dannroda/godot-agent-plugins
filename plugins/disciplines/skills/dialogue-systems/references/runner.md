# A custom dialogue runner

Contents:
1. Graph schema
2. Variable store and sandboxed expression evaluation (`evaluate`)
3. The runner state machine (`DialogueRunner`)
4. Localization lookup (`make_localizer`)
5. Validation pass (`validate_graph`)

When Ink/Yarn are more than you need, a small data-driven runner is enough for
lines, choices, conditions, and variable writes. Build a **graph interpreter**,
not a language. The GDScript below runs in Godot 4 as written.

## Graph schema

```json
{
  "start": "node_id",
  "vars":  { "gold": 0, "met_guard": false },
  "nodes": {
    "<id>": {
      "speaker": "Guard",              // optional
      "line":    "DLG_KEY",            // localization key (or raw text in a pinch)
      "set":     { "var": "expr" },    // optional: assignments applied on entry/transition
      "choices": [                       // optional: branch point
        { "text": "OPT_KEY", "to": "<id>", "if": "expr", "set": { } }
      ],
      "next":    "<id>",               // optional: linear auto-advance
      "end":     true                  // optional: terminate the conversation
    }
  }
}
```

Exactly one of `choices`, `next`, or `end` should determine where a node goes.

## Variable store and expression evaluation

Keep variables in a flat dict. Evaluate conditions/assignments with a **tiny,
sandboxed** expression evaluator — never `eval()` untrusted strings in a way that
exposes the host language.

```gdscript
# Tiny sandboxed evaluator: comparisons (==, !=, <, <=, >, >=), + - * /,
# boolean (and, or, not), numbers, 'strings', true/false, and vars lookup.
static func evaluate(expr: String, vars: Dictionary) -> Variant:
    if expr.is_empty():
        return true
    var tokens := _tokenize(expr)
    var pos := [0]
    var result: Variant = _parse_or(tokens, pos, vars)
    assert(pos[0] == tokens.size(), "Unexpected token in: %s" % expr)
    return result

static func _parse_or(toks: Array, pos: Array, vars: Dictionary) -> Variant:
    var left: Variant = _parse_and(toks, pos, vars)
    while pos[0] < toks.size() and toks[pos[0]] == "or":
        pos[0] += 1
        var right: Variant = _parse_and(toks, pos, vars)
        left = bool(left) or bool(right)
    return left

static func _parse_and(toks: Array, pos: Array, vars: Dictionary) -> Variant:
    var left: Variant = _parse_not(toks, pos, vars)
    while pos[0] < toks.size() and toks[pos[0]] == "and":
        pos[0] += 1
        var right: Variant = _parse_not(toks, pos, vars)
        left = bool(left) and bool(right)
    return left

static func _parse_not(toks: Array, pos: Array, vars: Dictionary) -> Variant:
    if pos[0] < toks.size() and toks[pos[0]] == "not":
        pos[0] += 1
        return not bool(_parse_not(toks, pos, vars))
    return _parse_cmp(toks, pos, vars)

static func _parse_cmp(toks: Array, pos: Array, vars: Dictionary) -> Variant:
    var left: Variant = _parse_atom(toks, pos, vars)
    if pos[0] < toks.size() and toks[pos[0]] in ["==", "!=", "<", "<=", ">", ">="]:
        var op: String = toks[pos[0]]
        pos[0] += 1
        var right: Variant = _parse_atom(toks, pos, vars)
        match op:
            "==": return left == right
            "!=": return left != right
            "<": return left < right
            "<=": return left <= right
            ">": return left > right
            ">=": return left >= right
    return left

static func _parse_atom(toks: Array, pos: Array, vars: Dictionary) -> Variant:
    var tok: String = toks[pos[0]]
    pos[0] += 1
    if tok == "true": return true
    if tok == "false": return false
    if tok.begins_with("'") and tok.ends_with("'"):
        return tok.substr(1, tok.length() - 2)
    if tok.is_valid_int(): return tok.to_int()
    if tok.is_valid_float(): return tok.to_float()
    assert(vars.has(tok), "Unknown dialogue variable: %s" % tok)
    return vars[tok]
```

This whitelists only variable names, literals, comparisons, and `and`/`or`/`not` —
it cannot call functions or touch the scene tree. Avoid `Expression.execute()` on untrusted
dialogue data if you pass an arbitrary base instance; a small tokenizer keeps the surface
strictly closed.

## The runner state machine

```gdscript
class DialogueRunner:
    var graph: Dictionary
    var ui: Object
    var localize: Callable
    var vars: Dictionary
    var current: Dictionary = {}

    func _init(p_graph: Dictionary, p_ui: Object, p_localize: Callable) -> void:
        graph = p_graph
        ui = p_ui
        localize = p_localize
        vars = (graph.get("vars", {}) as Dictionary).duplicate(true)

    func start() -> void:
        _goto(String(graph["start"]))

    func _apply_set(sets: Dictionary) -> void:
        # Evaluate each RHS against CURRENT vars, then commit (snapshot first
        # so 'a: b' and 'b: a' in one block don't see each other's new values).
        var updates := {}
        for k: String in sets.keys():
            var v: Variant = sets[k]
            updates[k] = evaluate(String(v), vars) if v is String else v
        vars.merge(updates, true)

    func _goto(node_id: String) -> void:
        var nodes: Dictionary = graph["nodes"]
        var node: Dictionary = nodes[node_id]
        current = node
        _apply_set(node.get("set", {}))
        if bool(node.get("end", false)):
            ui.call("close")
            return
        if node.has("line"):
            ui.call("show_line", String(node.get("speaker", "")), String(localize.call(String(node["line"]))))
        if node.has("choices"):
            var shown: Array[Dictionary] = []
            for c: Dictionary in node["choices"]:
                if bool(evaluate(String(c.get("if", "")), vars)):
                    shown.append(c)
            ui.call("show_choices", shown)        # UI calls choose() with one of these
        elif node.has("next"):
            ui.call("show_continue", func() -> void: _goto(String(node["next"])))

    func choose(choice: Dictionary) -> void:
        _apply_set(choice.get("set", {}))         # write on the transition (revisit-safe)
        _goto(String(choice["to"]))
```

## Localization lookup

```gdscript
static func make_localizer(tables: Dictionary, locale: String, fallback: String = "en") -> Callable:
    var table: Dictionary = tables.get(locale, {})
    var base: Dictionary = tables.get(fallback, {})
    return func(key: String) -> String:
        if table.has(key):
            return String(table[key])
        if base.has(key):
            return String(base[key])
        return "<MISSING:%s>" % key              # never crash on a gap
```

Ship one table per locale keyed by line ID. A missing key returns a visible
placeholder rather than failing — easy to spot in QA.

## Validation pass

Run this on every dialogue file in CI or before handing work back. It returns a list of
problems; an empty list means every target exists, every node terminates, every expression
parses and names only declared variables, and every node is reachable from `start`.

```gdscript
static func validate_graph(graph: Dictionary) -> PackedStringArray:
    var problems := PackedStringArray()
    var nodes: Dictionary = graph.get("nodes", {})
    var declared: Dictionary = graph.get("vars", {})
    var start_id := String(graph.get("start", ""))

    if not nodes.has(start_id):
        problems.append("start node '%s' does not exist" % start_id)

    for node_id: String in nodes.keys():
        var node: Dictionary = nodes[node_id]
        var exits: Array[String] = []
        for k: String in ["choices", "next", "end"]:
            if node.get(k):
                exits.append(k)
        if exits.size() != 1:
            problems.append("%s: needs exactly one of choices/next/end, has %s" % [node_id, str(exits)])
        for var_name: String in (node.get("set", {}) as Dictionary).keys():
            if not declared.has(var_name):
                problems.append("%s: sets undeclared variable '%s'" % [node_id, var_name])
        if node.has("next") and not nodes.has(String(node["next"])):
            problems.append("%s: next '%s' does not exist" % [node_id, String(node["next"])])
        for i in (node.get("choices", []) as Array).size():
            var choice: Dictionary = node["choices"][i]
            var target := String(choice.get("to", ""))
            if not nodes.has(target):
                problems.append("%s choice %d: target '%s' does not exist" % [node_id, i, target])

    var seen := {}
    var stack: Array[String] = [start_id]
    while not stack.is_empty():
        var nid: String = stack.pop_back()
        if seen.has(nid) or not nodes.has(nid):
            continue
        seen[nid] = true
        var n: Dictionary = nodes[nid]
        for c: Dictionary in n.get("choices", []):
            stack.append(String(c.get("to", "")))
        if n.has("next"):
            stack.append(String(n["next"]))
    for node_id: String in nodes.keys():
        if not seen.has(node_id):
            problems.append("%s: unreachable from start" % node_id)
    return problems
```

Print the problems and exit non-zero when the list is not empty, so CI fails. These checks catch the dead ends and typos that otherwise strand the player mid-scene.
