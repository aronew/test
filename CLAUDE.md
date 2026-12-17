# Notes for working on Gloamfall

Godot 4.8 project, GDScript only, GL Compatibility renderer. See `README.md` for the layout.

## Commands

- `tools/check.sh` — re-imports and prints script errors. Run it after adding a `class_name`, a new
  file or a new asset (it refreshes the class cache). One leftover line mentioning
  `res://src/dev/dev.gd:23` is harmless (autoloads are unknown to `--check-only`).
- `tools/t.sh <test> [--gfx] [--key=value ...]` — one scripted test; log in `out/<test>.log`.
  Always goes through `timeout`; set `T=<seconds>` for long ones.
- `tools/all.sh [--quick]` — the regression suite.
- Graphical runs need `xvfb-run` and `--rendering-driver opengl3` (both handled by `t.sh --gfx`).

## Conventions

- The simulation is a fixed 60 Hz tick in **cell units** (1 cell = 24 px); positions are feet-centre.
  Movement numbers live in `src/core/k.gd` and are covered by `tests/move.gd`: change them together.
- Scenes are built in code (`main.tscn` only holds `src/main.gd`). Autoloads: `Inp`, `Sfx`, `G`.
- Everything visual is drawn by code or shaders. Characters and props that have no normal map use
  `LevelView.soft_mat(gain)` so lamps do not wash them out. The hero is on light layer 2: lit by world
  lamps and a private fill light, not by the glow that follows the hero.
- Stage loads go through `Run.load_stage`, which builds on a worker thread and never overlaps itself.
- Sounds are played by name (`Sfx.play("hit")`); `tests/audio.gd` fails if a name has no file.
- Tests write to the real save file (`user://gloamfall.save`).

## GDScript traps met in this project

- `:=` cannot infer from a Variant (dictionary lookups, untyped arrays): give the type.
- `await RenderingServer.frame_post_draw` never returns when headless.
- Headless runs thousands of ticks a second: wait on conditions with `h.until`, never on tick counts,
  when a worker thread is involved.
- `draw_polygon` fails on slivers; use `draw_primitive` for quads that can collapse.

## Content rules

- The game is an original work. Do not copy names, characters, art, music or levels from existing games.
- The level kit this generator was ported from is not part of the repository and must not be added to it.
