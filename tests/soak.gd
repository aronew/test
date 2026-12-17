extends RefCounted
## Soak: a clumsy bot plays every area through the real run loop. It walks, jumps, drops, fights whatever
## is near, drinks, presses interact at anything that offers a prompt and starts a new run when it dies.
## Not a balance test: it exists to shake out script errors, stuck states and things leaving the level.
## Args: --secs=<sim seconds per area> (default 75) --god

var h
var rn: Run
var scr: Screens
var rng := RandomNumberGenerator.new()
var dir := 1
var last_x := 0.0
var stuck := 0
var jump_left := 0
var drop_left := 0
var bad := 0
var idle := 0
var fix := 0
var hops := 0
var notes: Array = []

func run_test_area(id: String, depth: int, secs: float) -> void:
	rn.depth = depth
	G.loot_level = 1 + depth
	rn.visited = ["ramparts", id]
	rn.load_stage(id)
	await h.ticks(30)
	await h.until(func(): return rn.state == Run.S.PLAY, 1500)
	var w: World = h.world
	_outfit(depth)
	var kc := [0]
	var on_kill := func(_m): kc[0] += 1
	w.mob_killed.connect(on_kill)
	var br := [0, 0, 0]
	var deaths := 0
	var t := 0
	var total := int(secs * 60.0)
	var rooms_max := 0
	var loads := 0
	var first_death := -1
	while t < total:
		await h.ticks(1)
		t += 1
		if rn.state == Run.S.DEAD:
			deaths += 1
			if first_death < 0:
				first_death = t
			h.release_all()
			await h.secs(2.5)
			scr.activate("again")
			await h.ticks(30)
			await h.until(func(): return rn.state == Run.S.PLAY, 1500)
			# go back to the area under test rather than the first one
			rn.depth = depth
			G.loot_level = 1 + depth
			rn.load_stage(id)
			await h.ticks(30)
			await h.until(func(): return rn.state == Run.S.PLAY, 1500)
			_outfit(depth)
			continue
		if rn.state == Run.S.VICTORY:
			notes.append("%s: bot reached victory" % id)
			h.release_all()
			scr.activate("again")
			await h.ticks(30)
			await h.until(func(): return rn.state == Run.S.PLAY, 1500)
			continue
		if rn.state == Run.S.LOADING:
			loads += 1
			h.release_all()
			await h.until(func(): return rn.state == Run.S.PLAY, 1500)
			continue
		if rn.state != Run.S.PLAY:
			br[0] += 1
			continue
		if scr.mode != "":
			br[1] += 1
			# an altar or waystone opened a menu: close it and move on
			h.release_all()
			scr.close_all()
			rn.on_modal(false)
			continue
		w = h.world
		var he: Hero = h.hero
		if he == null or not is_instance_valid(he):
			br[0] += 1
			continue
		br[2] += 1
		_check(id, w, he)
		_drive(w, he, t)
		rooms_max = maxi(rooms_max, w.seen_rooms.size())
	h.release_all()
	print("    %-9s kills %3d  deaths %d (first at %s)  rooms seen %2d  stage changes %d  gold %d  hp %d/%d" % [
		id, kc[0], deaths, ("%.0fs" % (first_death / 60.0)) if first_death >= 0 else "-", rooms_max, loads, G.gold, int(G.hp), int(G.max_hp)])
	print("              ticks: not-play %d, menu %d, driven %d, hops %d, mobs alive %d" % [br[0], br[1], br[2], hops, w.mobs.size()])

## Roughly what a player would carry on arrival: three scrolls for every area already cleared.
func _outfit(depth: int) -> void:
	for i in 3 * depth:
		G.add_scroll(G.STATS[i % 3])
	G.hp = G.max_hp

## Nothing to fight for a while: appear a few cells from some creature, so every kind gets met where it lives.
func _hop(w: World, he: Hero) -> void:
	var live: Array = []
	for m: Mob in w.mobs:
		if not m.dead and m.st != Mob.St.DEAD and m != w.boss:
			live.append(m)
	if live.is_empty():
		if w.boss != null and is_instance_valid(w.boss) and not w.boss.dead:
			live.append(w.boss)
		else:
			return
	var m: Mob = live[rng.randi() % live.size()]
	var L := w.level
	for off: float in [-4.0, 4.0, -3.0, 3.0, -2.0, 2.0, 0.0]:
		var x: float = m.p.x + off
		var gy := float(L.ground_y(int(floor(x)), int(floor(m.p.y - 0.5))))
		if absf(gy - m.p.y) < 3.0 and not L.solid(int(floor(x)), int(floor(gy - 0.5))) and not L.solid(int(floor(x)), int(floor(gy - 1.5))):
			he.teleport(Vector2(x, gy))
			he.v = Vector2.ZERO
			hops += 1
			return

func _check(id: String, w: World, he: Hero) -> void:
	var L := w.level
	var p := he.p
	if is_nan(p.x) or is_nan(p.y) or p.x < -1.0 or p.x > L.w + 1.0 or p.y < -4.0 or p.y > L.h + 3.0:
		bad += 1
		if bad < 6:
			notes.append("%s: hero left the level at %s" % [id, str(p)])
		he.teleport(w.start_cell)
	for m: Mob in w.mobs:
		if not is_instance_valid(m):
			bad += 1
			notes.append("%s: freed mob still listed" % id)
			continue
		if is_nan(m.p.x) or is_nan(m.p.y):
			bad += 1
			if bad < 6:
				notes.append("%s: %s has a NaN position" % [id, str(m.def.get("id", "?"))])

func _drive(w: World, he: Hero, t: int) -> void:
	# nearest live creature
	var best: Mob = null
	var bd := 1e9
	for m: Mob in w.mobs:
		if m.dead or m.st == Mob.St.DEAD:
			continue
		var d := (m.p - he.p)
		if absf(d.x) < 11.0 and absf(d.y) < 3.2 and d.length() < bd:
			bd = d.length()
			best = m
	if best != null:
		idle = 0
		fix += 1
		if fix > 480:             # same neighbourhood for eight seconds: it cannot be reached, go elsewhere
			fix = 0
			_hop(w, he)
	else:
		fix = 0
		idle += 1
		if idle > 360:
			idle = 0
			_hop(w, he)
	var want := dir
	if best != null:
		var dx := best.p.x - he.p.x
		want = 1 if dx > 0.0 else -1
		if absf(dx) < 2.3:
			if t % 7 == 0:
				Inp.v_tap("attack")
			if rng.randf() < 0.012:
				Inp.v_tap("roll")
			if rng.randf() < 0.01:
				Inp.v_tap("skill1")
			if rng.randf() < 0.01:
				Inp.v_tap("skill2")
			if absf(dx) < 0.9:
				want = 0
		elif absf(dx) < 9.0 and t % 30 == 0:
			Inp.v_tap("attack2")
	# walk
	Inp.v_release("left"); Inp.v_release("right")
	if want > 0:
		Inp.v_press("right")
	elif want < 0:
		Inp.v_press("left")
	# stuck: try a jump, then turn round
	if t % 24 == 0:
		if best == null and absf(he.p.x - last_x) < 0.4:
			stuck += 1
			if stuck % 3 == 0:
				dir = -dir
			else:
				jump_left = 16
		else:
			stuck = 0
		last_x = he.p.x
	if best == null:
		if rng.randf() < 0.012:
			jump_left = rng.randi_range(4, 16)
		if rng.randf() < 0.004:
			drop_left = 6
		if rng.randf() < 0.0025:
			dir = -dir
		if rng.randf() < 0.004:
			Inp.v_tap("jump")           # an air jump now and then
	if jump_left > 0:
		if jump_left == 16 or not Inp.down("jump"):
			Inp.v_press("jump")
		jump_left -= 1
		if jump_left == 0:
			Inp.v_release("jump")
	if drop_left > 0:
		Inp.v_press("down")
		if drop_left == 5:
			Inp.v_tap("jump")
		drop_left -= 1
		if drop_left == 0:
			Inp.v_release("down")
	# drink, and poke anything that offers a prompt
	if G.hp < G.max_hp * 0.4 and G.phials > 0 and t % 40 == 0:
		Inp.v_tap("heal")
	if w.focus != null and t % 20 == 0 and rng.randf() < 0.7:
		Inp.v_tap("interact")

func run(hh) -> void:
	h = hh
	rn = h.main.run
	scr = h.main.screens
	rng.seed = 4242
	var secs := float(h.args.get("secs", "75"))
	rn.external = false
	rn.start()
	await h.until(func(): return rn.state == Run.S.TITLE, 900)
	scr.activate("begin")
	await h.until(func(): return rn.state == Run.S.PLAY, 300)
	G.godmode = h.args.has("god")
	var plan := [["ramparts", 0], ["cisterns", 1], ["foundry", 1], ["belfry", 2]]
	if h.args.has("only"):
		plan = [[String(h.args["only"]), 1]]
	for a in plan:
		await run_test_area(String(a[0]), int(a[1]), secs)
	for n in notes:
		print("    note: ", n)
	h.expect("nothing left the level or went NaN", bad == 0)
	G.godmode = false
