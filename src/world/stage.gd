class_name Stage
## Turns a generated level into a playable, dressed world: enemies from the biome's roster, interactables from the
## template markers, locks, torches and props following the kit's decoration output.
## generate() is pure and can run on a thread; populate() must run on the main thread.

const LevelGen = preload("res://src/gen/level_gen.gd")
const Decorate = preload("res://src/gen/decorate.gd")
const Loot = preload("res://src/gen/loot.gd")
const GRng = preload("res://src/gen/rng.gd")

## Weighted creature choice per generator kind, per biome.
const ROSTERS := {
	"undercroft": {"melee": [["husk", 6], ["bulwark", 2], ["stalker", 1]], "ranged": [["archer", 5], ["spitter", 1]], "charger": [["ram", 1]],
		"flyer": [["wisp", 1]], "bomber": [["sapper", 1]], "shielder": [["bulwark", 1]]},
	"cistern": {"melee": [["stalker", 5], ["husk", 2], ["shade", 2]], "ranged": [["spitter", 4], ["archer", 2]], "charger": [["ram", 1]],
		"flyer": [["wisp", 1]], "bomber": [["sapper", 1]], "shielder": [["bulwark", 1]]},
	"foundry": {"melee": [["bulwark", 3], ["husk", 3], ["shade", 2]], "ranged": [["archer", 3], ["sapper", 3]], "charger": [["ram", 1]],
		"flyer": [["wisp", 1]], "bomber": [["sapper", 1]], "shielder": [["bulwark", 1]]},
}
const FLOOR_PROPS := {
	"undercroft": [["rubble", 28], ["bones", 18], ["urn", 12], ["barrel", 10], ["crate", 8], ["candles", 5], ["grave", 6], ["fern", 10]],
	"cistern": [["fern", 30], ["mushroom", 18], ["rubble", 18], ["bones", 10], ["urn", 10], ["barrel", 5], ["crate", 4]],
	"foundry": [["crate", 20], ["barrel", 20], ["rubble", 24], ["bones", 8], ["urn", 6], ["candles", 4]],
	"belfry": [["rubble", 20], ["bones", 20], ["candles", 20], ["grave", 12], ["urn", 10]],
}
const BREAKABLE := ["barrel", "crate", "urn"]

static func generate(spec: Dictionary) -> Dictionary:
	var gen: Dictionary = {}
	var seed := int(spec["seed"])
	var fallback: Dictionary = {}
	var proven := false
	var tries := 0
	for attempt in int(spec.get("tries", 8)):
		var g: Dictionary = LevelGen.build({"group": spec["group"], "recipe": spec["recipe"], "seed": seed + attempt * 101,
			"mobs": {"tier": int(spec.get("tier", 1)), "density": float(spec.get("density", 1.0)), "extraTiers": int(spec.get("extra_tiers", 1)),
				"eliteWanderChance": float(spec.get("elite_chance", 0.5))}})
		if not g.get("ok", false):
			continue
		tries += 1
		# no level is played before the hero's real reach has been checked against it (and it has been mended)
		var fix := mend(g)
		if fix["ok"]:
			gen = g
			proven = true
			break
		if fallback.is_empty() or int(fix["score"]) < int(fallback["ext"]["mend"]["score"]):
			fallback = g
	if not proven:
		if fallback.is_empty():
			return {"ok": false}
		gen = fallback
		push_warning("stage %s/%s seed %d: no attempt could be proven traversable; using the best one (%s)" % [spec["group"], spec["recipe"], seed, gen["ext"]["mend"]["left"]])
	var decor: Dictionary = Decorate.decorate(gen, {"seed": seed, "biome": spec.get("decor", {})})
	var eco: Dictionary = Loot.economy(Loot.inputs_from_level(gen, {"minGold": int(spec.get("gold", 2200)), "lootLevel": int(spec.get("loot_level", 1))}), GRng.new(seed))
	return {"ok": true, "gen": gen, "decor": decor, "eco": eco, "spec": spec, "proven": proven, "tries": tries}

## Checks a generated level against what the hero can really do (Reach) and repairs it in place (Mend): ladders
## where a pit cannot be left or a ledge cannot be climbed, a few blocks cut where a ceiling is too low.
## Writes the changed cells back into gen["grid"] and gen["ext"]["cells"], and leaves in gen["ext"]["mend"]:
##   {ok, score, left, ladders, added, carved, grounded, rounds, ms, notes, states (lock states proven),
##    skip: {marker index: true} for things walled in for good,
##    shut: {marker index: true} for things within reach while every lock is shut,
##    mobs_shut: one byte per gen["mobs"] entry, 1 when within reach while every lock is shut}.
## ok means: nothing can trap the hero, everything placed can be reached, and a way on can be reached without
## anything the player may not have. Pure: runs on the generator thread.
static func mend(gen: Dictionary) -> Dictionary:
	var markers: Array = gen["ext"]["markers"]
	var pf := playfield(gen)
	var L: Level = pf["level"]
	var shut := shut_cells(pf, markers)
	var start := Vector2i(-1, -1)
	var targets: Array = []
	var of_marker: PackedInt32Array = []
	var keep := {}
	for mi in markers.size():
		var m: Dictionary = markers[mi]
		var c := Vector2i(int(m["x"]), int(m["y"]))
		match String(m["type"]):
			"Start":
				start = c
			"Spikes", "BreakableFloor":
				pass
			_:
				targets.append(c)
				of_marker.append(mi)
				keep[c.y * L.w + c.x] = true
	var probes: Array = []
	for mm: Dictionary in gen["mobs"]:
		var pc := Vector2i(int(mm["x"]), int(mm["y"]))
		probes.append(pc)
		if pc.x > 0 and pc.y > 0 and pc.x < L.w and pc.y < L.h and not keep.has(pc.y * L.w + pc.x):
			keep[pc.y * L.w + pc.x] = false        # a ladder may pass where a creature starts; stone is not cut there
	var info := {"ok": false, "score": 1 << 20, "left": {"trapped": 0, "missed": 0}, "skip": {}, "shut": {}, "mobs_shut": PackedByteArray(), "notes": []}
	gen["ext"]["mend"] = info
	if start.x < 0:
		info["notes"] = ["no entrance"]
		return info
	var res := Mend.run(shut, L.w, L.h, start, targets, keep, probes)
	for k: String in ["left", "ladders", "added", "carved", "grounded", "rounds", "ms", "notes"]:
		info[k] = res[k]
	info["cleared"] = int(res.get("cleared", 0))
	info["states"] = int(res.get("states", 1))
	info["joined"] = int(res.get("joined", 0))
	# write the changes back
	var out: PackedByteArray = res["cells"]
	var ext: PackedByteArray = gen["ext"]["cells"]
	var rows: Array = gen["grid"]
	var touched := {}
	for i in out.size():
		if out[i] != shut[i]:
			ext[i] = 72 if out[i] == Level.LADDER else 46        # 'H' or '.'
			touched[i / L.w] = true
	for y: int in touched:
		rows[y] = ext.slice(y * L.w, (y + 1) * L.w).get_string_from_ascii()
	gen["ext"]["cells"] = ext
	if not res.has("open"):
		return info
	# what is walled in for good is left out of the level; a way on must not be
	var ok: bool = res["ok"]
	var got_shut: PackedByteArray = res["shut"]
	var exits := 0
	var exits_free := 0
	for ti: int in res["sealed"]:
		info["skip"][of_marker[ti]] = true
	for ti in targets.size():
		var mi := of_marker[ti]
		if got_shut[ti] == 1:
			info["shut"][mi] = true
		if markers[mi]["type"] == "ExitDoor":
			exits += 1
			if info["skip"].has(mi):
				ok = false
			if got_shut[ti] == 1:
				exits_free += 1
	info["mobs_shut"] = res["probe_shut"]
	if exits > 0 and exits_free == 0 and ok:
		# every way on is behind a lock: fine if it is a key lock and the key is not behind it too
		ok = _key_opens_a_way(pf, markers, L, start, out, info)
	var left: Dictionary = res["left"]
	info["ok"] = ok
	info["score"] = int(left["trapped"]) + 40 * int(left["missed"]) + (0 if ok or not res["ok"] else 5000)
	return info

## With only the key locks open: can the key be had (a chest of the key room or a creature, within reach while
## everything is shut), and does a way on then lie within reach?
static func _key_opens_a_way(pf: Dictionary, markers: Array, L: Level, start: Vector2i, mended: PackedByteArray, info: Dictionary) -> bool:
	var has_key_lock := false
	var cells := mended.duplicate()
	for mi: int in pf["gates"]:
		if markers[mi]["type"] == "KeyLock":
			has_key_lock = true
			for c: Vector2i in pf["gates"][mi]:
				if cells[c.y * L.w + c.x] == Level.DOOR:
					cells[c.y * L.w + c.x] = Level.AIR
	if not has_key_lock:
		return false
	var key_at_hand := false
	for b in (info["mobs_shut"] as PackedByteArray):
		if b == 1:
			key_at_hand = true
			break
	if not key_at_hand:
		var rooms_by_uid := {}
		for r: Dictionary in L.rooms:
			rooms_by_uid[r["uid"]] = r
		for mi: int in info["shut"]:
			if String(markers[mi]["type"]).contains("Chest") and str((rooms_by_uid.get(markers[mi]["room"], {}) as Dictionary).get("id")) == "key":
				key_at_hand = true
	if not key_at_hand:
		return false
	var R := Reach.of(cells, L.w, L.h, false)
	var fwd := R.flood(PackedInt32Array([R.node_below(start.x, start.y)]))
	for m: Dictionary in markers:
		if m["type"] == "ExitDoor":
			var t := R.node_below(int(m["x"]), int(m["y"]))
			if t >= 0 and fwd[t] == 1:
				return true
	return false

## The level as it stands when play begins: breakable floors marked, plus the cells every lock and hidden wall
## fills ({"level": Level, "gates": {marker index: Array[Vector2i]}}). Pure: used by the generator thread too.
static func playfield(gen: Dictionary) -> Dictionary:
	var L := Level.from_gen(gen)
	var markers: Array = gen["ext"]["markers"]
	var rooms_by_uid := {}
	for r: Dictionary in L.rooms:
		rooms_by_uid[r["uid"]] = r
	var gates := {}
	for mi in markers.size():
		var m: Dictionary = markers[mi]
		var mx := int(m["x"])
		var my := int(m["y"])
		match String(m["type"]):
			"BreakableFloor":
				for y in range(my, my + int(m.get("h", 1))):
					for x in range(mx, mx + int(m.get("w", 1))):
						if L.t(x, y) == Level.SOLID:
							L.cells[y * L.w + x] = Level.BREAK
			"KeyLock", "AbilityLock", "HiddenDoor":
				var room: Dictionary = rooms_by_uid.get(m["room"], {})
				var cells: Array = []
				var wide := 2 if m["type"] == "HiddenDoor" else 1
				for x in range(mx, mx + wide):
					for y in range(int(room.get("y", my - 6)), int(room.get("y", my - 6)) + int(room.get("h", 12))):
						if L.t(x, y) != Level.SOLID:
							cells.append(Vector2i(x, y))
				gates[mi] = cells
	return {"level": L, "gates": gates}

## Cell types with every lock and hidden wall shut, as the hero first meets them. For Reach and Mend only: a
## door that takes an ability is marked Reach.SEAL, which Level does not know.
static func shut_cells(pf: Dictionary, markers: Array) -> PackedByteArray:
	var L: Level = pf["level"]
	var cells := L.cells.duplicate()
	for mi: int in pf["gates"]:
		var v := Level.DOOR
		match String(markers[mi]["type"]):
			"HiddenDoor": v = Level.BREAK
			"AbilityLock": v = Reach.SEAL        # (only Reach and Mend read this: a door that may never open)
		for c: Vector2i in pf["gates"][mi]:
			cells[c.y * L.w + c.x] = v
	return cells

static func _pick(rng: RandomNumberGenerator, table: Array) -> String:
	var total := 0.0
	for e: Array in table:
		total += float(e[1])
	var r := rng.randf() * total
	for e: Array in table:
		r -= float(e[1])
		if r <= 0.0:
			return String(e[0])
	return String(table[0][0])

static func populate(world: World, built: Dictionary) -> void:
	var gen: Dictionary = built["gen"]
	var decor: Dictionary = built["decor"]
	var spec: Dictionary = built["spec"]
	var eco: Dictionary = built["eco"]
	var biome := String(spec["biome"])
	var rng := RandomNumberGenerator.new()
	rng.seed = int(gen["seed"]) * 7 + 13
	var markers: Array = gen["ext"]["markers"]
	var pf := playfield(gen)
	var L: Level = pf["level"]
	world.tier = int(spec.get("tier", 1))
	world.spec = spec
	world.load_level(L, biome)
	var lv := world.lview
	var rooms_by_uid := {}
	for r: Dictionary in L.rooms:
		rooms_by_uid[r["uid"]] = r
	var taken := {}        # cells already used by an object: keeps props away
	var start := Vector2(L.w * 0.5, L.h * 0.5)
	var n_chest := 0
	for m: Dictionary in markers:
		if String(m["type"]).contains("Chest"):
			n_chest += 1
	var pile_gold := int(float(eco["gold"]["inPiles"]) / maxf(1.0, n_chest + 2.0))
	var price_scale := minf(1.4, 0.3 + 0.08 * world.tier)
	var scroll_budget := int(spec.get("scrolls", 0))
	var scrolls_placed := 0
	var loot_spots: Array = []
	# what the generator's check found out (see mend): things walled in for good are left out, and the key
	# of a key lock only goes where it can be had before the lock is open
	var fix: Dictionary = gen["ext"].get("mend", {})
	var skip: Dictionary = fix.get("skip", {})
	var at_hand: Dictionary = fix.get("shut", {})
	var checked := not fix.is_empty()
	var key_placed := false
	# ---------------------------------------------------------------- markers
	for mi in markers.size():
		var m: Dictionary = markers[mi]
		if skip.has(mi):
			continue
		var mx := int(m["x"])
		var my := int(m["y"])
		var gy := float(L.ground_y(mx, my))
		var at := Vector2(mx + 0.5, gy)
		var room: Dictionary = rooms_by_uid.get(m["room"], {})
		for dx in range(-2, 3):
			taken[Vector2i(mx + dx, int(gy) - 1)] = true
		match String(m["type"]):
			"Start":
				start = at
			"Teleporter":
				world.add_thing(Thing.make(world, "teleporter", at, {"room": m["room"]}))
			"Chest":
				var with_scroll := scrolls_placed < scroll_budget
				if with_scroll:
					scrolls_placed += 1
				var holds_key := str(room.get("id")) == "key" and not key_placed and (at_hand.has(mi) or not checked)
				key_placed = key_placed or holds_key
				world.add_thing(Thing.make(world, "chest", at, {"gold": pile_gold, "key": holds_key, "scroll": with_scroll}))
			"PaidChest":
				world.add_thing(Thing.make(world, "chest_paid", at, {"gold": pile_gold, "toll": G.prettify(900.0 * price_scale + 150.0 * G.loot_level)}))
			"CursedChest":
				world.add_thing(Thing.make(world, "chest_cursed", at, {"gold": pile_gold * 2}))
			"Merchant":
				world.add_thing(Thing.make(world, "stall", at, {}))
				var kinds: Array = [["melee"], ["bow", "shield"], ["skill"]]
				for i in 3:
					var ix := mx + (i - 1) * 3
					var iy := float(L.ground_y(ix, my))
					if absf(iy - gy) > 1.0 or L.solid(ix, int(iy) - 1):
						continue
					var it := Items.random_item(rng, kinds[i], G.loot_level + 1, 0.3)
					var pk := world.drop_item(Vector2(ix + 0.5, iy - 0.2), it, false)
					pk.price = G.prettify(float(Items.price(it)) * price_scale)
				var fx_ := mx + 5
				if not L.solid(fx_, int(gy) - 1) and absf(float(L.ground_y(fx_, my)) - gy) < 0.5:
					var food := world.drop("food", Vector2(fx_ + 0.5, gy - 0.2), 2, false)
					food.price = G.prettify(220.0 * price_scale)
			"HealFountain":
				world.add_thing(Thing.make(world, "fountain", at, {}))
				if String(spec["recipe"]) == "transition":
					var ax := mx + 2
					for dx: int in [4, -4, 5, -5, 3, -3, 6, -6, 7, -7]:
						var tx := mx + dx
						if int(L.ground_y(tx, my)) == int(gy) and _floor_free(L, tx, int(gy) - 1) and not L.solid(tx, int(gy) - 2):
							ax = tx
							break
					world.add_thing(Thing.make(world, "altar", Vector2(ax + 0.5, gy), {}))
					for dx in range(-1, 2):
						taken[Vector2i(ax + dx, int(gy) - 1)] = true
			"ExitDoor":
				var to := str(room.get("exitTo"))
				var ex: Dictionary = (spec.get("exits", {}) as Dictionary).get(to, (spec.get("exits", {}) as Dictionary).get("next-a", {}))
				world.add_thing(Thing.make(world, "exit", at, {"to": ex.get("to", ""), "label": ex.get("label", "Onward"), "tint": ex.get("tint", Color(0.6, 0.8, 1.0))}))
			"KeyLock", "AbilityLock", "HiddenDoor":
				var cells: Array = pf["gates"][mi]
				var kind := {"KeyLock": "lock_key", "AbilityLock": "lock_rune", "HiddenDoor": "hidden"}[m["type"]] as String
				world.add_thing(Thing.make(world, kind, at, {"cells": cells}))
			"Spikes":
				world.add_thing(Thing.make(world, "spikes", Vector2(mx, gy), {"w": int(m.get("w", 1))}))
				for dx in range(0, int(m.get("w", 1)) + 1):
					taken[Vector2i(mx + dx, int(gy) - 1)] = true
			"EliteSpot":
				var em := world.spawn_mob(_pick(rng, ROSTERS[String(spec["group"])]["melee"]), at, world.tier + 1, true)
				em.loot_scroll = "any"
				em.loot_gold = 150
				em.loot_motes = 3
			"BossSpot":
				var bm := world.spawn_mob("bellwarden", at, world.tier, false)
				bm.home = at
				world.boss = bm
				world.add_thing(Thing.make(world, "bell", Vector2(at.x, float(_ceiling(L, mx, int(gy) - 2))), {}))
			"RandomLoot":
				loot_spots.append(at)
				if rng.randf() < 0.3:
					world.drop("food", at + Vector2(0, -0.2), 1, false)
				else:
					world.drop_gold(at + Vector2(0, -0.2), rng.randi_range(25, 60), false)
	# scrolls the chests could not carry lie in the open, far from the entrance
	if scrolls_placed < scroll_budget:
		var rooms_far: Array = []
		for r: Dictionary in L.rooms:
			if str(r.get("type")) == "Combat":
				var c := Vector2(float(r["x"]) + float(r["w"]) * 0.5, float(r["y"]) + float(r["h"]) * 0.5)
				rooms_far.append([c.distance_to(start), r])
		rooms_far.sort_custom(func(p: Array, q: Array): return float(p[0]) > float(q[0]))
		var ri := 0
		while scrolls_placed < scroll_budget and (not loot_spots.is_empty() or ri < rooms_far.size()):
			var sat := Vector2.ZERO
			if not loot_spots.is_empty():
				sat = loot_spots.pop_back()
			else:
				var r: Dictionary = rooms_far[ri][1]
				ri += 1
				var sx := int(r["x"]) + int(r["w"]) / 2
				var sy := int(r["y"]) + int(r["h"]) / 2
				var tries := 0
				while L.solid(sx, sy) and tries < 6:
					sy -= 1
					tries += 1
				if L.solid(sx, sy):
					continue
				sat = Vector2(sx + 0.5, float(L.ground_y(sx, sy)))
			var sp := world.drop("scroll", sat + Vector2(0, -0.3), 1, false)
			sp.stat = G.STATS[rng.randi_range(0, 2)]
			scrolls_placed += 1
	# ---------------------------------------------------------------- enemies
	var roster: Dictionary = ROSTERS.get(String(spec["group"]), ROSTERS["undercroft"])
	var mobs_in: Array = gen["mobs"]
	var per_mob := float(eco["gold"]["perMob"]) * 0.5
	var mote_every := 4
	var idx := 0
	var key_needed := false
	for m: Dictionary in markers:
		if m["type"] == "KeyLock":
			key_needed = true
	key_needed = key_needed and not key_placed
	var mobs_at_hand: PackedByteArray = fix.get("mobs_shut", PackedByteArray())
	var spare_holder: Mob = null
	var mob_i := -1
	for mm: Dictionary in mobs_in:
		mob_i += 1
		var kind := String(mm["kind"])
		var id := _pick(rng, roster.get(kind, roster["melee"]))
		var def: Dictionary = MobDefs.def(id)
		var cx := int(mm["x"])
		var cy := int(mm["y"])
		var at := Vector2(cx + 0.5, float(L.ground_y(cx, cy)))
		if def.get("fly", false):
			# flyers hover in open air: slide down from the generator's cell until the body fits
			var fy := cy
			var tries := 0
			while tries < 6 and (L.solid(cx, fy) or L.solid(cx, fy - 1)):
				fy += 1
				tries += 1
			if L.solid(cx, fy) or L.solid(cx, fy - 1):
				continue
			at = Vector2(cx + 0.5, fy + 0.95)
		if at.distance_to(start) < 9.0:
			continue
		var elite := bool(mm.get("elite", false)) and bool(def.get("can_elite", true))
		var mob := world.spawn_mob(id, at, int(mm.get("tier", world.tier)), elite)
		mob.loot_gold = int(round(per_mob * float(def.get("gold", 1.0)) * rng.randf_range(0.7, 1.3))) if rng.randf() < 0.75 else 0
		idx += 1
		if idx % mote_every == 0:
			mob.loot_motes = 1
		if elite:
			mob.loot_scroll = "any"
			mob.loot_motes = 3
			mob.loot_gold = 150
		# the key is carried by something the hero can get at while the lock is still shut
		if key_needed and (not checked or (mob_i < mobs_at_hand.size() and mobs_at_hand[mob_i] == 1)):
			if elite:
				mob.loot_key = true
				key_needed = false
			elif spare_holder == null:
				spare_holder = mob
	if key_needed:
		if spare_holder != null:
			spare_holder.loot_key = true
		else:
			world.drop("key", start + Vector2(1.5, -0.3), 1, false)
	# ---------------------------------------------------------------- dressing
	_dress(world, L, decor, rng, biome, taken, start)
	world.spawn_hero(start)
	world.start_cell = start

static func _ceiling(L: Level, x: int, y: int) -> int:
	var yy := y
	while yy > 0 and not L.solid(x, yy):
		yy -= 1
	return yy + 1

static func _floor_free(L: Level, x: int, y: int) -> bool:
	return L.t(x, y) == Level.AIR and L.t(x, y + 1) == Level.SOLID

static func _dress(world: World, L: Level, decor: Dictionary, rng: RandomNumberGenerator, biome: String, taken: Dictionary, start: Vector2) -> void:
	var lv := world.lview
	var pal := lv.prop_pal
	var floor_table: Array = FLOOR_PROPS.get(biome, FLOOR_PROPS["undercroft"])
	# torches: the generator's own plus sconces on back walls at head height, spaced out
	var torch_at: Array = []
	for pr: Dictionary in decor.get("props", []):
		if pr["kind"] == "torch":
			torch_at.append(Vector2i(int(pr["x"]), int(pr["y"])))
	for r: Dictionary in L.rooms:
		var want := maxi(1, int(round(float(r["w"]) / 15.0)))
		var tries := 0
		var placed := 0
		while placed < want and tries < 40:
			tries += 1
			var x := rng.randi_range(int(r["x"]) + 2, int(r["x"]) + int(r["w"]) - 3)
			var y := rng.randi_range(int(r["y"]) + 2, int(r["y"]) + int(r["h"]) - 3)
			if L.t(x, y) != Level.AIR or not lv.has_back_wall(x, y):
				continue
			if not (L.solid(x, y + 3) and not L.solid(x, y + 2) and not L.solid(x, y + 1) and not L.solid(x, y - 1)):
				continue
			var ok := true
			for t: Vector2i in torch_at:
				if absi(t.x - x) < 11 and absi(t.y - y) < 7:
					ok = false
					break
			if ok:
				torch_at.append(Vector2i(x, y))
				placed += 1
	for t: Vector2i in torch_at:
		if L.t(t.x, t.y) != Level.AIR:
			continue
		if lv.has_back_wall(t.x, t.y):
			world.add_thing(Thing.make(world, "torch", Vector2(t.x + 0.5, t.y + 0.5), {}))
		elif _floor_free(L, t.x, int(L.ground_y(t.x, t.y)) - 1):
			world.add_thing(Thing.make(world, "brazier", Vector2(t.x + 0.5, float(L.ground_y(t.x, t.y))), {}))
		taken[Vector2i(t.x, int(L.ground_y(t.x, t.y)) - 1)] = true
	# floor junk
	for j: Dictionary in decor.get("floorJunk", []):
		var x := int(j["x"])
		var y := int(j["y"])
		if rng.randf() > 0.62 or taken.has(Vector2i(x, y)) or not _floor_free(L, x, y):
			continue
		if Vector2(x + 0.5, y + 1.0).distance_to(start) < 3.0:
			continue
		taken[Vector2i(x, y)] = true
		var kind := _pick(rng, floor_table)
		var variant := rng.randi_range(0, 3)
		var at := Vector2(x + 0.5 + rng.randf_range(-0.25, 0.25), y + 1.0)
		if kind in BREAKABLE:
			world.add_thing(Thing.make(world, "breakable", at, {"prop": kind, "variant": variant}))
		else:
			var front := kind == "fern" and rng.randf() < 0.4
			lv.add_prop(kind, variant, at * K.CELL, 11 if front else -6, rng.randf() < 0.5, 1.0)
	# wall junk: hanging things under ceilings, mounted things on the back wall
	for j: Dictionary in decor.get("wallJunk", []):
		var x := int(j["x"])
		var y := int(j["y"])
		if rng.randf() > 0.4 or L.t(x, y) != Level.AIR:
			continue
		var size := int(j.get("size", 1))
		var under_ceiling := L.t(x, y - 1) == Level.SOLID
		var kind := ""
		var variant := rng.randi_range(0, 14)
		var at := Vector2(x + 0.5, y) * K.CELL
		if under_ceiling:
			if biome == "cistern" and rng.randf() < 0.6:
				kind = "vine"
			else:
				kind = ["chain", "chain", "banner", "web", "shackle"][rng.randi_range(0, 4)]
			if kind == "web":
				at = Vector2(x, y) * K.CELL
			# keep long hanging props out of the walkway
			var clear := 0
			while clear < 7 and not L.solid(x, y + clear):
				clear += 1
			if clear < 4 and kind != "web" and kind != "shackle":
				continue
			if kind == "chain":
				variant = mini(variant % 5, maxi(0, clear - 3)) + 5 * rng.randi_range(0, 2)
			if kind == "banner" and clear < 6:
				variant = 0
		else:
			if not lv.has_back_wall(x, y):
				continue
			at = Vector2(x + 0.5, y + 0.5) * K.CELL
			if biome == "foundry":
				kind = ["pipe", "pipe", "grate", "shelf", "shackle"][rng.randi_range(0, 4)]
			elif size >= 2:
				kind = ["shelf", "shackle", "banner"][rng.randi_range(0, 2)]
			else:
				kind = "shackle"
			if kind == "banner":
				at = Vector2(x + 0.5, y) * K.CELL
		var spr := lv.add_prop(kind, variant, at, -32, false, 0.82)
		if spr and kind == "chain" and (variant / 5) % 3 == 1:
			lv.add_light(at + Vector2(0, 14 + (variant % 5) * 9 + 6), 70.0, 0.7, lv.biome["light"], false, true)
	# wall stamps: windows, statues, pillars
	for j: Dictionary in decor.get("wallStamps", []):
		var x := int(j["x"])
		var y := int(j["y"])
		if rng.randf() > 0.5 or L.t(x, y) != Level.AIR or not lv.has_back_wall(x, y):
			continue
		var gy := int(L.ground_y(x, y))
		var cy := _ceiling(L, x, y)
		var hgt := gy - cy
		var roll := rng.randf()
		if roll < 0.3 and hgt >= 4 and hgt <= 9 and _floor_free(L, x, gy - 1) and not taken.has(Vector2i(x, gy - 1)):
			lv.add_prop("pillar", hgt * K.CELL, Vector2(x + 0.5, gy) * K.CELL, -34, false, 0.8)
		elif roll < 0.55 and gy - y <= 3 and _floor_free(L, x, gy - 1) and not taken.has(Vector2i(x, gy - 1)):
			lv.add_prop("statue", rng.randi_range(0, 1), Vector2(x + 0.5, gy) * K.CELL, -33, rng.randf() < 0.5, 0.85)
			taken[Vector2i(x, gy - 1)] = true
		elif hgt >= 4 and lv.has_back_wall(x, y - 1) and lv.has_back_wall(x, y + 1) and biome != "cistern":
			var wy := clampi(y, cy + 1, gy - 3)
			lv.add_prop("window", 0, Vector2(x + 0.5, wy + 0.5) * K.CELL, -38, false, 1.0)
	# vegetation
	for j: Dictionary in decor.get("vegetation", []):
		var x := int(j["x"])
		var y := int(j["y"])
		if L.t(x, y) != Level.AIR:
			continue
		if L.t(x, y + 1) == Level.SOLID:
			lv.add_prop("fern" if biome != "cistern" or rng.randf() < 0.5 else "mushroom", rng.randi_range(0, 5), Vector2(x + 0.5, y + 1.0) * K.CELL, 11 if rng.randf() < 0.5 else -6, rng.randf() < 0.5, 1.0)
		elif L.t(x, y - 1) == Level.SOLID:
			lv.add_prop("vine", rng.randi_range(0, 7), Vector2(x + 0.5, y) * K.CELL, 11, false, 1.0)
	# ground mist
	for j: Dictionary in decor.get("smoke", []):
		if rng.randf() < 0.5:
			lv.add_mist(Vector2(int(j["x"]), int(j["y"]) + 1) * K.CELL, int(j.get("w", 4)) * K.CELL)
