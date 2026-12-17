extends RefCounted
## Close-ups of combat moments for visual review: hero swings, impacts, a creature's strike, a kill.
## Args: --mob=<id> --weapon=<id>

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
	G.weapons[0] = Items.make(String(h.args.get("weapon", "saber")), 1)
	G.godmode = true
	var id := String(h.args.get("mob", "husk"))
	var m: Mob = w.spawn_mob(id, Vector2(23.2, 16.0), 3, false)
	m.sleeping = true
	await h.ticks(20)
	# hero combo: a frame from each strike
	for i in 3:
		Inp.v_tap("attack")
		await h.ticks(5)
		await h.snap("fx_swing%d_a" % i)
		await h.ticks(4)
		await h.snap("fx_swing%d_b" % i)
		await h.ticks(9)
	await h.ticks(40)
	# the creature's turn
	m.sleeping = false
	var n := 0
	var t := 0
	var was := m.st
	while t < 600 and n < 4:
		await h.ticks(1)
		t += 1
		if m.st == Mob.St.WINDUP and m.tele_on and n == 0:
			await h.snap("fx_mob_tele")
			n = 1
		if was == Mob.St.WINDUP and m.st != Mob.St.WINDUP and n >= 1:
			await h.ticks(2)
			await h.snap("fx_mob_strike_a")
			await h.ticks(3)
			await h.snap("fx_mob_strike_b")
			n = 4
		was = m.st
	# kill
	m.take_hit({"dmg": m.max_hp * 2.0, "crit": true, "dir": 1, "kb": 0.0, "src": "melee", "item": G.weapons[0]})
	await h.ticks(4)
	await h.snap("fx_kill_a")
	await h.ticks(8)
	await h.snap("fx_kill_b")
