extends RefCounted
## The boss against a hero who keeps away: it must close the gap with its leap and ring its bell.
## (Its two close-range blows are covered by tests/duel.gd.)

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

func run(h) -> void:
	var w: World = h.world
	G.new_run(5)
	G.godmode = true
	var m: Mob = w.spawn_mob("bellwarden", Vector2(34.5, 16.0), 3, false)
	var seen := {}
	var t := 0
	while t < 60 * 60:
		var hero: Hero = h.hero
		var dx := m.p.x - hero.p.x
		h.release_all()
		# back away to about eight cells, turning round at the walls
		if absf(dx) < 7.0:
			var away := -1 if dx > 0.0 else 1
			if (away < 0 and hero.p.x < 6.0) or (away > 0 and hero.p.x > 63.0):
				away = -away
				if absf(dx) < 3.0:
					Inp.v_tap("roll")
			h.press("right" if away > 0 else "left")
		if m.st == Mob.St.WINDUP or m.st == Mob.St.LEAP:
			seen[String((m.cur.get("d", {}) as Dictionary).get("id", "?"))] = true
		await h.ticks(1)
		t += 1
		if is_nan(m.p.x) or m.p.x < 0.0 or m.p.x > 70.0 or m.p.y > 17.0:
			h.expect("boss stays in the arena", false)
			break
	h.release_all()
	print("    attacks seen in 60 s: ", seen.keys())
	for id in ["toll", "leap"]:
		h.expect("boss uses " + id, seen.has(id))
	G.godmode = false
