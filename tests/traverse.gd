extends RefCounted
## Holds the reach model (src/gen/reach.gd) to the real hero: on generated levels, every single move the model
## promises (walk, fall, drop, jump, roll, every ladder move) is played by a bot on the real controller, from a
## standing start, with a person's sloppy timing, and has to end where the model says it ends.
## If this passes, a level the model calls traversable is traversable.
## Args: --seeds=1  --combos=3 (how many biome/recipe pairs)  --only=biome/recipe/seed  --kind=jump  --all=1 (every
## timing for every jump)  --show=20 (failures listed)

const COMBOS := [["undercroft", "undercroft", "start"], ["cistern", "cistern", "standard"], ["foundry", "foundry", "standard"],
	["undercroft", "undercroft", "transition"], ["cistern", "cistern", "transition"], ["foundry", "foundry", "transition"], ["belfry", "undercroft", "boss"]]
# (second press ticks after the top of the first jump, ticks before the stick moves)
const SLOPPY := [[0, 0], [4, 0], [8, 0], [-1, 0], [0, 6], [8, 6]]

func level() -> Array:
	return ["########", "#......#", "#......#", "#......#", "########", "########"]

func start() -> Vector2:
	return Vector2(3.5, 4.0)

func run(h) -> void:
	var hero: Hero = h.hero
	var pilot := Pilot.new(hero)
	var n_seeds := int(h.args.get("seeds", "1"))
	var n_combos := int(h.args.get("combos", "3"))
	var show := int(h.args.get("show", "20"))
	var only_kind := String(h.args.get("kind", ""))
	var only_from := Vector2i(-1, -1)          # --from=x,y: only the moves that start there, traced tick by tick
	if h.args.has("from"):
		var fp := String(h.args["from"]).split(",")
		only_from = Vector2i(int(fp[0]), int(fp[1]))
		pilot.trace = h.args.has("trace")
	var played := {}
	var failed := {}
	var shown := 0
	var levels := 0
	var no_footing := 0
	var stops := 0
	var t0 := Time.get_ticks_msec()
	for ci in mini(n_combos, COMBOS.size()):
		var combo: Array = COMBOS[ci]
		for s in n_seeds:
			var seed: int = 1000 + s * 37 + String(combo[2]).hash() % 50
			var name := "%s/%s/%d" % [combo[0], combo[2], seed]
			if h.args.has("only") and String(h.args["only"]) != name:
				continue
			var spec := {"biome": combo[0], "group": combo[1], "recipe": combo[2], "seed": seed, "tier": 1, "scrolls": 3,
				"exits": {"next-a": {"to": "a", "label": "A"}, "next-b": {"to": "b", "label": "B"}, "next": {"to": "n", "label": "N"}}}
			G.new_run(seed)
			var built: Dictionary = Stage.generate(spec)
			if not built.get("ok", false):
				continue
			levels += 1
			var gen: Dictionary = built["gen"]
			var pf := Stage.playfield(gen)
			var base: Level = pf["level"]
			var cells := Stage.shut_cells(pf, gen["ext"]["markers"])
			for open: bool in [false, true]:
				var R := Reach.of(cells, base.w, base.h, open)
				var L := Level.new()
				L.w = base.w
				L.h = base.h
				L.cells = R.typ.duplicate()
				L.room_at = base.room_at
				hero.lvl = L
				pilot.lvl = L
				var moves := 0
				var bad := 0
				for e in R.e_from.size():
					var kind := int(R.e_kind[e])
					var kname: String = Reach.KIND_NAMES[kind]
					if only_kind != "" and kname != only_kind:
						continue
					var a := R.e_from[e]
					var b := R.e_to[e]
					var from := R.node_xy(a)
					var to := R.node_xy(b)
					if only_from.x >= 0 and from != only_from:
						continue
					var timings: Array = [SLOPPY[e % SLOPPY.size()]]
					if (kind == Reach.JUMP or kind == Reach.LEAP) and h.args.has("all"):
						timings = SLOPPY
					for tm: Array in timings:
						if a >= R.n:
							pilot.place_ladder(from.x, from.y)
							if hero.st != Hero.St.LADDER:
								no_footing += 1
								if shown < show:
									shown += 1
									print("  %s %s: cannot hang on the ladder at %s" % [name, "open" if open else "shut", from])
								continue
						else:
							pilot.place(from.x, from.y)
							if not hero.on_ground or int(round(hero.p.y)) != from.y or absf(hero.p.x - (from.x + 0.5)) > 0.2:
								no_footing += 1
								if shown < show:
									shown += 1
									print("  %s %s: cannot stand at %s (ended at %s)" % [name, "open" if open else "shut", from, hero.p])
								continue
						pilot.dj_late = int(tm[0])
						pilot.go_late = int(tm[1])
						var r := pilot.play(kind, from, to, 600)
						# a hop that came down on a stepping stone between the two floors goes on from the stone's end
						# (the model promises that jump too: Reach._stones_lead_on)
						var hops := 0
						while r != Pilot.DONE and kind == Reach.JUMP and hops < 4:
							var stone := _stone(R, hero, from, to)
							if stone.x < 0 or not R.jump_ok(stone.x, stone.y, to.x, to.y):
								break
							hops += 1
							stops += 1
							pilot.place(stone.x, stone.y)
							r = pilot.play(kind, stone, to, 600)
						moves += 1
						played[kname] = int(played.get(kname, 0)) + 1
						if r != Pilot.DONE:
							bad += 1
							failed[kname] = int(failed.get(kname, 0)) + 1
							if shown < show:
								shown += 1
								print("  %s %s: %s %s -> %s failed (%s), timing %s" % [name, "open" if open else "shut", kname, from, to, pilot.why, tm])
								if h.args.has("map"):
									_map(L, from, to, a >= R.n, b >= R.n)
				print("%s %s: %d moves played, %d failed" % [name, "open" if open else "shut", moves, bad])
	var total := 0
	var total_bad := 0
	for k: String in played:
		total += int(played[k])
		total_bad += int(failed.get(k, 0))
		print("  %-6s %6d played %5d failed" % [k, played[k], failed.get(k, 0)])
	print("levels %d, moves %d, failed %d, places the hero could not be put %d, %d s" % [levels, total, total_bad, no_footing, (Time.get_ticks_msec() - t0) / 1000])
	print("hops that came down on a stepping stone and went on from it: %d" % stops)
	h.expect("levels were built", levels > 0 and total > 0)
	h.expect("the hero stands wherever the model says", no_footing == 0)
	h.expect("every promised move works", total_bad == 0)

## Where a jump from `from` to `to` came down, when that is a stepping stone between the two (at the height of
## the lower floor or a cell under it): the stone's end nearest the landing. (-1, -1) otherwise.
func _stone(R: Reach, hero: Hero, from: Vector2i, to: Vector2i) -> Vector2i:
	var none := Vector2i(-1, -1)
	var low := maxi(from.y, to.y)
	var y := int(round(hero.p.y))
	if not hero.on_ground or hero.st != Hero.St.NORMAL or y < low or y >= low + Reach.STONE_ROWS or to.x == from.x:
		return none
	var d := 1 if to.x > from.x else -1
	var x := int(floor(hero.p.x + d * (hero.hw - K.EPS)))      # the foot nearest the landing
	if not R.stand(x, y):
		x = int(floor(hero.p.x))
	if not R.stand(x, y):
		x = int(floor(hero.p.x - d * (hero.hw - K.EPS)))
	if not R.stand(x, y) or (x - from.x) * d <= 0 or (to.x - x) * d <= 0:
		return none
	while (to.x - (x + d)) * d > 0 and R.stand(x + d, y):
		x += d
	if not R.jump_ok(x, y, to.x, to.y) and R.stand(to.x, y):
		x = to.x          # the floor runs on under the landing: up from below
	return Vector2i(x, y)

const GLYPH := {0: ".", 1: "#", 2: "=", 3: "H", 4: "i", 5: "r", 6: "B", 7: "D"}

## Prints the cells around a move: A where it starts, Z where it should end (the body cell over the floor).
func _map(L: Level, from: Vector2i, to: Vector2i, from_ladder: bool, to_ladder: bool) -> void:
	var a := from if from_ladder else from - Vector2i(0, 1)
	var z := to if to_ladder else to - Vector2i(0, 1)
	for y in range(mini(a.y, z.y) - 5, maxi(a.y, z.y) + 3):
		var line := "      %3d " % y
		for x in range(mini(a.x, z.x) - 5, maxi(a.x, z.x) + 6):
			var ch: String = GLYPH.get(L.t(x, y), "?")
			if Vector2i(x, y) == a:
				ch = "A"
			elif Vector2i(x, y) == z:
				ch = "Z"
			line += ch
		print(line)
