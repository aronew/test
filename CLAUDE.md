# Notes for working on Gloamfall

Godot 4.8 project, GDScript only, GL Compatibility renderer. See `README.md` for the layout.

## Commands

- `tools/check.sh` — re-imports and prints script errors. Run it after adding a `class_name`, a new
  file or a new asset (it refreshes the class cache). One leftover line mentioning
  `res://src/dev/dev.gd:23` is harmless (autoloads are unknown to `--check-only`).
- `tools/t.sh <test> [--gfx] [--key=value ...]` — one scripted test; log in `out/<test>.log`.
  Always goes through `timeout`; set `T=<seconds>` for long ones.
- `tools/all.sh [--quick]` — the regression suite.
- `tools/t.sh reach --seeds=6` proves generated areas; `--only=biome/recipe/seed --tries=1 --notes=1 --dump=1`
  shows what the first attempt of one area looked like (`out/reach_*.txt`: `!` cannot get back, `?` out of reach).
  `--objects=1` adds every combination of single locks. `tools/t.sh locks --show=1` is the hand-made case for
  half-open lock states.
- `T=900 tools/t.sh traverse --combos=7 --seeds=2 --all=1 --map=1` plays every promised move with the real
  hero; `--only=... --from=x,y --trace=1` prints one move tick by tick.
- Graphical runs need `xvfb-run` and `--rendering-driver opengl3` (both handled by `t.sh --gfx`).

## Conventions

- The simulation is a fixed 60 Hz tick in **cell units** (1 cell = 24 px); positions are feet-centre.
  Movement numbers live in `src/core/k.gd` and are covered by `tests/move.gd`: change them together.
  The reach model's jump tables depend on them too: after a change run `T=300 tools/t.sh envelope --measure`,
  then `python3 tools/jumptable.py`, then `envelope`, `reach` and `traverse`.
- No area is played before `Stage.mend` has proven it (`src/gen/reach.gd` lists the moves the hero can
  make, `src/gen/mend.gd` adds ladders and cuts a few blocks). A new kind of move or obstacle belongs in
  both the model and `src/dev/pilot.gd`, and `tests/traverse.gd` must stay at zero failed moves. When the
  bot fails a move, first ask whether a person would fail it too: then the model promised too much.
- Lock states are masks of lock kinds (`Reach.BREAKS | Reach.KEYS | Reach.SEALS`); Mend proves all of them.
  `Stage.shut_cells` marks doors that take an ability as `Reach.SEAL` (8), a cell value only Reach and Mend
  read. A new kind of lock needs its own bit there and a case in `tests/locks.gd`.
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
