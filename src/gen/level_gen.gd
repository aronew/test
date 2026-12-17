extends RefCounted
## One level, end to end (port of the level kit's level.js):
##   recipe (room tree) -> template placement -> merged collision grid -> enemies -> markers
##
## Entry point:
##   const LevelGen = preload("res://src/gen/level_gen.gd")
##   var pool := LevelGen.load_pool("undercroft")              # once per library, reuse it
##   var level := LevelGen.build({"pool": pool, "group": "undercroft", "recipe": "standard", "seed": 1234})
##
## build() is deterministic (same opts -> same level, identical to the kit's Node output) and has no
## scene-tree access and no shared mutable state, so it may run on a background Thread. A prepared pool
## is read-only and can be shared between threads.

const Rng = preload("res://src/gen/rng.gd")
const Struct = preload("res://src/gen/struct.gd")
const Recipes = preload("res://src/gen/recipes.gd")
const Template = preload("res://src/gen/template.gd")
const MapGen = preload("res://src/gen/mapgen.gd")
const Mobs = preload("res://src/gen/mobs.gd")

const BORDER: int = 15          ## the merged map keeps 15 solid cells round the room bounds
const SEED_RETRIES: int = 2     ## a level that cannot be stitched is retried with seed + 7919, twice
const TEMPLATE_DIR: String = "res://data/templates"

const CH_WALL: int = 35         # '#'
const CH_AIR: int = 46          # '.'

static var _pool_cache: Dictionary = {}
static var _pool_mutex: Mutex = Mutex.new()


# ---------------------------------------------------------------------------
# Template libraries
# ---------------------------------------------------------------------------

## Raw templates of one library file: res://data/templates/<group>.json (an array of templates).
static func load_library(group: String) -> Array:
	return Template.load_file(TEMPLATE_DIR.path_join(group + ".json"))


## Raw templates from any JSON file (res://, user:// or an absolute path).
static func load_library_file(path: String) -> Array:
	return Template.load_file(path)


## Pre-build the template pool for an Array of raw templates. Do this once per library and pass the
## result as opts.pool; it holds the mirrored copies and every lookup table the stitcher needs.
static func prepare(templates: Array) -> Dictionary:
	return Template.prepare(templates)


## Load and prepare one or several libraries (a group name or an Array of group names) in one pool.
## Not cached: keep the result. Several groups let a biome fall back to a shared "common" library.
static func load_pool(groups: Variant) -> Dictionary:
	var names: Array = groups if groups is Array else [groups]
	var all: Array = []
	for g: Variant in names:
		all.append_array(load_library(String(g)))
	return Template.prepare(all)


## Cached variant of load_pool for one group. Guarded by a mutex, so it is safe from any thread.
static func get_pool(group: String) -> Dictionary:
	_pool_mutex.lock()
	var p: Variant = _pool_cache.get(group)
	_pool_mutex.unlock()
	if p != null:
		return p
	var made: Dictionary = load_pool(group)
	_pool_mutex.lock()
	if _pool_cache.has(group):
		made = _pool_cache[group]
	else:
		_pool_cache[group] = made
	_pool_mutex.unlock()
	return made


static func clear_pool_cache() -> void:
	_pool_mutex.lock()
	_pool_cache.clear()
	_pool_mutex.unlock()


# ---------------------------------------------------------------------------
# Recipes
# ---------------------------------------------------------------------------

## Register an extra recipe under a name, for every later build(). Call it during startup, from the main
## thread, before any generator thread runs. (Per call and thread-safe: pass opts.recipes instead.)
##   fn: func(s: Struct, o: Dictionary) -> void     see recipes.gd for how to write one
static func register_recipe(name: String, fn: Callable) -> void:
	Recipes.register(name, fn)


## Names build() accepts in opts.recipe (built-ins plus registered ones).
static func recipe_names() -> Array:
	return Recipes.names()


# ---------------------------------------------------------------------------
# Level
# ---------------------------------------------------------------------------

## Build a level.
##
## opts:
##   seed        int      required. Same seed + same opts + same library = same level.
##   recipe      String   "start" | "standard" | "boss" | "transition" | a registered / per-call name, or a Callable
##   group       String   template group the rooms are drawn from (falls back to group "common" per room type)
##   pool        Dictionary  prepared pool from prepare() / load_pool()        (preferred)
##   templates   Array    raw templates; prepared on every call if no pool is given
##               (with neither, the pool of `group` is loaded through get_pool())
##   recipeOpts  Dictionary  knobs of the recipe (see recipes.gd)
##   recipes     Dictionary  extra recipes for this call: name -> Callable(s: Struct, o: Dictionary)
##   maps        int      maps to make and choose from (5)
##   maxTries    int      placement tries per map (2048)
##   mobs        Dictionary  enemy placement options (see mobs.gd): density, roster, tier, extraTiers,
##                           minTotal, eliteWanderChance, extraElites
##
## Returns, on success (same keys and values as the kit's level JSON, plus "ext"):
##   ok          true
##   seed        the seed actually used: opts.seed + 7919 * seedRetries
##   recipe, group   as passed
##   w, h        size of the merged map in cells (room bounds plus a 15-cell solid border)
##   grid        Array of h Strings of w chars: '#' wall, '.' air, '=' one-way platform, 'H' ladder,
##               'r' roll-only gap, 'i' invisible wall, '/' '\' slopes
##   rooms       [{uid, id, type, template, x, y, w, h, depth, hidden, parent, exitTo, lock}] in placement order
##                 uid       unique int per room (creation order in the recipe; gaps are normal)
##                 id        String for the recipe's named nodes ("start", "cross", "exitA", ...), else null
##                 type      room type: Entrance, Exit, Combat, Corridor, Teleport, Treasure, PaidTreasure,
##                           CursedTreasure, Shop, Merchant, Healing, Trap, Boss, EliteRoom, KeyGate, AbilityGate, HiddenDoor
##                 template  template id; ends with "~f" when the mirrored copy was used
##                 x, y, w, h  the room's rectangle in level cells
##                 depth     rooms between this one and the entrance;  parent: uid of the room it hangs off (null for the entrance)
##                 hidden    true for rooms behind a hidden door (not on the map until found; no generated enemies)
##                 exitTo    Exit rooms: where the exit leads;  lock: gate rooms: "key" / "ability-..." (else null)
##   mobs        [{kind, x, y, room, tier, elite, canBeElite}]  x, y = the cell the enemy stands in (flyers: up to 3 above the floor)
##   mobBudget   the level's enemy budget;  platforms: number of enemy platforms found
##   loot        [{type, x, y, room}] every template marker in level cells: Start, ExitDoor, Teleporter, Chest, PaidChest,
##               CursedChest, Merchant, HealFountain, BossSpot, EliteSpot, KeyLock, AbilityLock, HiddenDoor, Spikes,
##               BreakableFloor, RandomLoot
##   stats       {tries, mapsMade, maxRepeat, errors:{room type: failed placements}}
##   seedRetries 0..2
##   ext         extras that are not in the kit's JSON:
##                 cells    PackedByteArray, w*h, row-major ASCII codes of `grid` (cells[y * w + x])
##                 markers  like `loot`, plus w, h and any custom marker fields. (x, y) is the top-left cell. In the shipped
##                          libraries: Spikes are 1-4 wide; BreakableFloor is 1-2 wide and h = 1-2 cells of solid floor to
##                          break; every other marker is 1x1, the air cell an object stands in (floor right below)
##                 doors    [{from, to, side, size, x, y, cx, cy}] one per parent -> child connection: `side` of the parent room
##                          ("L","R","T","B"), opening of `size` cells starting at (x, y) on the parent's border and (cx, cy) on
##                          the child's; it runs downward for L/R and rightward for T/B
## On failure (no map after 3 seeds):
##   ok:false, stats:{errors, tries}, struct:[room tree of the last attempt], seedRetries:2
## A failed level costs up to 3 * maps * maxTries tries; pick another seed (or a smaller recipe) when it happens.
static func build(opts: Dictionary) -> Dictionary:
	var pool: Variant = opts.get("pool")
	if not (pool is Dictionary):
		if opts.get("templates") is Array:
			pool = Template.prepare(opts["templates"])
		else:
			pool = get_pool(String(opts.get("group", "default")))
	var seed: int = int(opts.get("seed", 1))
	var uid: Array = [0]     # room uids keep counting across seed retries, like one kit process
	var level: Dictionary = {}
	for k: int in SEED_RETRIES + 1:
		level = _build_once(opts, pool, seed + k * 7919, uid)
		# "error" = a bad call (unknown recipe, empty recipe): another seed cannot help
		if level["ok"] or k == SEED_RETRIES or level.has("error"):
			level["seedRetries"] = k
			break
	return level


static func _build_once(opts: Dictionary, pool: Dictionary, seed: int, uid: Array) -> Dictionary:
	var group: String = String(opts.get("group", "default"))
	var rng := Rng.new(seed)
	var s := Struct.new(seed, group, uid)
	var extra: Variant = opts.get("recipes")
	var recipe: Callable = Recipes.resolve(opts.get("recipe", "standard"), extra if extra is Dictionary else {})
	if not recipe.is_valid():
		push_error("level_gen: unknown recipe '%s'" % str(opts.get("recipe")))
		return {"ok": false, "error": "unknown recipe", "stats": {"errors": {}, "tries": 0}, "struct": []}
	var ro: Variant = opts.get("recipeOpts")
	recipe.call(s, ro if ro is Dictionary else {})
	if s.root == null:
		push_error("level_gen: the recipe made no rooms")
		return {"ok": false, "error": "empty recipe", "stats": {"errors": {}, "tries": 0}, "struct": []}

	var g: Dictionary = MapGen.generate(s.root, pool, seed, {"maps": opts.get("maps"), "maxTries": opts.get("maxTries")})
	if not g["ok"]:
		return {"ok": false, "stats": g["stats"], "struct": s.to_json()}

	var tw: PackedInt32Array = pool["w"]
	var th: PackedInt32Array = pool["h"]
	var tpls: Array = pool["templates"]
	var rooms: Array = g["rooms"]
	var min_x: int = rooms[0]["x"]
	var min_y: int = rooms[0]["y"]
	var max_x: int = min_x
	var max_y: int = min_y
	for r: Dictionary in rooms:
		var ti: int = r["tpl"]
		min_x = mini(min_x, r["x"])
		min_y = mini(min_y, r["y"])
		max_x = maxi(max_x, int(r["x"]) + tw[ti])
		max_y = maxi(max_y, int(r["y"]) + th[ti])
	var x0: int = min_x - BORDER
	var y0: int = min_y - BORDER
	var w: int = max_x - x0 + BORDER
	var h: int = max_y - y0 + BORDER
	var grid := PackedByteArray()
	grid.resize(w * h)
	grid.fill(CH_WALL)

	var rooms_out: Array = []
	var room_of_uid: Dictionary = {}
	for r: Dictionary in rooms:
		var ti: int = r["tpl"]
		var t: Dictionary = tpls[ti]
		var rw: int = tw[ti]
		var rh: int = th[ti]
		var rx: int = int(r["x"]) - x0
		var ry: int = int(r["y"]) - y0
		r["x"] = rx
		r["y"] = ry
		# random blocks: one coin per block, in order (the kit's T.variant)
		var cells: PackedByteArray = pool["cells"][ti]
		var copied: bool = false
		for b: Dictionary in t["rnd"]:
			if rng.chance(0.5):
				if not copied:
					cells = cells.duplicate()
					copied = true
				# a block may hang over the template's edge (the kit's own generator emits a few):
				# only the cells inside the room count, exactly as in the kit
				var c: int = CH_WALL if b["kind"] == "add" else CH_AIR
				var bx0: int = maxi(int(b["x"]), 0)
				var bx1: int = mini(int(b["x"]) + int(b["w"]), rw)
				for y: int in range(maxi(int(b["y"]), 0), mini(int(b["y"]) + int(b["h"]), rh)):
					var o: int = y * rw
					for x: int in range(bx0, bx1):
						cells[o + x] = c
		for y: int in rh:
			var src: int = y * rw
			var dst: int = (ry + y) * w + rx
			for x: int in rw:
				grid[dst + x] = cells[src + x]
		# unused links are walled over (the template's border becomes solid where no neighbour attaches)
		var plink: int = r["plink"]
		var clinks: PackedInt32Array = r["clinks"]
		var links: Array = t["links"]
		for li: int in links.size():
			if li == plink or clinks.has(li):
				continue
			var l: Dictionary = links[li]
			var side: String = l["side"]
			var pos: int = l["pos"]
			for i: int in int(l["size"]):
				var cx: int
				var cy: int
				if side == "L":
					cx = 0
					cy = pos + i
				elif side == "R":
					cx = rw - 1
					cy = pos + i
				elif side == "T":
					cx = pos + i
					cy = 0
				else:
					cx = pos + i
					cy = rh - 1
				grid[(ry + cy) * w + rx + cx] = CH_WALL
		var node: Variant = r["node"]
		var parent: Variant = node.parent
		var ro_: Dictionary = {
			"uid": node.uid, "id": node.id, "type": node.type, "template": t["id"], "x": rx, "y": ry, "w": rw, "h": rh,
			"depth": node.depth(), "hidden": node.flags.has("Hidden"), "parent": (parent.uid if parent != null else null),
			"exitTo": node.exit_to, "lock": node.lock,
		}
		rooms_out.append(ro_)
		room_of_uid[node.uid] = r

	var mo: Variant = opts.get("mobs")
	var m: Dictionary = Mobs.place(grid, w, h, rooms_out, rng, mo if mo is Dictionary else {})

	var loot: Array = []
	var markers: Array = []
	var doors: Array = []
	for r: Dictionary in rooms:
		var t: Dictionary = tpls[r["tpl"]]
		var node: Variant = r["node"]
		var rx: int = r["x"]
		var ry: int = r["y"]
		for mk: Dictionary in t["markers"]:
			loot.append({"type": mk["type"], "x": rx + int(mk["x"]), "y": ry + int(mk["y"]), "room": node.uid})
			var full: Dictionary = mk.duplicate()
			full["x"] = rx + int(mk["x"])
			full["y"] = ry + int(mk["y"])
			full["room"] = node.uid
			markers.append(full)
		# one door per parent -> child connection (not part of the kit's output)
		var clinks: PackedInt32Array = r["clinks"]
		for i: int in clinks.size():
			var child: Variant = node.children[i]
			var cr: Dictionary = room_of_uid[child.uid]
			var ct: Dictionary = tpls[cr["tpl"]]
			var a: Array = _link_origin(t, t["links"][clinks[i]])
			var b: Array = _link_origin(ct, ct["links"][cr["plink"]])
			doors.append({
				"from": node.uid, "to": child.uid, "side": t["links"][clinks[i]]["side"], "size": int(t["links"][clinks[i]]["size"]),
				"x": rx + int(a[0]), "y": ry + int(a[1]), "cx": int(cr["x"]) + int(b[0]), "cy": int(cr["y"]) + int(b[1]),
			})

	var grid_rows: Array = []
	for y: int in h:
		grid_rows.append(grid.slice(y * w, (y + 1) * w).get_string_from_ascii())

	var recipe_name: Variant = opts.get("recipe")
	if recipe_name is Callable:
		recipe_name = String(recipe_name.get_method())
	return {
		"ok": true, "seed": seed, "recipe": recipe_name, "group": opts.get("group"), "w": w, "h": h, "grid": grid_rows,
		"rooms": rooms_out, "mobBudget": m["budget"], "platforms": m["platforms"],
		"mobs": m["mobs"], "loot": loot,
		"stats": {"tries": g["stats"]["tries"], "mapsMade": g["mapsMade"], "maxRepeat": g["repeats"], "errors": g["stats"]["errors"]},
		"ext": {"cells": grid, "markers": markers, "doors": doors},
	}


# Top-left cell of a link's opening, in template cells.
static func _link_origin(t: Dictionary, l: Dictionary) -> Array:
	var side: String = l["side"]
	if side == "L":
		return [0, int(l["pos"])]
	if side == "R":
		return [int(t["w"]) - 1, int(l["pos"])]
	if side == "T":
		return [int(l["pos"]), 0]
	return [int(l["pos"]), int(t["h"]) - 1]
