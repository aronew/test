extends RefCounted
## Each creature fights a simple scripted hero on flat ground: walk in, strike, roll through telegraphed blows.
## Reports the time to kill and the damage taken, and checks every creature can hurt and be killed.
## Args: --only=<mob id>  --shots (save a screenshot of each wind-up)

func level() -> Array:
	var rows: Array = []
	for y in 22:
		var s := ""
		for x in 70:
			s += "#" if (y >= 16 or y == 0 or x == 0 or x == 69) else "."
		rows.append(s)
	return rows

func start() -> Vector2:
	return Vector2(20.5, 16.0)

func _fight(h, id: String, tier: int, elite: bool, weapon: String, max_secs: float) -> Dictionary:
	var w: World = h.world
	for m: Mob in w.mobs:
		m.dead = true
	for e in w.ents:
		e.dead = true
	await h.ticks(3)
	G.new_run(5)
	G.weapons[0] = Items.make(weapon, 1)
	G.godmode = false
	h.hero.teleport(start())
	h.hero.st = Hero.St.NORMAL
	h.hero.invuln = 0
	var def: Dictionary = MobDefs.def(id)
	var at := Vector2(30.5, 12.0 if def.get("fly", false) else 16.0)
	var m: Mob = w.spawn_mob(id, at, tier, elite)
	var hp0 := G.hp
	var t := 0
	var hits_taken := 0
	var last_hp := G.hp
	var seen_skills := {}
	var shots := 0
	var roll_wait := 0
	while t < int(max_secs * 60.0) and not m.dead and m.st != Mob.St.DEAD and h.hero.st != Hero.St.DEAD:
		var hero: Hero = h.hero
		var dx := m.p.x - hero.p.x
		var dist := absf(dx)
		var dir := 1 if dx > 0 else -1
		h.release_all()
		if m.st == Mob.St.WINDUP:
			seen_skills[String((m.cur.get("d", {}) as Dictionary).get("id", "?"))] = true
			if h.args.has("shots") and m.tele_on and shots < 6 and t % 20 == 0:
				shots += 1
				await h.shot("duel_%s_%d" % [id, shots])
		var danger := m.st == Mob.St.WINDUP and m.tele_on
		if roll_wait > 0:
			roll_wait -= 1
		if danger and dist < float((m.cur.get("d", {}) as Dictionary).get("reach", 2.0)) + 1.5 and hero.roll_cd <= 0 and roll_wait <= 0 and m.cast_progress() > 0.78:
			# roll through the blow, toward the far side
			h.press("right" if dir > 0 else "left")
			Inp.v_tap("roll")
			roll_wait = 30
		elif dist > 1.6:
			h.press("right" if dir > 0 else "left")
		else:
			if hero.facing != dir:
				h.press("right" if dir > 0 else "left")
			Inp.v_tap("attack")
		if def.get("fly", false) and m.p.y < hero.p.y - 2.2 and dist < 2.0 and hero.on_ground:
			Inp.v_tap("jump")
		await h.ticks(1)
		t += 1
		if G.hp < last_hp - 0.5:
			hits_taken += 1
		last_hp = G.hp
	h.release_all()
	return {"dead": m.dead or m.st == Mob.St.DEAD, "secs": t / 60.0, "taken": hp0 - G.hp, "hits": hits_taken, "skills": seen_skills.keys(), "hero_dead": h.hero.st == Hero.St.DEAD, "mob_hp": m.hp, "mob_max": m.max_hp}

func run(h) -> void:
	var ids: Array = ["husk", "stalker", "archer", "ram", "wisp", "sapper", "bulwark", "shade", "spitter"]
	if h.args.has("only"):
		ids = [String(h.args["only"])]
	for id: String in ids:
		var r: Dictionary = await _fight(h, id, 1, false, "saber", 30.0)
		print("  %-10s killed=%s in %.1fs  hero took %.0f (%d hits)  skills %s" % [id, r["dead"], r["secs"], r["taken"], r["hits"], r["skills"]])
		h.expect("%s can be killed" % id, r["dead"])
		h.expect("%s used its attacks" % id, (r["skills"] as Array).size() >= 1)
		h.expect("%s does not kill a careful hero" % id, not r["hero_dead"])
	if not h.args.has("only"):
		var r2: Dictionary = await _fight(h, "husk", 1, true, "saber", 45.0)
		print("  elite husk killed=%s in %.1fs  hero took %.0f (%d hits)" % [r2["dead"], r2["secs"], r2["taken"], r2["hits"]])
		h.expect("elite husk can be killed", r2["dead"])
		G.godmode = true
		var r3: Dictionary = await _fight(h, "bellwarden", 1, false, "saber", 120.0)
		G.godmode = false
		print("  bellwarden killed=%s in %.1fs  left %.0f/%.0f  skills %s" % [r3["dead"], r3["secs"], r3["mob_hp"], r3["mob_max"], r3["skills"]])
		h.expect("the boss can be killed", r3["dead"])
		h.expect("the boss uses at least 3 attacks", (r3["skills"] as Array).size() >= 3)
