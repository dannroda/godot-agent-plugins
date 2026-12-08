# Godot Agent plugins

Skills for coding agents working on Godot 4 games. They come from the [Godot Agent Harness](https://github.com/dannroda/godot-agent) project. Each one is a plain `SKILL.md` in the [Agent Skills](https://agentskills.io) format, so they work in Codex, Cursor, Gemini CLI, OpenCode, Claude Code and other agents that read that format.

| Plugin | Skills | For |
|---|---|---|
| `gdscript` | `godot-architecture`, `godot-communication`, `godot-patterns`, `godot-data-driven`, `godot-code-review`, `godot-deslop`, `godot-strict-checks`, `godot-constraints` | Designing and reviewing GDScript: where code and data live, signals and autoloads, state machines, components, pools, commands, Resources, saves and mods, a review checklist, cutting generated-code slop, parser settings that reject made-up APIs, and written project rules agents read before editing. |
| `shaders` | `godot-shader-techniques` | Non-trivial Godot 4.6+ shaders: spaces and matrices, custom `light()`, color spaces, normal maps, procedural shapes, vertex effects, post-processing and ray marching. |
| `gdextension` | `gdextension-cpp`, `gdextension-build`, `gdextension-debug`, `gdextension-wrap-library` | C++ GDExtensions with godot-cpp 10: bindings, builds and exports for each platform, crashes and leaks, and wrapping C or C++ libraries. Tested headless, never in the open editor. |
| `blender` | `blender-scripting`, `blender-to-godot` | Build and check assets with headless Blender 5 Python, then bring them to Godot with the right axes, collisions, materials and animations. |
| `godot-video` | `godot-capture`, `godot-trailer`, `game-music`, `trailer-music`, `godot-gdd`, `godot-gamedev` | Videos from real footage of your game: repeatable capture, trailers with structured prompt and cue analysis, simple generated music, design document checks and explainers, and development films. Needs only Godot, ffmpeg and Python. |
| `godot-testing` | `godot-visual-test`, `godot-performance`, `godot-import-check` | Check the game: screenshot tests against approved images, before and after performance comparisons, and import settings that cost memory, size or quality. |

Four more plugins cover the basics. They started as a copy of [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) (Apache 2.0, commit `93d39af`) and are maintained here now; each keeps its `LICENSE` and `NOTICE`.

| Plugin | Skills | For |
|---|---|---|
| `godot` | `godot-gdscript`, `godot-nodes-scenes`, `godot-signals-groups`, `godot-2d-movement`, `godot-tilemap`, `godot-physics`, `godot-ui-control`, `godot-animation`, `godot-shaders`, `godot-3d-essentials`, `godot-resources`, `godot-audio`, `godot-multiplayer`, `godot-export`, `godot-csharp`, `godot-gdscript-headless-testing`, `godot-upgrade`, `godot-localization`, `godot-debugging`, `godot-project-setup` | Godot basics: GDScript, nodes and scenes, signals, physics, UI, animation, shaders, export, headless tests, 4.x upgrades, localization, debugging, and setting up a new or existing project. |
| `disciplines` | `create-game-assets`, `game-ai`, `procedural-gen`, `dialogue-systems`, `save-systems`, `audio-design`, `shader-programming`, `physics-tuning`, `level-design`, `input-systems`, `game-feel`, `game-ui-ux`, `camera-systems`, `performance-optimization`, `ai-behavior-trees-utility-ai` | Game development practice for Godot: game AI, procedural generation, saves, game feel, cameras, input, audio, performance. |
| `genres` | `platformer`, `roguelike`, `rpg`, `fps-shooter`, `tower-defense`, `card-game`, `visual-novel`, `survival-crafting`, `puzzle` | Genre playbooks. |
| `workflows` | `game-jam`, `prototype-fast`, `steam-publish`, `itch-publish`, `game-docs` | Game jams, fast prototypes, publishing on Steam and itch.io, game design documents. |

If you installed these from the awesome-gamedev-agent-skills marketplace, keep one copy: the skill names are the same.

## Install

Any agent, with the [skills CLI](https://github.com/vercel-labs/skills), which asks which skills and agents to install for:

```
npx skills add dannroda/godot-agent-plugins
```

Without it, copy the skill folders you want (`plugins/<plugin>/skills/<skill>/`) to the folder your agent reads, often `.agents/skills/` in your project. Skills in `godot-video` name `godot-capture`, and skills in `gdextension` name `gdextension-cpp`, and `godot-deslop` names `godot-strict-checks`, so install those with them.

In Claude Code, as plugins:

```
/plugin marketplace add dannroda/godot-agent-plugins
/plugin install gdscript@godot-agent
/plugin install shaders@godot-agent
/plugin install gdextension@godot-agent
/plugin install godot@godot-agent
/plugin install blender@godot-agent
/plugin install godot-video@godot-agent
/plugin install godot-testing@godot-agent
/plugin install disciplines@godot-agent
/plugin install genres@godot-agent
/plugin install workflows@godot-agent
```

Or from a terminal: `claude plugin marketplace add dannroda/godot-agent-plugins`, then `claude plugin install gdscript@godot-agent`.

In Google Antigravity, each plugin includes `.antigravity-plugin/plugin.json` and installs natively with `agy plugin install`. Clone the repo, install the plugins you want, then restart Antigravity:

```
git clone https://github.com/dannroda/godot-agent-plugins
agy plugin install godot-agent-plugins/plugins/gdscript
agy plugin install godot-agent-plugins/plugins/shaders
agy plugin install godot-agent-plugins/plugins/gdextension
agy plugin install godot-agent-plugins/plugins/blender
agy plugin install godot-agent-plugins/plugins/godot-video
agy plugin install godot-agent-plugins/plugins/godot-testing
agy plugin install godot-agent-plugins/plugins/godot
agy plugin install godot-agent-plugins/plugins/disciplines
agy plugin install godot-agent-plugins/plugins/genres
agy plugin install godot-agent-plugins/plugins/workflows
```

Or register the `plugins/` folder once in `~/.gemini/config/plugins.json` (global) or `.agents/plugins.json` (per project) to load all 10 plugins directly from the cloned repo:

```json
{
  "entries": [
    { "path": "/path/to/godot-agent-plugins/plugins" }
  ]
}
```

## Sources

The skills cite two books for further reading, by chapter and page: *Godot 4 Best Practices* and *The Godot Shaders Bible*. The text and code are original; they summarize and check the ideas against the engine (shader facts are compile-checked on Godot 4.6, 4.7 and 4.8). Buy the books for the full explanations.

The `blender`, `godot-video` and `godot-testing` facts were checked by running them on Blender 5.2.3, Godot 4.7.2 and 4.8 beta 2, and ffmpeg 9.0. The `gdextension` facts were checked by building a test extension with godot-cpp 10.0.0 and running it on Godot 4.7.2 and 4.8 beta 2.

The skills work in any agent, but they've only been tested on Linux. The commands that record or test the game with no visible window use `gamescope` or Xvfb, which are Linux-only; on other systems, run the game normally and don't touch the mouse.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE), except the `godot`, `disciplines`, `genres` and `workflows` plugins: Apache 2.0, see the `LICENSE` and `NOTICE` in each.
