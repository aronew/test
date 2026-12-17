extends RefCounted
## Builds a generated stage and tours it: one screenshot per room type, for visual review.
## Args: --biome=undercroft --recipe=start --seed=11

func run(h) -> void:
	var w: World = h.world
	G.new_run(7)
	G.godmode = true
	var biome := String(h.args.get("biome", "undercroft"))
	var group := biome if biome != "belfry" else "undercroft"
	var spec := {"biome": biome, "group": group, "recipe": String(h.args.get("recipe", "start")), "seed": int(h.args.get("seed", "11")), "tier": 1,
		"exits": {"next-a": {"to": "cistern", "label": "Drowned Cisterns"}, "next-b": {"to": "foundry", "label": "Cinder Foundry"}, "next": {"to": "x", "label": "Onward"}}}
	var t0 := Time.get_ticks_msec()
	var built := Stage.generate(spec)
	var t1 := Time.get_ticks_msec()
	h.expect("stage generated", built["ok"])
	Stage.populate(w, built)
	print("generate %d ms, populate %d ms, mobs %d, things %d, lights %d" % [t1 - t0, Time.get_ticks_msec() - t1, w.mobs.size(), w.things.size(), w.lview.lights.get_child_count()])
	var hero: Hero = w.hero
	for m: Mob in w.mobs:
		m.sleeping = true
	await h.ticks(40)
	await h.shot("st_start")
	var seen := {}
	var n := 0
	for t: Thing in w.things:
		if seen.has(t.kind) or t.kind in ["torch", "breakable", "brazier"]:
			continue
		seen[t.kind] = true
		hero.teleport(t.p + Vector2(-1.5, 0) if t.kind != "spikes" else t.p + Vector2(-2, 0))
		w.cam = hero.p * K.CELL + Vector2(0, -34)
		await h.ticks(30)
		await h.shot("st_%s" % t.kind)
		n += 1
	# a combat room with enemies awake
	var best: Mob = null
	for m: Mob in w.mobs:
		if m.def["ai"] == "melee" and (best == null or m.p.distance_to(hero.p) < 1.0):
			best = m
	if best:
		hero.teleport(best.p + Vector2(-4, 0))
		w.cam = hero.p * K.CELL + Vector2(0, -34)
		await h.ticks(50)
		await h.shot("st_combat")
	if h.args.has("mend"):
		# what the repair added (ladders, cuts), for a look: --mend=6 takes that many shots
		var re := RegEx.new()
		re.compile("(ladder at|ladder through the block at|cut \\d+ at) (\\d+), (\\d+)(?:\\.\\.(\\d+))?")
		var shots := 0
		for note: String in built["gen"]["ext"]["mend"]["notes"]:
			var m := re.search(note)
			if m == null or shots >= int(h.args["mend"]):
				continue
			var x := int(m.get_string(2))
			var y := int(m.get_string(4)) if m.get_string(4) != "" else int(m.get_string(3))
			print("  shot %d: %s" % [shots, note])
			hero.stand_at(Vector2(x + 0.5, float(y + 1)))
			w.cam = hero.p * K.CELL + Vector2(0, -34)
			await h.ticks(40)
			await h.shot("st_mend_%d" % shots)
			shots += 1
	h.expect("hero alive", hero.st != Hero.St.DEAD)
