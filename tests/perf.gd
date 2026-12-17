extends RefCounted
## CPU cost of a busy screen: script time per frame (process + physics) and draw calls, in a generated
## stage with creatures awake around the hero. Run headless for script cost alone; with --gfx the process
## figure also contains rendering (a software rasteriser in CI). Args: --biome= --recipe=

func run(h) -> void:
	var w: World = h.world
	G.new_run(7)
	G.godmode = true
	var biome := String(h.args.get("biome", "cistern"))
	var spec := {"biome": biome, "group": biome, "recipe": String(h.args.get("recipe", "standard")), "seed": 23, "tier": 1,
		"density": 1.2, "exits": {"next-a": {"to": "x", "label": "X"}, "next-b": {"to": "x", "label": "X"}, "next": {"to": "x", "label": "X"}}}
	var built := Stage.generate(spec)
	h.expect("stage generated", built["ok"])
	Stage.populate(w, built)
	await h.ticks(30)
	# stand where the most creatures are within a screen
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
	# the engine reports the worst frame of each wall-clock second: let the stage build leave that window
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2500:
		await h.ticks(1)
	var proc := 0.0
	var phys := 0.0
	var proc_max := 0.0
	var phys_max := 0.0
	var draws := 0.0
	var frames := 600
	var redraws := [0]
	h.hero.rig.draw.connect(func(): redraws[0] += 1)
	for i in frames:
		if i % 9 == 0:
			Inp.v_tap("attack")
		if i % 70 == 0:
			Inp.v_tap("roll")
		if i % 120 == 0:
			Inp.v_tap("jump")
		await h.ticks(1)
		var a := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		var b := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		proc += a; phys += b
		proc_max = maxf(proc_max, a); phys_max = maxf(phys_max, b)
		if b > 12.0 or a > 12.0:
			print("      slow frame %d: process %.1f ms, physics %.1f ms, ents %d, mobs %d, things %d, hero %s" % [i, a, b, w.ents.size(), w.mobs.size(), w.things.size(), str(h.hero.p)])
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	print("    %s: %d creatures in the stage, %d within a screen of the hero, %d nodes" % [biome, w.mobs.size(), best_n, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	print("    worst frame per second: process %.2f ms (peak %.2f), physics %.2f ms (peak %.2f); draw calls %.0f" % [proc / frames, proc_max, phys / frames, phys_max, draws / frames])
	print("    hero rig redrawn in %d of %d frames (drawing code %s part of the measurement)" % [redraws[0], frames, "is" if redraws[0] > frames / 2 else "is NOT"])
	# under a software rasteriser the process figure includes rendering, so only judge it when headless
	if DisplayServer.get_name() == "headless":
		h.expect("worst frames stay well inside a 60 Hz frame", (proc + phys) / frames < 12.0)
	G.godmode = false
