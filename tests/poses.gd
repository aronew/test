extends RefCounted
## Pose sheet: captures the hero in each animation state for visual review (tools/sheet.py tiles the crops).

func level() -> Array:
	var rows := []
	for y in 30:
		var r := ""
		for x in 160:
			r += "#" if (y >= 24 or x < 2 or x > 157 or y < 2) else "."
		rows.append(r)
	for y in range(14, 24):
		var r: String = rows[y]
		rows[y] = r.substr(0, 120) + "H" + r.substr(121)
	for y in range(20, 24):
		var r: String = rows[y]
		rows[y] = r.substr(0, 135) + "####" + r.substr(139)
	return rows

func start() -> Vector2:
	return Vector2(8.5, 24.0)

func run(h) -> void:
	var hero: Hero = h.hero
	G.new_run(7)
	G.godmode = true
	h.world.lview.add_light(Vector2(20 * 24, 21 * 24), 170.0, 1.2, Color(1.0, 0.7, 0.4), true, true)
	await h.ticks(40)
	await h.snap("p_idle")
	h.press("right")
	for i in 6:
		await h.ticks(5 if i > 0 else 30)
		await h.snap("p_run%d" % i)
	h.press("jump")
	await h.ticks(8)
	await h.snap("p_jump_up")
	await h.ticks(10)
	h.release("jump")
	await h.snap("p_jump_top")
	await h.ticks(10)
	await h.snap("p_fall")
	await h.until(func(): return hero.on_ground, 120)
	await h.ticks(2)
	await h.snap("p_land")
	h.tap("roll")
	await h.ticks(5)
	await h.snap("p_roll1")
	await h.ticks(7)
	await h.snap("p_roll2")
	await h.ticks(7)
	await h.snap("p_roll3")
	h.release("right")
	await h.ticks(40)
	# saber chain
	for n in 3:
		h.tap("attack")
		await h.ticks(4)
		await h.snap("p_atk%d_wind" % n)
		await h.until(func(): return hero.combat.phase == 2, 60)
		await h.ticks(1)
		await h.snap("p_atk%d_hit" % n)
		await h.ticks(3)
		await h.snap("p_atk%d_follow" % n)
		await h.until(func(): return hero.combat.phase == 0, 60)
	await h.ticks(50)
	h.tap("attack2")
	await h.ticks(12)
	await h.snap("p_bow_draw")
	await h.ticks(8)
	await h.snap("p_bow_loose")
	await h.ticks(40)
	hero.teleport(Vector2(120.5, 24.0))
	h.press("up")
	await h.ticks(30)
	await h.snap("p_ladder")
	h.release("up")
	hero.teleport(Vector2(133.5, 24.0))
	await h.ticks(10)
	h.press("right")
	h.tap("jump")
	await h.ticks(12)
	h.tap("jump")
	await h.until(func(): return hero.st == Hero.St.MANTLE, 60)
	await h.ticks(3)
	await h.snap("p_mantle1")
	await h.ticks(7)
	await h.snap("p_mantle2")
	h.release("right")
	await h.ticks(40)
	hero.hurt(5.0, hero.p.x + 1.0)
	await h.ticks(4)
	await h.snap("p_hurt")
	await h.ticks(60)
	hero.die()
	await h.ticks(45)
	await h.snap("p_dead")
