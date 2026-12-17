extends RefCounted
## Bestiary sheet: every creature near the hero, captured idle and mid-attack.

func level() -> Array:
	var rows := []
	for y in 30:
		var r := ""
		for x in 200:
			r += "#" if (y >= 24 or x < 2 or x > 197 or y < 4) else "."
		rows.append(r)
	return rows

func start() -> Vector2:
	return Vector2(10.5, 24.0)

func run(h) -> void:
	var hero: Hero = h.hero
	var w: World = h.world
	G.new_run(7)
	G.godmode = true
	var ids := ["husk", "stalker", "archer", "ram", "wisp", "sapper", "bulwark", "shade", "spitter"]
	var x := 16.0
	var i := 0
	for id in ids:
		w.lview.add_light(Vector2(x * 24, 20 * 24), 170.0, 1.1, Color(1.0, 0.75, 0.45), true, true)
		var m := w.spawn_mob(id, Vector2(x, 24.0 if id != "wisp" else 21.0), 1, i == 6)
		m.sleeping = true
		x += 7.0
		i += 1
	w.drop("gold", Vector2(12, 23), 5)
	w.drop("gold", Vector2(13, 23), 25)
	w.drop("mote", Vector2(14, 23), 1)
	await h.ticks(30)
	var n := 0
	for cx in [14.0, 21.0, 28.0, 35.0, 42.0, 49.0, 56.0, 63.0, 70.0]:
		hero.teleport(Vector2(cx, 24.0))
		hero.facing = 1
		w.cam = hero.p * K.CELL + Vector2(30, -34)
		for m: Mob in w.mobs:
			m.sleeping = absf(m.p.x - cx) > 5.0
		await h.ticks(25)
		await h.snap("z%d_a" % n)
		await h.until(func(): return w.mobs.any(func(mm): return mm.st == Mob.St.WINDUP and mm.cast_progress() > 0.7), 240)
		await h.snap("z%d_b" % n)
		await h.until(func(): return w.mobs.any(func(mm): return mm.st == Mob.St.RECOVER or mm.st == Mob.St.RUSH or mm.st == Mob.St.LEAP or mm.st == Mob.St.DASH), 60)
		await h.ticks(2)
		await h.snap("z%d_c" % n)
		n += 1
