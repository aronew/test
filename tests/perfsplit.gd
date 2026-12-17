extends RefCounted
## Where the per-frame script time goes: the same crowded screen with parts switched off in turn.
## process/physics are the engine's worst frame per second; "whole loop" is the true average per frame.

func _sample(h, secs: float) -> Array:
	var t0 := Time.get_ticks_msec()
	var p := 0.0
	var q := 0.0
	var n := 0
	var i := 0
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		if i % 9 == 0:
			Inp.v_tap("attack")
		i += 1
		await h.ticks(1)
		if Time.get_ticks_msec() - t0 > 1200:      # skip the window that still holds the previous setting
			p += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			q += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			n += 1
	return [p / maxf(1.0, n), q / maxf(1.0, n), float(Time.get_ticks_msec() - t0) / maxf(1.0, i)]

func run(h) -> void:
	var w: World = h.world
	G.new_run(7)
	G.godmode = true
	var spec := {"biome": "cistern", "group": "cistern", "recipe": "standard", "seed": 23, "tier": 1,
		"density": 1.2, "exits": {"next-a": {"to": "x", "label": "X"}, "next-b": {"to": "x", "label": "X"}, "next": {"to": "x", "label": "X"}}}
	var built := Stage.generate(spec)
	Stage.populate(w, built)
	await h.ticks(30)
	var best: Mob = null
	var best_n := 0
	for m: Mob in w.mobs:
		var n := 0
		for o: Mob in w.mobs:
			if absf(o.p.x - m.p.x) < 13.0 and absf(o.p.y - m.p.y) < 7.0:
				n += 1
		if n > best_n:
			best_n = n
			best = m
	h.hero.teleport(best.p + Vector2(-2.0, 0.0))
	w.cam = h.hero.p * K.CELL
	for m: Mob in w.mobs:
		m.sleeping = true           # a steady scene: nobody dies or wanders off between samples
	var hud: Hud = h.main.hud
	var base: Array = await _sample(h, 3.4)
	print("    baseline               process %.2f  physics %.2f   whole loop avg %.2f ms" % base)
	hud.visible = false
	var a: Array = await _sample(h, 3.4)
	print("    without HUD            process %.2f  physics %.2f   whole loop avg %.2f ms" % a)
	hud.visible = true
	w.fx.visible = false
	a = await _sample(h, 3.4)
	print("    without effects        process %.2f  physics %.2f   whole loop avg %.2f ms" % a)
	w.fx.visible = true
	w.lview.visible = false
	a = await _sample(h, 3.4)
	print("    without level view     process %.2f  physics %.2f   whole loop avg %.2f ms" % a)
	w.lview.visible = true
	w.layer_ents.visible = false
	a = await _sample(h, 3.4)
	print("    without characters     process %.2f  physics %.2f   whole loop avg %.2f ms" % a)
	w.layer_ents.visible = true
	w.paused = true
	a = await _sample(h, 3.4)
	print("    world paused           process %.2f  physics %.2f   whole loop avg %.2f ms" % a)
	w.paused = false
	G.godmode = false
