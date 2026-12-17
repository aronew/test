# Gloamfall

An original 2D roguevania: fast melee combat, procedurally assembled levels, permanent death and a
slow drip of permanent unlocks. Built with **Godot 4.8** in GDScript. All art is drawn by code and
shaders, and all audio is synthesised by the scripts in `tools/audio`, so the repository contains no
third-party assets apart from one open-licensed font.

![Title, three areas, the boss and an item card](docs/screens.jpg)

## Play

1. Install Godot **4.8** (standard build, not .NET).
2. Open `project.godot` in the editor and press **F5**, or run `godot --path .` from this folder.

The first launch imports the audio and compiles shaders, so it takes a little longer.

| Action | Keyboard | Gamepad |
|---|---|---|
| Move, climb, aim down | `A` `D` `W` `S` or arrows | left stick or d-pad |
| Jump (press again in the air) | `Space` or `Z` | A |
| Roll (passes through blows) | `Shift` or `C` | B |
| Weapon 1 / weapon 2 | `J` or `X` or left mouse / `K` or `V` or right mouse | X / Y |
| Skill 1 / skill 2 | `U` or `Q` / `I` or `E` | left / right trigger |
| Drink a phial | `H` or `F` | left shoulder |
| Interact, pick up, buy | `R` or `Enter` | right shoulder |
| Map | `Tab` or `M` | Back |
| Pause | `Esc` or `P` | Start |

Down + jump drops through thin platforms. Down + attack in the air slams the ground.

## The game

* **A run** goes Hollow Ramparts → Drowned Cisterns or Cinder Foundry → The Belfry, with a rest stop
  (shop, fountain, altar) before every area. Side exits behind key gates and rune seals lead to the
  longer road, which gives more scrolls before the boss.
* **Combat**: three-hit weapon strings with hit-stop, knock-back and screen shake; a roll with
  invulnerability; shields that parry; a ground slam; a breach meter that staggers foes; critical
  rules per weapon; health that can be won back by striking straight after being hit.
* **Gear**: 9 weapons, a shield and 4 skills, each tied to one of three stats (Fury, Finesse,
  Fortitude), with levels and affixes. Scrolls raise a stat, which raises both health and the damage
  of matching gear.
* **Foes**: nine creatures with telegraphed attacks, elite variants, and the Bellwarden at the top.
* **Between runs**: Motes banked at altars buy permanent unlocks in the Reliquary. Winning opens the
  next Gloam level (0 to 5), which makes foes stronger and denser.

## Project layout

| Path | What is there |
|---|---|
| `src/core` | constants (`k.gd`), input with press buffering (`inp.gd`), the cell grid (`level.gd`), swept box-versus-grid physics (`entity.gd`), sound player (`sfx.gd`), run state and save (`game.gd`) |
| `src/hero`, `src/combat`, `src/mobs` | the hero's movement and strikes, items and projectiles, creature brain and definitions |
| `src/gen` | the level generator: room graph, template placement, decoration, creature and loot budgets |
| `src/world` | world tick loop and camera, stage population, level rendering and lights, interactables, pickups |
| `src/art`, `src/fx`, `shaders` | code-drawn skeletal rigs, props and icons; particles and slashes; terrain, backdrop and final composite shaders |
| `src/ui`, `src/run` | HUD, menus, map; the run loop that strings areas together |
| `data/templates` | room templates used by the generator (JSON) |
| `tools`, `tests` | developer scripts and scripted tests |

The simulation runs at a fixed 60 Hz in cell units (one cell is 24 pixels) with its own collision
code, and is drawn into a 642×362 viewport that a shader scales to the window.

## Tests

Tests are GDScript files in `tests/` that drive the real game through a virtual gamepad.

```bash
tools/all.sh
```

```bash
tools/t.sh move
```

```bash
tools/t.sh flow --gfx
```

`tools/all.sh` runs everything (`--quick` skips the two long ones). `tools/t.sh <name>` runs one test
headless; add `--gfx` for tests that save screenshots to `out/` (needs `xvfb-run`). What they cover:

| Test | Checks |
|---|---|
| `move` | run speed, jump height and airtime, double jump, roll distance and invulnerability, ledge climbing, one-way platforms, ladders, roll gaps |
| `combat` | strike timing and damage, enemy wind-ups and telegraphs, rally, rolling through a blow, ranged kills, loot |
| `duel`, `bossmoves` | every creature (and an elite, and the boss) against a scripted fighter; the boss's ranged attacks |
| `audit` | 42 generated stages: nothing in walls, nothing floating, keys for locks, exits present |
| `soak` | a bot plays each area through the real run loop looking for script errors and stuck states |
| `flow`, `bossrun` | title → play → shop → next area → death → new run → boss → victory |
| `realinput` | real keyboard, mouse and gamepad events through the menus and in play (the other tests use a virtual pad) |
| `audio` | every sound the code asks for exists, music loops |
| `perf` | script time per frame on a crowded screen (headless, so without GPU cost) |
| `stage`, `fxshots`, `zoo`, `poses` | screenshots for visual review |

## Audio

```bash
python3 tools/audio/synth.py
```

regenerates all 64 effects and 6 music loops (needs `numpy` and `ffmpeg`). See `tools/audio/README.md`.

## Exporting

Not yet tried. The room templates in `data/templates/*.json` are read as plain files, so make sure the
export preset includes them (Resources → "Filters to export non-resource files": `data/templates/*.json`).

## Licences

* `assets/fonts/jersey10.woff`: Jersey 10, SIL Open Font License 1.1 (`assets/fonts/OFL-Jersey10.txt`).
* Everything else in this repository was made for this project.
