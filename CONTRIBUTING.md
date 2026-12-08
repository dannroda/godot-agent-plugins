# Contributing

Issues and pull requests are welcome: a wrong engine fact, a pattern that misleads, a missing trap, or a new skill.

- One plugin per topic under `plugins/<name>/`, with `.claude-plugin/plugin.json`, `.antigravity-plugin/plugin.json` and `skills/<skill>/SKILL.md` (plus `references/` for the long parts). List a new plugin in `.claude-plugin/marketplace.json`.
- A skill's `description` says when to use it; keep `SKILL.md` short and move detail to `references/`.
- Skills must work in any agent: frontmatter with `name` and `description` only, and no agent-specific tool names, commands or file paths in the text. Say "ask the user", not the name of a tool.
- Engine facts must hold on the Godot versions the skill names. Say how you checked them (a project, a headless run, the docs page).
- Don't paste text or code from books, courses or other skills. Cite them by title, chapter and page.
- A skill that needs another one names it in the text and in the plugin's README, because agents can install skills one at a time.
- Run `claude plugin validate .`, `claude plugin validate plugins/<name>` and `agy plugin validate --strict plugins/<name>` before opening the PR. CI runs the same checks, plus the `test_*.py` files in each skill and a compile check of its `.gd` scripts (`scripts/check_gd_scripts.gd`).
- The `godot`, `disciplines`, `genres` and `workflows` plugins came from awesome-gamedev-agent-skills under Apache 2.0. Edit them like the rest, keep their `LICENSE` and `NOTICE`, and keep new files in them under Apache 2.0.
- Bump `version` in both `plugin.json` files (`.claude-plugin/plugin.json` and `.antigravity-plugin/plugin.json`) and the marketplace entry when a plugin's skills change, so installed copies update.
