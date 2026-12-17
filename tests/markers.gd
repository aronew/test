extends RefCounted
## Lists marker and room type counts per recipe (generator sanity probe).
const LevelGen = preload("res://src/gen/level_gen.gd")
func run(h) -> void:
	for combo: Array in [["undercroft", "start"], ["cistern", "standard"], ["foundry", "standard"], ["undercroft", "transition"], ["cistern", "transition"], ["foundry", "transition"], ["undercroft", "boss"]]:
		for seed: int in [5, 6]:
			var g: Dictionary = LevelGen.build({"group": combo[0], "recipe": combo[1], "seed": seed, "mobs": {"tier": 1}})
			if not g.get("ok", false):
				print(combo, " seed ", seed, " FAILED")
				continue
			var mc := {}
			for m: Dictionary in g["ext"]["markers"]:
				mc[m["type"]] = int(mc.get(m["type"], 0)) + 1
			var rc := {}
			var exits := []
			for r: Dictionary in g["ext"]["rooms"] if g["ext"].has("rooms") else g["rooms"]:
				rc[str(r.get("type"))] = int(rc.get(str(r.get("type")), 0)) + 1
				if r.get("exitTo") != null:
					exits.append(str(r.get("exitTo")))
			print(combo, " seed ", seed, " size ", g["w"], "x", g["h"], " mobs ", (g["mobs"] as Array).size(), "\n   markers ", mc, "\n   rooms ", rc, " exits ", exits)
	await h.ticks(1)
