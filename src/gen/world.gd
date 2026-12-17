extends RefCounted
## The run graph (port of the level kit's world.js): biomes in depth layers, a rest stop (transition) on every
## edge, boss levels as chokepoints.
##
##   depth 0: one start biome; depths 1-2: 4-6 biomes each; depth 3: boss; depths 4-5: 3-4 each; depth 6: boss;
##   depth 7: 3-4; depth 8: boss (end of the run).
##   Each biome has 2-4 exits into the next depth (or the boss). About half the extra exits are locked behind one
##   of four permanent ability keys or a difficulty level. Exits from a boss fan out to every biome of the next band.
##
##   const World = preload("res://src/gen/world.gd")
##   var run := World.build(seed)
##   # for each biome b: LevelGen.build({recipe = b.recipe, seed = ..., mobs = {density = b.density, tier = b.tier,
##   #     extraTiers = b.extraTiers, eliteWanderChance = b.eliteWanderChance}, recipeOpts = {elite = b.eliteRoomChance}})

const Rng = preload("res://src/gen/rng.gd")

const KEYS: Array = ["ability-climb", "ability-teleport", "ability-smash", "ability-walljump"]
const LAYOUT: Array = [
	{"n": [1, 1]}, {"n": [4, 6]}, {"n": [4, 5]}, {"boss": [2, 4]}, {"n": [3, 4]}, {"n": [3, 4]},
	{"boss": [2, 3]}, {"n": [3, 4]}, {"boss": [1, 3], "last": true},
]


## o: tierPerDepth (3)
## Returns {
##   seed,
##   biomes:[{id, depth, kind ("start"|"biome"|"boss"), recipe ("start"|"standard"|"boss"), density, lootLevel, tier,
##            extraTiers, eliteRoomChance, eliteWanderChance, scrolls, exits:[biome id]}],
##   edges:[{from, to, lock (null | "ability-*" | "difficulty-N"), via (rest stop id)}],
##   rests:[{id, recipe:"transition", between:[from, to], forge, bankChance, fountainBrokenFromDifficulty}],
##   keys:[the four ability keys] }
static func build(seed: int, o: Dictionary = {}) -> Dictionary:
	var rng := Rng.new(seed)
	var layers: Array = []
	var next_id: int = 0
	var v: Variant = o.get("tierPerDepth")
	var tier_per_depth: int = int(v) if (v != null and int(v) != 0) else 3
	for d: int in LAYOUT.size():
		var lay: Dictionary = LAYOUT[d]
		var boss: bool = lay.has("boss")
		var span: Array = lay["boss"] if boss else lay["n"]
		var n: int = rng.range_incl(span[0], span[1])
		var row: Array = []
		for i: int in n:
			var elites_by_room: bool = rng.chance(0.5)
			var b: Dictionary = {}
			b["id"] = "b" + str(next_id)
			next_id += 1
			b["depth"] = d
			b["kind"] = "start" if d == 0 else ("boss" if boss else "biome")
			b["recipe"] = "start" if d == 0 else ("boss" if boss else "standard")
			b["density"] = 0 if boss else Rng.js_to_fixed2(0.55 + rng.next_float() * 0.65)
			b["lootLevel"] = Rng.js_round(1.0 + 0.75 * float(d))
			b["tier"] = 1 + tier_per_depth * d
			b["extraTiers"] = 0 if boss else rng.range_incl(2, 6)
			if boss:
				b["eliteRoomChance"] = 0
				b["eliteWanderChance"] = 0
			else:
				b["eliteRoomChance"] = Rng.js_to_fixed2(0.4 + rng.next_float() * 0.6) if elites_by_room else 0
				b["eliteWanderChance"] = Rng.js_to_fixed2(rng.next_float() * 0.2) if elites_by_room else Rng.js_to_fixed2(0.5 + rng.next_float() * 0.5)
			b["scrolls"] = 0 if boss else rng.range_incl(2, 4)
			b["exits"] = []
			row.append(b)
		layers.append(row)
	var edges: Array = []
	for d: int in layers.size() - 1:
		var next: Array = layers[d + 1]
		for b: Dictionary in layers[d]:
			var shuffled: Array = rng.shuffle(next.duplicate())
			var take: int
			if b["kind"] == "boss" or next[0]["kind"] == "boss":
				take = next.size() if b["kind"] == "boss" else rng.range_incl(1, mini(2, next.size()))
			else:
				take = rng.range_incl(2, mini(4, next.size()))
			var targets: Array = shuffled.slice(0, take)
			for i: int in targets.size():
				var t: Dictionary = targets[i]
				var lock: Variant = null
				if i != 0 and rng.chance(0.5):
					if rng.chance(0.75):
						lock = rng.pick(KEYS)
					else:
						lock = "difficulty-" + str(rng.range_incl(1, 3))
				edges.append({"from": b["id"], "to": t["id"], "lock": lock, "via": "rest-" + b["id"] + "-" + t["id"]})
				b["exits"].append(t["id"])
	# every node needs an unlocked way in
	for d: int in range(1, layers.size()):
		for t: Dictionary in layers[d]:
			var open: bool = false
			for e: Dictionary in edges:
				if e["to"] == t["id"] and e["lock"] == null:
					open = true
					break
			if open:
				continue
			var src: Dictionary = rng.pick(layers[d - 1])
			var found: Variant = null
			for e: Dictionary in edges:
				if e["from"] == src["id"] and e["to"] == t["id"]:
					found = e
					break
			if found != null:
				found["lock"] = null
			else:
				edges.append({"from": src["id"], "to": t["id"], "lock": null, "via": "rest-" + src["id"] + "-" + t["id"]})
				src["exits"].append(t["id"])
	var biomes: Array = []
	var depth_of: Dictionary = {}
	for row: Array in layers:
		for b: Dictionary in row:
			biomes.append(b)
			depth_of[b["id"]] = b["depth"]
	var rests: Array = []
	for e: Dictionary in edges:
		rests.append({"id": e["via"], "recipe": "transition", "between": [e["from"], e["to"]], "forge": true,
			"bankChance": Rng.js_to_fixed2(float(int(depth_of[e["from"]]) + 1) / 7.0), "fountainBrokenFromDifficulty": 1})
	return {"seed": seed, "biomes": biomes, "edges": edges, "rests": rests, "keys": KEYS.duplicate()}
