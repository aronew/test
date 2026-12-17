# Level generator: tools, tests, template libraries

The generator in `src/gen/` is a GDScript port of the Node scripts of the *roguevania-level-kit*.
The kit itself is **not** part of this project. Everything below that needs it takes the path of the
unpacked kit folder (the one holding `scripts/` and `sample/`) as `KIT_DIR`.

| Path | What it is |
|---|---|
| `src/gen/level_gen.gd` | entry point: `build(opts)`, template pools, recipe registration (API in the file header) |
| `src/gen/{rng,struct,recipes,template,mapgen,mobs}.gd` | the pipeline, one file per kit script |
| `src/gen/{loot,world,decorate}.gd` | level economy, run graph, level dressing |
| `data/templates/{undercroft,cistern,foundry}.json` | the shipped room-template libraries |
| `tools/gen/parity.sh` | one command: Node reference, GDScript dump, compare, thread check |
| `tools/gen/dump_ref.js` | builds the case list and the reference output with the kit's own scripts |
| `tests/gen/parity_dump.gd` | builds the same cases in headless Godot |
| `tools/gen/compare.js` | deep-compares the two dumps, prints timings, exit 1 on any difference |
| `tests/gen/thread_check.gd` | builds levels on 4 threads sharing one pool and compares with the sequential result |
| `tools/gen/pack_templates.js` | packs a folder of generated templates into one library file |

## Parity test (one command)

```sh
KIT_DIR=/path/to/roguevania-level-kit tools/gen/parity.sh [scratch dir] [seeds per recipe]
```

Needs `node` and `godot` on the PATH (`GODOT=/path/to/godot` overrides the binary). Scratch output
(about 36 MB at the default 12 seeds, 70 MB at 40) goes to the first argument, default `$TMPDIR/gen-parity`;
the tools write nothing into the project (Godot adds a `.uid` file next to a new script). Exit status 0 means: every level identical, every unit vector
identical, thread check passed. The last lines read `PARITY OK` and `THREADS OK`. A run with 12 seeds
takes about two minutes (Node about 70 s, Godot about 40 s).

What it compares:

- **Levels.** For the kit's sample library and each shipped library: recipes `start`, `standard`, `boss`,
  `transition`, N seeds each (default 12), plus option cases (enemy options, recipe options, `maps` /
  `maxTries`, a forced template, every placement constraint, three extra test recipes, the `common` group
  fallback, an unknown group, a library with no Entrance, negative / zero / huge seeds, levels that fail,
  levels that only build on the second or third seed). The whole output of `build()` must be equal:
  grid, rooms, enemies, markers, stats, seed, retries. Key order is ignored; values and array order are not.
- **Units.** RNG streams, `Math.hypot` bit patterns, `Math.round`, `toFixed(2)`, exit combinations, 600 room
  trees, 40 economies (`loot`), 60 run graphs (`world`), 7 decorated levels (`decorate`).
- **Self checks on the Godot side.** `ext.cells` equals `grid`; every door in `ext.doors` lines up and is
  not walled shut; passing raw `templates` gives the same level as passing a prepared `pool`; in levels of the shipped
  libraries every marker can be built where it is (see "What packing tidies").

`compare.js` also prints the wall time of `build()` in headless Godot per case group and per recipe
(median, p90, worst) next to the tries each level needed.

Single steps, if one is needed on its own:

```sh
node tools/gen/dump_ref.js --kit $KIT_DIR --out $OUT --seeds 12
godot --headless --path . -s res://tests/gen/parity_dump.gd -- --dir $OUT [--only <substring of case name>]
node tools/gen/compare.js --dir $OUT
godot --headless --path . -s res://tests/gen/thread_check.gd -- --group undercroft --levels 12 --threads 4
```

## How the shipped libraries were made

They come out of the kit's own template generator, `scripts/templates.js`. It writes one JSON file per
template; `pack_templates.js` joins them (in the kit's `loadDir` order) into one array per group, the same
shape as the kit's `sample/templates/crypt.json`, and tidies markers and random blocks on the way (below).
Room grids, links and sizes are exactly what the kit generated.

The generator has four knobs: `--seed`, `--per` (how many templates of each room type), `--candidates`
(rooms tried per template, the best-fitting one is kept) and `--outside`. Each library uses its own seed,
type mix and candidate count. Output is reproducible: the same command gives the same files.

```sh
W=/path/to/scratch            # not inside the project
cd $KIT_DIR/scripts

node templates.js --out $W/tpl/undercroft --group undercroft --seed 19 --candidates 6 \
  --per Combat=70,Corridor=24,Entrance=3,Exit=5,Treasure=6,Shop=4,Teleport=16,Healing=3,Trap=6,Boss=2,KeyGate=3,HiddenDoor=3,AbilityGate=3,EliteRoom=2,Merchant=2,PaidTreasure=3,CursedTreasure=2

node templates.js --out $W/tpl/cistern --group cistern --seed 211 --candidates 4 \
  --per Combat=64,Corridor=30,Entrance=3,Exit=5,Treasure=6,Shop=4,Teleport=18,Healing=4,Trap=10,Boss=2,KeyGate=3,HiddenDoor=4,AbilityGate=3,EliteRoom=2,Merchant=2,PaidTreasure=3,CursedTreasure=2

node templates.js --out $W/tpl/foundry --group foundry --seed 311 --candidates 8 \
  --per Combat=80,Corridor=20,Entrance=3,Exit=5,Treasure=6,Shop=4,Teleport=16,Healing=3,Trap=8,Boss=3,KeyGate=3,HiddenDoor=3,AbilityGate=3,EliteRoom=3,Merchant=2,PaidTreasure=3,CursedTreasure=2

cd /path/to/project
for g in undercroft cistern foundry; do
  node tools/gen/pack_templates.js --kit $KIT_DIR --dir $W/tpl/$g --out data/templates/$g.json
done
```

Result: undercroft 157 templates, cistern 164 (one Corridor of the 30 asked for gave up, 29 kept),
foundry 167.

### What packing tidies

The kit's generator chooses marker spots and random blocks independently, so some collide. In the raw
output a random block could wall in a teleporter or a heal fountain, spike strips could hang over a ledge or
reach into a wall, and a breakable floor could sit on a floor two cells thick or on no floor at all
(12 of 24 raw undercroft test levels had at least one such marker). `pack_templates.js` prints every change
it makes; `--raw` turns the step off.

- A **random block** is dropped when it would wall in a standing marker (its cell or the two cells above),
  bury spikes, open the floor under a marker, or delete, cover or plug a breakable floor.
- **Spikes** are trimmed to the longest run of cells that are air with a floor (`#` or `=`) underneath that
  is not a breakable floor, and that are not in a doorway (a link's opening is walled over when unused).
- A **BreakableFloor** is trimmed to its solid cells on a slab at most 2 cells thick that is open above and
  below, and its `h` is set to the thickness of the slab, so breaking the marker's rectangle opens the
  drop. It is removed when a fixed object stands on it.
- A marker with nothing left is removed.

| Library | random blocks dropped | Spikes trimmed / removed | BreakableFloor trimmed / removed / `h` set to 2 |
|---|---|---|---|
| undercroft | 10 of 128 | 6 / 0 | 2 / 0 / 4 |
| cistern | 3 of 116 | 4 / 1 | 0 / 0 / 5 |
| foundry | 2 of 122 | 3 / 0 | 1 / 2 / 3 |

Three templates were then edited by hand in the packed files, because their waystone stood in a chamber
with no opening at all (found by the reach check, `tools/t.sh reach`). Each got a hole in the chamber's
floor or roof with a ladder through it: `undercroft-teleport-006` (column 5, rows 13 to 21),
`foundry-teleport-001` (column 5, rows 7 to 9) and `foundry-teleport-015` (column 11, rows 6 to 12).
Packing again from the kit's output undoes these three edits.

The kit proves each template on its own and for a hero one cell tall. What stitched levels need beyond
that (ways out of pits, ledges within the real jump, room for a hero 1.6 cells tall) is not fixed in the
templates: `Stage.mend` checks and repairs every built level at run time (`src/gen/reach.gd`,
`src/gen/mend.gd`). The parity test compares `LevelGen.build` output, which that step does not touch.

What a built level can rely on for these libraries (the parity run checks it on every level it builds):
a standing marker (anything but Spikes and BreakableFloor) is an air cell on a floor with two free cells
above it; every Spikes cell is air on a floor; every BreakableFloor column is solid at the marker's `y`,
open right above, and open somewhere in the `h` cells below; no marker sits in a doorway.

Check, per library, with the kit's `check.js` (it reads a folder, so each library sits alone in one):

```sh
for g in undercroft cistern foundry; do
  mkdir -p $W/packed/$g && cp data/templates/$g.json $W/packed/$g/
  (cd $KIT_DIR/scripts && node check.js --templates $W/packed/$g --levels 20 --group $g)
done
```

Result for the shipped files: 0 templates with an unreachable link pair in all three; 20 of 20 test levels
built for each of the four recipes in all three; one statistics row outside the kit's reference band per
library (undercroft and foundry: KeyGate floors per room; cistern: Shop ladders per room; each over 3 or 4
rooms). `check.js` exits 0.

Seeds were chosen by generating about 20 candidate libraries and keeping, per group, one where all four
recipes build on 80 of 80 seeds with a low number of placement tries (`check.js --levels 80`). Several
seeds give libraries where `transition` or `standard` levels often fail to stitch, so re-check after any
change to the commands above.

## Adding a template library

1. Generate and pack it as above with a new `--group <name>`, seed and `--per` mix. Read what the pack
   step prints: a line starting with `WARNING` is a marker it could not place and did not touch. Keep at least:
   Entrance, Exit, Combat, Corridor, Teleport, and one template for every other room type the recipes use
   (Treasure, Shop, Healing, Trap, Boss, KeyGate, AbilityGate, HiddenDoor, EliteRoom, Merchant,
   PaidTreasure, CursedTreasure). Hand-made templates work too; the format is in the kit's
   `reference/room-templates.md`.
2. Run `check.js` on it (0 unreachable link pairs, test levels build for the recipes that biome uses).
3. Save it as `data/templates/<name>.json`. In the game: `LevelGen.load_pool("<name>")` once, then
   `LevelGen.build({"pool": pool, "group": "<name>", ...})`.
4. To put it under the parity test, add `<name>` to the two library lists near the top of
   `dump_ref.js` (the `for (const g of [...])` that finds the files and the `for (const lib of [...])`
   that makes the recipe cases). The Godot side reads the list from the dump.

A pool may hold several groups: `LevelGen.load_pool(["cistern", "common"])`. A room type that the level's
group has no template for is taken from group `common`. A recipe node can also name its own group
(`s.node("Combat", {"group": "foundry"})`).

The libraries are read with `FileAccess`, not `load()`. If an exported build cannot find them, add
`data/templates/*.json` to the export preset's filter for non-resource files. (Not tested here: no export
was made.)

## Adding a recipe

A recipe is `func(s, o: Dictionary) -> void` that builds a room tree on the `Struct` `s`
(`src/gen/struct.gd`); `o` is `opts.recipeOpts`. See the header of `src/gen/recipes.gd` for an example
and the rules (named spine, all randomness through `s.rng`, one new node per statement).

```gdscript
# per call, no global state (safe from any thread)
LevelGen.build({"recipe": "vault", "recipes": {"vault": MyRecipes.vault}, ...})
# or pass the Callable itself
LevelGen.build({"recipe": MyRecipes.vault, ...})
# or register once at startup, on the main thread, before generator threads run
LevelGen.register_recipe("vault", MyRecipes.vault)
```

Recipes added on the Godot side have no Node reference unless the same recipe is also written in
`dump_ref.js` (`CUSTOM`) and listed in `tests/gen/parity_dump.gd`; the three test recipes there show how.

Known limit of the built-in `boss` recipe: `recipeOpts.secondExit` hangs two exits directly off the boss
room, and every Boss template (the kit's sample library included) has one left and one right link, one of
which is the way in. Such a level never builds, in the kit or here. For a boss level with two exits, put a
junction after the arena:

```gdscript
static func boss_two_exits(s, o: Dictionary) -> void:
    s.no_teleport = true
    var start = s.node("Entrance", {"id": "start"})
    var boss = start.chain(s.node("Boss", {"id": "boss", "constraint": "HorizontalOnly"}))
    var x = boss.chain(s.cross("after"))
    for i: int in 2:
        var hall = x.chain(s.node("Corridor"))
        hall.chain(s.exit(o.get("exits", ["next-a", "next-b"])[i], {"id": "exit%d" % i}))
```

This builds on 40 of 40 seeds with each shipped library. With three exits it builds with undercroft and
cistern but never with foundry (no foundry Corridor has a horizontal way in and three ways out).
