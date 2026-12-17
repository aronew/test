extends RefCounted
## The last stretch of a run: enter the Belfry, wake the boss, kill it, take the exit, reach the victory screen.

func run(h) -> void:
	var run: Run = h.main.run
	var scr: Screens = h.main.screens
	run.external = false
	G.max_difficulty = 0
	G.difficulty = 0
	run.start()
	await h.until(func(): return run.state == Run.S.TITLE, 900)
	scr.activate("begin")
	await h.until(func(): return run.state == Run.S.PLAY, 300)
	run.depth = 2
	run.visited = ["ramparts", "cisterns", "belfry"]
	G.loot_level = 3
	run.load_stage("belfry")
	await h.ticks(30)
	await h.until(func(): return run.state == Run.S.PLAY, 1200)
	var w: World = h.world
	h.expect("boss present", w.boss != null)
	var ex: Thing = null
	for t: Thing in w.things:
		if t.kind == "exit":
			ex = t
	h.expect("exit present", ex != null)
	h.expect("exit sealed while the boss lives", ex != null and not ex.can_interact())
	print("    boss tier %d hp %d, hero hp %d" % [w.boss.tier, int(w.boss.max_hp), int(G.max_hp)])
	G.godmode = true
	# stand on the boss's own floor, in plain sight (arenas differ: six cells to the left may be a pit or a wall)
	var L := w.level
	var spot: Vector2 = w.boss.p + Vector2(-6.0, 0.0)
	for off: float in [-6.0, 6.0, -4.0, 4.0, -8.0, 8.0, -3.0, 3.0]:
		var x: float = w.boss.p.x + off
		var gy := float(L.ground_y(int(floor(x)), int(floor(w.boss.p.y - 0.5))))
		if absf(gy - w.boss.p.y) < 0.6 and not L.solid(int(floor(x)), int(floor(gy - 0.5))) and L.los(w.boss.center(), Vector2(x, gy - 0.8)):
			spot = Vector2(x, gy)
			break
	print("    run seed %d, hero placed %.1f cells from the boss" % [run.run_seed, spot.x - w.boss.p.x])
	h.hero.teleport(spot)
	w.cam = h.hero.p * K.CELL
	await h.until(func(): return run.boss_started, 300)
	h.expect("boss fight starts when seen", run.boss_started)
	await h.secs(1.5)
	await h.shot("boss_intro")
	await h.secs(3.0)
	await h.shot("boss_fight")
	var slain := [false]
	w.boss_slain.connect(func(_m): slain[0] = true)
	var b := w.boss
	b.take_hit({"dmg": b.max_hp * 0.5, "crit": true, "dir": 1, "kb": 0.0, "src": "melee", "item": G.weapons[0]})
	await h.secs(1.5)
	h.expect("boss enrages below 55%", b.enraged)
	await h.shot("boss_enraged")
	b.take_hit({"dmg": b.max_hp, "crit": true, "dir": 1, "kb": 0.0, "src": "melee", "item": G.weapons[0]})
	await h.secs(1.0)
	await h.shot("boss_slain")
	h.expect("boss slain signal", slain[0])
	await h.secs(3.0)
	h.expect("exit opens", ex != null and ex.can_interact())
	h.expect("spoils collected or lying about", G.motes > 0 or w.ents.size() > 0)
	var wins := G.wins
	w.request_exit(ex)
	await h.secs(1.5)
	h.expect("victory", run.state == Run.S.VICTORY and scr.mode == "victory" and G.wins == wins + 1)
	h.expect("next gloam unlocked", G.max_difficulty == 1)
	await h.shot("boss_victory")
	G.godmode = false
