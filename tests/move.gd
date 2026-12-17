extends RefCounted
## Movement envelope test: checks the hero against the level kit's numbers.

func level() -> Array:
	var rows := []
	for y in 40:
		var r := ""
		for x in 120:
			r += "#" if (y >= 34 or x < 2 or x > 117 or y < 2) else "."
		rows.append(r)
	# a 5-cell wall step (double jump + mantle), a 2-cell ledge, a one-way, a ladder, a roll gap
	_box(rows, 60, 29, 66, 33, "#")
	_box(rows, 72, 32, 76, 33, "#")
	_box(rows, 80, 30, 86, 30, "=")
	_box(rows, 90, 26, 90, 33, "H")
	_box(rows, 91, 26, 96, 26, "=")
	_box(rows, 100, 20, 103, 32, "#")
	_box(rows, 100, 33, 103, 33, "r")
	return rows

func _box(rows: Array, x0: int, y0: int, x1: int, y1: int, ch: String) -> void:
	for y in range(y0, y1 + 1):
		var r: String = rows[y]
		rows[y] = r.substr(0, x0) + ch.repeat(x1 - x0 + 1) + r.substr(x1 + 1)

func start() -> Vector2:
	return Vector2(6.5, 34.0)

func run(h) -> void:
	var hero: Hero = h.hero
	await h.ticks(5)
	h.expect("starts on the ground", hero.on_ground)
	# --- run speed
	h.press("right")
	await h.ticks(60)
	var x0 := hero.p.x
	await h.ticks(60)
	h.check("run speed (cells/s)", hero.p.x - x0, 9.86, 0.1)
	h.release("right")
	await h.ticks(20)
	# --- full jump
	var y0 := hero.p.y
	h.press("jump")
	var top := y0
	var t := 0
	await h.ticks(1)
	while t < 200:
		await h.ticks(1)
		t += 1
		top = minf(top, hero.p.y)
		if hero.on_ground:
			break
	h.release("jump")
	h.check("jump apex, held (cells)", y0 - top, 1.95, 0.05)
	h.check("jump airtime (s)", (t + 1) / 60.0, 0.567, 0.04)
	await h.ticks(10)
	# --- tap jump
	top = hero.p.y
	await h.tap("jump", 1)
	for i in 80:
		await h.ticks(1)
		top = minf(top, hero.p.y)
	h.check("jump apex, tap (cells)", y0 - top, 1.24, 0.06)
	# --- double jump at the apex
	h.press("jump")
	await h.ticks(4)
	top = y0
	var did := false
	for i in 160:
		await h.ticks(1)
		top = minf(top, hero.p.y)
		if not did and hero.v.y >= 0.0 and not hero.on_ground:
			h.release("jump")
			await h.ticks(1)
			h.press("jump")
			did = true
		if did and hero.on_ground:
			break
	h.release("jump")
	h.check("double jump apex (cells)", y0 - top, 3.85, 0.08)
	await h.ticks(10)
	# --- running jump reach
	hero.teleport(Vector2(10.5, 34.0))
	await h.ticks(4)
	h.press("right")
	await h.ticks(70)
	x0 = hero.p.x
	h.press("jump")
	await h.ticks(2)
	await h.until(func(): return hero.on_ground, 200)
	h.check("running jump reach (cells)", hero.p.x - x0, 5.6, 0.35)
	h.release("jump")
	h.release("right")
	await h.ticks(20)
	# --- roll distance and i-frames
	x0 = hero.p.x
	await h.tap("roll")
	h.expect("roll is invulnerable", hero.invuln > 0)
	await h.ticks(50)
	h.check("roll distance (cells)", hero.p.x - x0, 6.0, 0.8)
	# --- 5-cell wall: double jump + mantle
	hero.teleport(Vector2(57.0, 34.0))
	await h.ticks(4)
	h.press("right")
	await h.ticks(6)
	h.press("jump")
	await h.until(func(): return hero.v.y >= -0.01 and not hero.on_ground, 60)
	h.release("jump")
	await h.ticks(1)
	h.press("jump")
	await h.until(func(): return hero.on_ground and hero.st == Hero.St.NORMAL, 200)
	h.release("jump")
	h.check("climbs a 5-cell wall (feet y)", hero.p.y, 29.0, 0.01)
	await h.shot("move_mantle")
	h.release("right")
	# --- 2-cell ledge with one jump
	hero.teleport(Vector2(69.5, 34.0))
	await h.ticks(4)
	h.press("right")
	await h.ticks(4)
	h.press("jump")
	await h.until(func(): return hero.on_ground and hero.st == Hero.St.NORMAL and hero.p.y < 33.0, 200)
	h.check("single jump clears a 2-cell ledge", hero.p.y, 32.0, 0.01)
	h.release_all()
	# --- one-way: jump up through, then drop
	hero.teleport(Vector2(83.0, 34.0))
	await h.ticks(4)
	h.press("jump")
	await h.ticks(3)
	await h.until(func(): return hero.v.y >= 0.0, 60)
	h.release("jump")
	await h.ticks(1)
	h.press("jump")
	await h.until(func(): return hero.on_ground, 200)
	h.release("jump")
	h.check("lands on a one-way from below", hero.p.y, 30.0, 0.01)
	h.press("down")
	await h.ticks(2)
	await h.tap("jump")
	h.release("down")
	await h.until(func(): return hero.on_ground and hero.p.y > 31.0, 200)
	h.check("drops through a one-way", hero.p.y, 34.0, 0.01)
	# --- ladder
	hero.teleport(Vector2(90.5, 34.0))
	await h.ticks(4)
	h.press("up")
	await h.until(func(): return hero.on_ground and hero.p.y < 27.0, 300)
	h.release("up")
	h.check("climbs a ladder to its top", hero.p.y, 26.0, 0.01)
	h.press("down")
	await h.until(func(): return hero.on_ground and hero.p.y > 33.0, 300)
	h.release("down")
	h.check("climbs back down", hero.p.y, 34.0, 0.01)
	# --- roll gap
	hero.teleport(Vector2(97.5, 34.0))
	await h.ticks(4)
	h.press("right")
	await h.ticks(30)
	h.check("a roll gap blocks walking", hero.p.x, 99.7, 0.05)
	await h.tap("roll")
	await h.until(func(): return hero.st == Hero.St.NORMAL and hero.p.x > 104.0, 240)
	h.expect("rolls through the gap", hero.p.x > 104.0 and hero.hh > 1.0)
	h.release_all()
	await h.ticks(10)
	await h.shot("move_end")
