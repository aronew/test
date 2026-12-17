extends RefCounted
## Enemy placement (port of the level kit's mobs.js).
##
##   platforms: maximal floor runs inside Combat rooms (hidden rooms excluded), width >= 4, with their vertical clearance
##   budgets:   pfMax   = max(1, round(wid/6 * (0.6 + 0.4*density)))
##              roomMax = (2 + 0.55*platforms + sum(width)/30) * density;  total = sum(roomMax)
##   roster:    each row gets round(total * U(0.95,1.05) * qf / sum(qf)) (at least 1, at most maxSpawn), in roster order
##   platform:  hard limits, then best of 0.6*wid - 10*mobsOnIt + rand(10), -15 if wid < 7 (+10 for small-ledge types)
##   tiers:     levelTier + round(extraTiers * room depth / deepest room)
##   elites:    (rand < eliteWanderChance) + extraElites; candidates at depth >= 3, spread apart
##
## No class_name on purpose:  const Mobs = preload("res://src/gen/mobs.gd")

const Rng = preload("res://src/gen/rng.gd")

const MIN_PLATFORM: int = 4

## Generic archetypes with the measured median costs and needs. Row keys the placer reads:
##   kind (String)        what to spawn
##   qf (float)           quantity factor: share of the level budget
##   minPfSize (int)      narrowest platform it accepts (0 for flyers)
##   pfCost (float)       how much platform / room budget one of them uses
##   canBeElite (bool)    may be promoted to an elite
##   flying (bool)        spawns up to 3 cells above the platform instead of on it
##   smallPlatforms (bool) prefers ledges narrower than 7
##   minPfHeight (int)    optional: minimum clearance above the platform
##   maxSpawn (int)       optional: cap on the count
## `life` and `power` are carried for the game, the placer ignores them.
const DEFAULT_ROSTER: Array = [
	{"kind": "melee", "qf": 2.0, "minPfSize": 8, "pfCost": 1.0, "canBeElite": true, "life": 150, "power": 10},
	{"kind": "ranged", "qf": 1.5, "minPfSize": 5, "pfCost": 1.0, "canBeElite": true, "life": 120, "power": 12},
	{"kind": "flyer", "qf": 1.0, "minPfSize": 0, "pfCost": 0.3, "canBeElite": false, "life": 40, "power": 10, "flying": true},
	{"kind": "charger", "qf": 0.8, "minPfSize": 10, "pfCost": 1.0, "canBeElite": true, "life": 140, "power": 15},
	{"kind": "bomber", "qf": 0.6, "minPfSize": 6, "pfCost": 1.5, "canBeElite": true, "life": 110, "power": 15, "smallPlatforms": true},
	{"kind": "shielder", "qf": 0.5, "minPfSize": 10, "pfCost": 1.4, "canBeElite": true, "life": 200, "power": 10},
]

const CH_WALL: int = 35      # '#'
const CH_AIR: int = 46       # '.'
const CH_ONEWAY: int = 61    # '='


static func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	if v is bool:
		return v
	if v is int or v is float:
		return v != 0
	if v is String:
		return not v.is_empty()
	return true


## Floor runs enemies may stand on. `grid` is the merged level as row-major ASCII bytes (w*h); cells outside are wall.
## Returns [{room (index into rooms), left, wid, y, minHeight}].
static func platforms(grid: PackedByteArray, w: int, h: int, rooms: Array) -> Array:
	var out: Array = []
	for ri: int in rooms.size():
		var r: Dictionary = rooms[ri]
		if r["type"] != "Combat" or r["hidden"]:
			continue
		var rx: int = r["x"]
		var ry: int = r["y"]
		var rw: int = r["w"]
		var rh: int = r["h"]
		for y: int in range(ry + 1, ry + rh - 1):
			var x0: int = -1
			for x: int in range(rx + 1, rx + rw):
				var ok: bool = false
				if x < rx + rw - 1 and _at(grid, w, h, x, y) == CH_AIR:
					var below: int = _at(grid, w, h, x, y + 1)
					ok = (below == CH_WALL or below == CH_ONEWAY) and _at(grid, w, h, x, y - 1) != CH_WALL
				if ok and x0 < 0:
					x0 = x
				if not ok and x0 >= 0:
					var wid: int = x - x0
					if wid >= MIN_PLATFORM:
						var hh: int = 0
						var k: int = y
						var mid: int = x0 + (wid >> 1)
						while k > ry and _at(grid, w, h, mid, k) != CH_WALL:
							hh += 1
							k -= 1
						out.append({"room": ri, "left": x0, "wid": wid, "y": y, "minHeight": hh})
					x0 = -1
	return out


static func _at(grid: PackedByteArray, w: int, h: int, x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= w or y >= h:
		return CH_WALL
	return grid[y * w + x]


## Place enemies. `rooms` is the level's rooms array (uid, type, hidden, x, y, w, h, depth).
## o: density (1), roster (DEFAULT_ROSTER), tier (1), extraTiers (2), minTotal (off),
##    eliteWanderChance (0.3), extraElites (0)
## Returns { mobs:[{kind, x, y, room, tier, elite, canBeElite}], platforms:int, budget:int }.
static func place(grid: PackedByteArray, w: int, h: int, rooms: Array, rng: Rng, o: Dictionary = {}) -> Dictionary:
	var v: Variant = o.get("density")
	var density: float = float(v) if v != null else 1.0
	v = o.get("roster")
	var roster: Array = v if (v is Array and not v.is_empty()) else DEFAULT_ROSTER
	v = o.get("tier")
	var level_tier: Variant = v if v != null else 1
	if level_tier is float and level_tier == floor(level_tier):
		level_tier = int(level_tier)   # JSON numbers arrive as floats; keep whole tiers as ints
	v = o.get("extraTiers")
	var extra_tiers: float = float(v) if v != null else 2.0

	var pfs: Array = platforms(grid, w, h, rooms)
	var pn: int = pfs.size()
	var p_room := PackedInt32Array()
	var p_wid := PackedInt32Array()
	var p_height := PackedInt32Array()
	var p_max := PackedFloat64Array()
	var p_mobs: Array = []                 # roster rows standing on each platform
	p_room.resize(pn)
	p_wid.resize(pn)
	p_height.resize(pn)
	p_max.resize(pn)
	# rooms in order of their first platform (JS Map insertion order)
	var room_slot: Dictionary = {}         # room index -> slot
	var slot_count := PackedInt32Array()
	var slot_width := PackedInt32Array()
	for i: int in pn:
		var p: Dictionary = pfs[i]
		p_room[i] = p["room"]
		p_wid[i] = p["wid"]
		p_height[i] = p["minHeight"]
		p_mobs.append([])
		p_max[i] = float(maxi(1, Rng.js_round(float(p_wid[i]) / 6.0 * (0.6 + 0.4 * density))))
		if not room_slot.has(p_room[i]):
			room_slot[p_room[i]] = slot_count.size()
			slot_count.append(0)
			slot_width.append(0)
		var sl: int = room_slot[p_room[i]]
		slot_count[sl] += 1
		slot_width[sl] += p_wid[i]
	var p_slot := PackedInt32Array()
	p_slot.resize(pn)
	for i: int in pn:
		p_slot[i] = room_slot[p_room[i]]
	var room_max := PackedFloat64Array()
	var room_used := PackedFloat64Array()
	var total: float = 0.0
	for sl: int in slot_count.size():
		var m: float = (2.0 + 0.55 * float(slot_count[sl]) + float(slot_width[sl]) / 30.0) * density
		room_max.append(float(Rng.js_round(m)))
		room_used.append(0.0)
		total += m
	v = o.get("minTotal")
	if _truthy(v):
		total = maxf(total, float(v))

	var sum_qf: float = 0.0
	for row: Dictionary in roster:
		sum_qf += float(row["qf"])
	for row: Dictionary in roster:
		var qf: float = float(row["qf"])
		var n: int = Rng.js_round(total * (0.95 + 0.1 * rng.next_float()) * qf / sum_qf)
		if qf > 0.0 and n == 0:
			n = 1
		v = row.get("maxSpawn")
		if _truthy(v):
			n = mini(n, int(v))
		var min_size: float = float(row.get("minPfSize", 0))
		var cost: float = float(row.get("pfCost", 0))
		v = row.get("minPfHeight")
		var min_height: float = float(v) if _truthy(v) else 0.0
		var has_min_height: bool = _truthy(v)
		var small: bool = _truthy(row.get("smallPlatforms"))
		var list := PackedInt32Array()
		list.resize(pn)
		for i: int in pn:
			list[i] = i
		rng.shuffle_ints(list)
		for i: int in n:
			var keep := PackedInt32Array()
			for pi: int in list:
				if float(p_wid[pi]) >= min_size and (not has_min_height or float(p_height[pi]) >= min_height) \
						and room_used[p_slot[pi]] + cost <= room_max[p_slot[pi]] and p_max[pi] >= cost:
					keep.append(pi)
			list = keep
			if list.is_empty():
				break
			var best: int = -1
			var bs: float = -1e9
			for pi: int in list:
				var wid: int = p_wid[pi]
				var adj: float
				if small:
					adj = 10.0 if wid < 7 else (-5.0 if wid > 10 else 0.0)
				else:
					adj = -15.0 if wid < 7 else 0.0
				var sc: float = 0.6 * float(wid) - float(10 * p_mobs[pi].size()) + float(rng.next_int(10)) + adj
				if sc > bs:
					bs = sc
					best = pi
			# best stays -1 only if every score is NaN, which cannot happen
			p_mobs[best].append(row)
			p_max[best] = p_max[best] - cost
			room_used[p_slot[best]] = room_used[p_slot[best]] + cost

	var max_d: int = 1
	for r: Dictionary in rooms:
		max_d = maxi(max_d, int(r.get("depth", 0)))
	var mobs: Array = []
	var mob_depth := PackedInt32Array()
	for pi: int in pn:
		var on: Array = p_mobs[pi]
		var n: int = on.size()
		if n == 0:
			continue
		var p: Dictionary = pfs[pi]
		var room: Dictionary = rooms[p_room[pi]]
		var depth: int = int(room.get("depth", 0))
		var wid: int = p_wid[pi]
		var sp: float = float(wid - 2) / float(n)
		rng.shuffle(on)
		var base: float = floor(float(p["left"]) + float(wid) / 2.0)
		for i: int in n:
			var row: Dictionary = on[i]
			var x: int = Rng.js_round(base - float(n - 1) * sp / 2.0 + float(i) * sp)
			if sp > 2.0:
				x += rng.next_int(3) - 1
			var y: int = p["y"]
			if _truthy(row.get("flying")):
				y = int(p["y"]) - mini(3, int(p["minHeight"]) - 1)
			var tier_add: int = Rng.js_round(extra_tiers * float(depth) / float(max_d))
			mobs.append({
				"kind": row["kind"], "x": x, "y": y, "room": room["uid"],
				"tier": level_tier + tier_add, "elite": false, "canBeElite": _truthy(row.get("canBeElite")),
			})
			mob_depth.append(depth)

	v = o.get("eliteWanderChance")
	var wander: float = float(v) if v != null else 0.3
	var n_elite: int = (1 if rng.chance(wander) else 0)
	v = o.get("extraElites")
	if _truthy(v):
		n_elite += int(v)
	var elites: Array = []
	for k: int in n_elite:
		var best: int = -1
		var bs: float = -1e9
		for mi: int in mobs.size():
			var mob: Dictionary = mobs[mi]
			if not mob["canBeElite"] or mob["elite"]:
				continue
			if mob_depth[mi] < 3:
				continue
			var sc: float = rng.next_float()
			for e: Dictionary in elites:
				var d: float = Rng.js_hypot(float(int(e["x"]) - int(mob["x"])), float(int(e["y"]) - int(mob["y"])))
				sc -= 100.0 if d < 10.0 else (20.0 if d < 20.0 else (5.0 if d < 40.0 else 0.0))
			if sc > bs:
				bs = sc
				best = mi
		if best >= 0:
			mobs[best]["elite"] = true
			mobs[best]["tier"] += 1
			elites.append(mobs[best])
	return {"mobs": mobs, "platforms": pn, "budget": Rng.js_round(total)}
