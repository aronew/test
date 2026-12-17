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

Down + jump drops through thin platforms. Down + attack in the air slams the ground. A platform or ledge
just above the top of a jump is pulled up onto. The pause menu has **Return to the entrance**, which takes
the hero back to where the area began.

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
* **Areas** are generated from room templates, then checked against what the hero can really do and
  repaired before they are played (see *Every area can be walked*, below).

## Project layout

| Path | What is there |
|---|---|
| `src/core` | constants (`k.gd`), input with press buffering (`inp.gd`), the cell grid (`level.gd`), swept box-versus-grid physics (`entity.gd`), sound player (`sfx.gd`), run state and save (`game.gd`) |
| `src/hero`, `src/combat`, `src/mobs` | the hero's movement and strikes, items and projectiles, creature brain and definitions |
| `src/gen` | the level generator: room graph, template placement, decoration, creature and loot budgets; the reach model (`reach.gd`) and the level repair (`mend.gd`) |
| `src/world` | world tick loop and camera, stage population, level rendering and lights, interactables, pickups |
| `src/art`, `src/fx`, `shaders` | code-drawn skeletal rigs, props and icons; particles and slashes; terrain, backdrop and final composite shaders |
| `src/ui`, `src/run` | HUD, menus, map; the run loop that strings areas together |
| `data/templates` | room templates used by the generator (JSON) |
| `src/dev` | the test harness, and `pilot.gd`, a bot that plays single moves on the real hero |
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
| `envelope` | the jump tables of the reach model are what the hero does: every distance and rise, under the lowest ceiling promised and under open sky, with six kinds of sloppy timing |
| `reach` | 42 generated areas (`--seeds=6`): each one proven, no place the hero cannot leave, nothing placed out of reach, a way on that needs nothing the player may lack; the same with only some kinds of lock open, and (`--objects=1`) for every combination of single locks, hidden walls and breakable floors |
| `locks` | three hand-made maps where a half-open state is a trap (a breakable floor over a locked vault, a pit behind the key door that only a hidden wall leaves): the repair sees it, mends it without touching a lock, and the bot walks out of it with the real hero |
| `traverse` | a bot plays every move the reach model promises on 14 generated areas with the real hero (about 86,000 moves; `--seeds=4` plays 28 areas) |
| `soak` | a bot plays each area through the real run loop looking for script errors and stuck states |
| `flow`, `bossrun` | title → play → shop → next area → death → new run → boss → victory |
| `realinput` | real keyboard, mouse and gamepad events through the menus and in play (the other tests use a virtual pad) |
| `audio` | every sound the code asks for exists, music loops |
| `perf` | script time per frame on a crowded screen (headless, so without GPU cost) |
| `stage`, `fxshots`, `zoo`, `poses` | screenshots for visual review |

## Every area can be walked

The room templates are only proven one room at a time, and for a smaller hero than this one. Stitched into
an area they used to leave pits with no way out, ledges above the top of the jump and crawl gaps the hero
does not fit through. So every area now goes through two more steps on the generator thread
(`Stage.generate`), and is not played before it passes:

1. **Reach** (`src/gen/reach.gd`) lists every place the hero can stand or hang and every move between two
   of them: walk, fall, drop through, jump, roll, and the ladder moves (including the jump off a ladder to
   a ledge two or three cells away). A jump is only listed when it works
   for a person, not for a frame-perfect machine: the tables behind it are measured on the real controller
   with late and early second presses and a late start (`tests/envelope.gd`), with the least headroom they
   need, and with rules for what catches the hero on the way (a platform overhead, a block hanging into the
   arc, a stepping stone in between).
2. **Mend** (`src/gen/mend.gd`) repairs what Reach finds: a ladder out of a pit or up to a ledge, a hanging
   ladder continued to the floor, a block that parts two ladders turned into a rung, at most four blocks
   cut where a ceiling is too low for the jump or the body. It never opens a way around a lock. Afterwards
   it tidies up: a ladder it set beside another one is taken out again if the area is proven without it,
   and thin platforms that hang where nobody can get onto them are removed.

An area counts as proven when no place where the hero's body fits, anywhere in the air the entrance is in,
is without a way back to the entrance (whether or not the model knows a way *to* it: a blow or a lucky
ledge grab can put the hero anywhere), everything placed (chests, waystones, doors, shops) can be reached,
and a way on can be reached with nothing but what the area itself hands out. That is checked with every
lock shut, with every lock open, and with only some kinds of lock open: breakable floors and hidden walls
broken while the doors are shut (a floor that drops into a locked vault), the key used while the floors
are whole, a rune seal open or not. If an attempt cannot be proven the generator tries the next seed (up
to eight). Things walled in for good are left out; a key goes to a holder that can be reached while the
locks are still shut.

`tests/traverse.gd` holds the model to the game: a bot plays every single listed move with the real hero.

What this does not cover: locks of one kind count as one switch in that proof (two breakable floors are
broken together). `tools/t.sh reach --seeds=6 --objects=1` goes through every combination of single locks,
hidden walls and breakable floors on its 42 areas (192 combinations, none of them a trap), but the game
does not do that for each area it builds. And the model itself is held to the game by the bot on a sample
of areas, not by a proof: a move it promises could still fail in a corner no test area has. **Return to
the entrance** in the pause menu is the way out for those. The model is also cautious: some stone ledges it
calls out of reach (about three or four an area) can be climbed with a well-placed ledge grab. Nothing is
placed on them, and they are checked for a way back like everything else.

If a movement number in `src/core/k.gd` changes, measure again and re-run the three tests:

```bash
T=300 tools/t.sh envelope --measure
```

```bash
python3 tools/jumptable.py
```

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
