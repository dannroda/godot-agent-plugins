---
name: "godot-constraints"
description: "Use when setting up written rules for a Godot 4 project that people and coding agents read before changing it: a constraints folder with a core file (scene coupling, typing, exports and @tool, shared Resources, signals, await, Git hygiene) and domain files for UI and input, audio and presentation, and physics and performance, each rule with what to do instead, why, and a check that runs. Also when an agent keeps repeating the same mistake in a project, or a team wants its review rules written down."
---

# Project constraints for Godot 4

A review finds a mistake after it's written. A constraints file in the project is read before: each rule names a fragile pattern, the built-in Godot or Git alternative, and why, and each file ends with checks that can be run. This skill installs a starting set and adapts it to the project. The engine APIs the templates name were checked on Godot 4.7.2.

Related: `godot-code-review` holds the same rules as a review checklist; the checks come from `godot-strict-checks`, `godot-deslop`, `godot-code-review`, `godot-nodes-scenes` (in the `godot` plugin), `godot-performance` and `godot-localization`.

## Install

1. **Ask before adding files.** Constraints are project policy; the user decides they want them, and where (`docs/constraints/` by default).
2. **Pick the files.** Always `README.md` (the index) and `core.md` from `assets/constraints/`. Add `ui-input.md` if the game has menus or text, `audio-presentation.md` if it has sound, shaders or tweens, `physics-performance.md` if it uses physics or has many entities. Remove rows for files you leave out from the index's table.
3. **Adapt, don't paste.** Read the project first and change rules that don't fit:
   - A jam or prototype: drop rule 6 of `core.md` (tunable values) and the Git section if one person works alone; keep the rest.
   - A project that already decided something different on purpose (a deliberate global state autoload, a C# project): edit or delete the rule and say why in it. A rule the project breaks everywhere only teaches people to ignore the file.
   - Rules for something the project doesn't have (no `RigidBody`, no translation): delete them.
4. **Point the agent at the index.** Add one line to the instructions file the project's agents read at the start (whatever the project uses: `AGENTS.md`, a rules file): "Before changing the project, read `docs/constraints/README.md` and the files it routes to."
5. **Make the checks real.** Set the strict warning levels from `godot-strict-checks` in `project.godot`, copy or reference the check scripts, and run them in CI. A verification line nobody runs is a wish.

## Writing a new rule

Add one when the same mistake shows up twice, in review or from an agent. The format:

```markdown
N. **Forbidden:** the concrete pattern, with code if it helps (`body.name == "Player"`).
   - *Instead:* the built-in alternative, specific enough to apply without asking.
   - *Why:* what breaks, and for whom.
```

- Forbid a pattern, not a design. "Never use autoloads" is a design opinion; "gameplay state in an autoload" is a pattern with a failure.
- Name the alternative in Godot's own terms, and check that it exists in the project's Godot version (the class reference, or `ClassDB.class_has_method()` in a headless script).
- Add a verification line if there's a way to check it, best a command.
- Keep each file short enough to read before every task: about fifteen rules. Past that, split by domain and add a row to the index.

## Changing or retiring rules

- Change a rule in its own commit with the reason, so `git log` on the file explains it.
- Delete rules the checks now enforce automatically and that nobody breaks anymore; keep the check.
- When a rule and a skill disagree, the project's file wins for that project: it was written for it. Report real engine mistakes in either.
