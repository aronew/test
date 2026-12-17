extends RefCounted
## Game-flow walk-through: title, begin, HUD, pause, settings, map, reliquary, a rest stop, death and victory screens.
## Saves a screenshot of each so the UI can be reviewed.

func run(h) -> void:
	var run: Run = h.main.run
	var scr: Screens = h.main.screens
	run.external = false
	G.bank = 60
	G.unlocks = []
	run.start()
	await h.until(func(): return run.state == Run.S.TITLE, 900)
	h.expect("title reached", run.state == Run.S.TITLE)
	await h.secs(1.2)
	await h.shot("ui_title")
	scr.activate("reliquary")
	await h.secs(0.5)
	scr.sel = 1
	scr.activate()
	await h.secs(0.3)
	await h.shot("ui_reliquary")
	h.expect("unlock bought", G.has_unlock("rune"))
	scr.back()
	scr.activate("settings")
	await h.secs(0.4)
	await h.shot("ui_settings")
	scr.back()
	scr.activate("controls")
	await h.secs(0.4)
	await h.shot("ui_controls")
	scr.back()
	scr.activate("begin")
	await h.until(func(): return run.state == Run.S.PLAY, 300)
	h.expect("play started", run.state == Run.S.PLAY)
	await h.secs(1.0)
	await h.shot("ui_card")
	G.damage_hero(38.0, h.world.tick)
	G.add_gold(1234)
	G.add_motes(7)
	G.keys = 1
	G.skills[0] = Items.make("firepot", 2, ["keen"])
	G.skills[1] = Items.make("frost", 1)
	G.inventory_changed.emit()
	h.press("right")
	await h.secs(0.9)
	h.release("right")
	await h.tap("skill1")
	await h.secs(0.6)
	await h.tap("attack2")
	await h.secs(3.2)
	await h.shot("ui_hud")
	# an item on the floor shows its card
	var pk: Pickup = h.world.drop_item(h.hero.p + Vector2(0.4, -0.5), Items.make("maul", 3, ["searing", "brutal"], 1), false)
	await h.secs(1.0)
	await h.shot("ui_item")
	pk.dead = true
	run.pause()
	await h.secs(0.4)
	await h.shot("ui_pause")
	scr.activate("map")
	await h.secs(0.4)
	await h.shot("ui_map")
	scr.close_all()
	await h.secs(0.2)
	h.expect("resumed", not h.world.paused and Inp.enabled)
	# the way back to the entrance, from the pause menu: asks once, then takes the hero there
	run.pause()
	await h.secs(0.3)
	var moved_from: Vector2 = h.hero.p
	scr.activate("entrance")
	h.expect("going back asks first", scr.mode == "pause" and h.hero.p == moved_from)
	await h.secs(0.2)
	await h.shot("ui_pause_back")
	scr.activate("entrance")
	await h.secs(0.5)
	h.expect("back at the entrance", scr.mode == "" and h.hero.p.distance_to(h.world.start_cell) < 0.6 and h.hero.on_ground
		and moved_from.distance_to(h.world.start_cell) > 2.0)
	# leave through the first exit
	var ex: Thing = null
	for t: Thing in h.world.things:
		if t.kind == "exit":
			ex = t
			break
	h.expect("an exit exists", ex != null)
	if ex:
		h.world.request_exit(ex)
		await h.secs(0.6)
		await h.shot("ui_loading")
		await h.until(func(): return run.state == Run.S.PLAY, 900)
		h.expect("rest stop loaded", run.resting and h.world.level.recipe == "transition" or run.resting)
		await h.secs(1.2)
		await h.shot("ui_rest")
		var n_alt := 0
		var n_stall := 0
		for t: Thing in h.world.things:
			n_alt += 1 if t.kind == "altar" else 0
			n_stall += 1 if t.kind == "stall" else 0
		h.expect("rest stop has an altar", n_alt >= 1)
		h.expect("rest stop has a merchant", n_stall >= 1)
		for t: Thing in h.world.things:
			if t.kind == "exit":
				h.world.request_exit(t)
				break
		await h.secs(0.5)
		await h.until(func(): return run.state == Run.S.PLAY, 1200)
		h.expect("second area loaded", run.depth == 1 and not run.resting)
		print("    area ", run.area_id, " tier ", h.world.tier, " mobs ", h.world.mobs.size(), " things ", h.world.things.size())
		await h.secs(1.5)
		await h.shot("ui_area2")
	# death
	G.damage_hero(99999.0, h.world.tick)
	h.hero.die()
	await h.until(func(): return scr.mode == "dead", 400)
	h.expect("death screen", scr.mode == "dead")
	await h.secs(1.2)
	await h.shot("ui_dead")
	scr.activate("again")
	await h.until(func(): return run.state == Run.S.PLAY, 1200)
	h.expect("new run after death", run.state == Run.S.PLAY and run.depth == 0 and G.hp == G.max_hp)
	run._victory()
	await h.secs(1.6)
	await h.shot("ui_victory")
	h.expect("victory screen", scr.mode == "victory")
