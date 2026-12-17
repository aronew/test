extends RefCounted
## Builds many stages and checks what was placed: nothing inside walls, nothing floating, keys for locks,
## the scroll budget, at least one way out. Args: --seeds=8

func _standing(L: Level, p: Vector2) -> String:
	var cx := int(floor(p.x))
	var cy := int(floor(p.y - 0.5))
	if L.solid(cx, cy):
		return "inside a wall"
	var below := L.t(cx, int(floor(p.y + 0.1)))
	if below != Level.SOLID and below != Level.ONEWAY and below != Level.BREAK and below != Level.DOOR:
		return "floating"
	return ""

func run(h) -> void:
	var w: World = h.world
	var n_seeds := int(h.args.get("seeds", "6"))
	var combos := [["undercroft", "undercroft", "start"], ["cistern", "cistern", "standard"], ["foundry", "foundry", "standard"],
		["undercroft", "undercroft", "transition"], ["cistern", "cistern", "transition"], ["foundry", "foundry", "transition"], ["belfry", "undercroft", "boss"]]
	var problems := 0
	var built_n := 0
	var worst_ms := 0
	for combo: Array in combos:
		for s in n_seeds:
			var seed: int = 1000 + s * 37 + String(combo[2]).hash() % 50
			var spec := {"biome": combo[0], "group": combo[1], "recipe": combo[2], "seed": seed, "tier": 1, "scrolls": 3 if combo[2] in ["start", "standard"] else 0,
				"exits": {"next-a": {"to": "a", "label": "A"}, "next-b": {"to": "b", "label": "B"}, "next": {"to": "n", "label": "N"}}}
			G.new_run(seed)
			var t0 := Time.get_ticks_msec()
			var built: Dictionary = Stage.generate(spec)
			if not built.get("ok", false):
				print("  FAIL build ", combo, " seed ", seed)
				problems += 1
				continue
			Stage.populate(w, built)
			worst_ms = maxi(worst_ms, Time.get_ticks_msec() - t0)
			built_n += 1
			var L := w.level
			var tag := "%s/%s/%d" % [combo[0], combo[2], seed]
			var bad: Array = []
			var hero: Hero = w.hero
			if not hero.free_at(hero.p, hero.hh):
				bad.append("hero starts inside a wall")
			if _standing(L, hero.p) != "":
				bad.append("hero start " + _standing(L, hero.p))
			var exits := 0
			var key_locks := 0
			var key_sources := 0
			var scrolls := 0
			for t: Thing in w.things:
				match t.kind:
					"chest", "chest_paid", "chest_cursed", "teleporter", "exit", "fountain", "altar", "stall", "breakable", "brazier":
						var r := _standing(L, t.p)
						if r != "":
							bad.append("%s %s at %s" % [t.kind, r, t.p])
				if t.kind == "exit":
					exits += 1
					if String(t.data.get("to", "")) == "":
						bad.append("exit without a destination")
				if t.kind == "lock_key":
					key_locks += 1
					if t.cells_of().is_empty():
						bad.append("key lock without cells")
				if t.kind == "lock_rune" and t.cells_of().is_empty():
					bad.append("rune lock without cells")
				if t.kind == "chest" and t.data.get("key", false):
					key_sources += 1
				if t.kind == "chest" and t.data.get("scroll", false):
					scrolls += 1
			for m: Mob in w.mobs:
				if not m.free_at(m.p, m.hh):
					bad.append("%s inside a wall at %s" % [m.id, m.p])
				elif not bool(m.def.get("fly", false)) and _standing(L, m.p) == "floating" and not L.solid(int(m.p.x), int(m.p.y + 1.1)):
					bad.append("%s floating at %s" % [m.id, m.p])
				if m.loot_key:
					key_sources += 1
			for e in w.ents:
				if e is Pickup:
					if L.solid(int(floor(e.p.x)), int(floor(e.p.y - 0.2))):
						bad.append("%s pickup inside a wall at %s" % [e.kind, e.p])
					if e.kind == "scroll":
						scrolls += 1
			if exits < 1:
				bad.append("no exit")
			if key_locks > 0 and key_sources < 1:
				bad.append("key lock but no key")
			if int(spec["scrolls"]) > 0 and scrolls != int(spec["scrolls"]):
				bad.append("scrolls %d, wanted %d" % [scrolls, int(spec["scrolls"])])
			if combo[2] == "boss" and w.boss == null:
				bad.append("no boss")
			if combo[2] == "transition":
				var alt := 0
				var fo := 0
				for t: Thing in w.things:
					alt += 1 if t.kind == "altar" else 0
					fo += 1 if t.kind == "fountain" else 0
				if alt != 1 or fo < 1:
					bad.append("rest stop altar %d fountain %d" % [alt, fo])
			if not bad.is_empty():
				problems += bad.size()
				print("  ", tag, ": ", bad.slice(0, 6))
			await h.ticks(2)
	print("  stages built: %d, slowest build+populate %d ms, problems %d" % [built_n, worst_ms, problems])
	h.expect("every stage built", built_n == combos.size() * n_seeds)
	h.expect("no placement problems", problems == 0)
