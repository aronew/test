extends RefCounted
## Measures what the hero can reach with a person's timing, on the smallest geometry each jump is promised for.
## --measure prints the tables the reach model is built from (tools/jumptable.py copies them into reach.gd);
## without it the model's own tables are verified against the hero. --dip: how deep a hop dips on the way.
## --case=dx,dy,headroom,#|=,tight|loose[,sky]: one jump, every timing, with the result of each.

const W := 44
const H := 40
const SX := 20        # start column
const SY := 22        # start floor row
# (second press ticks after the apex, ticks before the stick moves)
const SLOPPY := [[0, 0], [4, 0], [8, 0], [-1, 0], [0, 6], [8, 6]]

var pilot: Pilot
var hero: Hero

func level() -> Array:
	return jump_rows(1, 0, 2, "#", false)

func start() -> Vector2:
	return Vector2(SX + 0.5, float(SY))

func _grid() -> Array:
	var g: Array = []
	for y in H:
		var r := PackedByteArray()
		r.resize(W)
		r.fill(35)
		g.append(r)
	return g

func _put(g: Array, x: int, y: int, ch: String) -> void:
	if x >= 0 and y >= 0 and x < W and y < H:
		g[y][x] = ch.unicode_at(0)

func _rows(g: Array) -> Array:
	var out: Array = []
	for r: PackedByteArray in g:
		out.append(r.get_string_from_ascii())
	return out

## A jump of (dx, dy) with `e` spare rows of headroom. tight: only the promised cells are open (a pit under the
## gap); loose: open air all round, single blocks for the two ends. sky: nothing overhead at all (the headroom
## does not matter then), which is what a jump has to cope with just as well.
func jump_rows(dx: int, dy: int, e: int, target: String, tight: bool, sky: bool = false) -> Array:
	var g := _grid()
	var tx := SX + dx
	var ty := SY + dy
	var top := 2 if sky else mini(SY, ty) - 2 - e
	if tight:
		for x in range(SX, tx + 1):
			var bottom := SY - 1 if x == SX else (ty - 1 if x == tx else H - 3)
			for y in range(top, bottom + 1):
				_put(g, x, y, ".")
		_put(g, tx, ty, target)
		if target == "=" and dx != 0:
			for y in range(ty + 1, H - 2):      # a platform hangs in the air: nothing under it
				_put(g, tx, y, ".")
	else:
		for y in range(2, H - 2):
			for x in range(2, W - 2):
				_put(g, x, y, ".")
		for y in range(2, top):
			for x in range(SX, tx + 1):
				_put(g, x, y, "#")
		_put(g, SX, SY, "#")
		_put(g, tx, ty, target)
	return _rows(g)

func use(rows: Array) -> void:
	hero.lvl = Level.from_rows(rows)
	pilot.lvl = hero.lvl

func try_jump(dx: int, dy: int, e: int, target: String, tight: bool, sky: bool = false) -> bool:
	use(jump_rows(dx, dy, e, target, tight, sky))
	for s: Array in SLOPPY:
		pilot.place(SX, SY)
		pilot.dj_late = int(s[0])
		pilot.go_late = int(s[1])
		if pilot.play(Reach.JUMP, Vector2i(SX, SY), Vector2i(SX + dx, SY + dy), 300) != Pilot.DONE:
			return false
	return true

func run(h) -> void:
	h.world.paused = true
	hero = h.hero
	pilot = Pilot.new(hero)
	if h.args.has("measure"):
		_measure()
		return
	if h.args.has("case"):
		var c := String(h.args["case"]).split(",")
		var dx := int(c[0]); var dy := int(c[1]); var e := int(c[2]); var tight := c[4] == "tight"
		var rows := jump_rows(dx, dy, e, c[3], tight, c.size() > 5)
		for r: String in rows:
			if r.contains(".") or r.contains("="):
				print(r)
		use(rows)
		for s: Array in SLOPPY:
			pilot.place(SX, SY)
			pilot.dj_late = int(s[0])
			pilot.go_late = int(s[1])
			var res := pilot.play(Reach.JUMP, Vector2i(SX, SY), Vector2i(SX + dx, SY + dy), 300)
			print("  sloppy %s -> %s %s  t=%d at %s" % [s, "ok" if res == Pilot.DONE else "FAIL", pilot.why, pilot.t, hero.p])
		return
	if h.args.has("dip"):
		_dips()
		return
	# the tables the reach model works from are what the hero does today
	var names := {"=": "platforms", "#": "ledges", "W": "ledges on a wall"}
	for which: String in TABLES:
		var want: Array = {"=": Reach.JUMP_PLATFORM, "#": Reach.JUMP_LEDGE, "W": Reach.JUMP_WALL}[which]
		var got := measure_table(which)
		var same := got.size() == want.size()
		for i in mini(got.size(), want.size()):
			if str(got[i]) != str(want[i]):
				same = false
				print("  %s, rise %+d: measured %s, the model has %s" % [names[which], Reach.DY_MIN + i, got[i], want[i]])
		h.expect("jump table for %s matches the hero (else: tools/jumptable.py)" % names[which], same)
	var deepest := _dips()
	h.expect("a hop dips less than %d cells under its lower floor (%.2f)" % [Reach.STONE_ROWS, deepest], deepest < float(Reach.STONE_ROWS))

## How far below the lower of the two floors the feet get on the way, over every promised hop and every timing
## (--dip): what lies that deep between the two can be landed on (Reach._stones_lead_on).
func _dips() -> float:
	var worst := 0.0
	var by_rise := {}
	for which: String in ["=", "#"]:
		var table: Array = Reach.JUMP_PLATFORM if which == "=" else Reach.JUMP_LEDGE
		for dy in range(-1, Reach.DY_MAX + 1):
			for dx in range(1, Reach.DX_MAX + 1):
				var e0 := int(table[dy - Reach.DY_MIN][dx])
				if e0 < 0:
					continue
				for variant in 3 * (E_MAX - e0 + 1):
					var e := e0 + variant / 3
					var tight := variant % 3 != 1
					var sky := variant % 3 == 2
					use(jump_rows(dx, dy, e, which, tight, sky))
					for sl: Array in SLOPPY:
						pilot.place(SX, SY)
						pilot.dj_late = int(sl[0])
						pilot.go_late = int(sl[1])
						pilot.begin(Reach.JUMP, Vector2i(SX, SY), Vector2i(SX + dx, SY + dy))
						var low := float(maxi(SY, SY + dy))
						var dip := 0.0
						var r := Pilot.RUN
						while r == Pilot.RUN and pilot.t < 300:
							r = pilot.step()
							dip = maxf(dip, hero.p.y - low)
						if r != Pilot.DONE:
							continue
						if dip > float(by_rise.get(dy, 0.0)):
							by_rise[dy] = dip
						if dip > worst:
							worst = dip
							print("  dip %.2f: %s dx %d dy %+d headroom %d %s%s timing %s" % [dip, which, dx, dy, e, "tight" if tight else "loose", " sky" if sky else "", sl])
	print("deepest dip below the lower floor, by rise: %s" % by_rise)
	print("deepest of all: %.2f cells" % worst)
	return worst

const E_MAX := 5

## Least spare headroom from which every roomier case also works; -1 when there is none.
## which: "=" a hanging platform, "#" a ledge with or without wall under it, "W" a ledge on top of a wall.
func least_headroom(dx: int, dy: int, which: String) -> int:
	var best := -1
	var target := "=" if which == "=" else "#"
	# with nothing overhead first: a jump that only works under a ceiling is no jump
	if not try_jump(dx, dy, 0, target, true, true) or not (which == "W" or try_jump(dx, dy, 0, target, false, true)):
		return -1
	for e in range(E_MAX, -1, -1):
		if try_jump(dx, dy, e, target, true) and (which == "W" or try_jump(dx, dy, e, target, false)):
			best = e
		else:
			break
	return best

## The table as the reach model stores it: one row per rise, one entry per distance.
func measure_table(which: String) -> Array:
	var out: Array = []
	for dy in range(Reach.DY_MIN, Reach.DY_MAX + 1):
		var row: Array = []
		var worst := 0
		var dead := false
		for dx in range(0, Reach.DX_MAX + 1):
			if dx == 0:
				row.append(least_headroom(0, dy, "=") if (dy < 0 and which == "=") else -1)
				continue
			var e := -1 if dead else least_headroom(dx, dy, which)
			if e < 0:
				dead = true        # nothing farther counts once a nearer distance fails
				row.append(-1)
				continue
			worst = maxi(worst, e)
			row.append(worst)
		out.append(row)
	return out

const TABLES := {"=": "JUMP_PLATFORM", "#": "JUMP_LEDGE", "W": "JUMP_WALL"}

func _measure() -> void:
	for which: String in TABLES:
		print("const %s := [" % TABLES[which])
		var tb := measure_table(which)
		for i in tb.size():
			print("\t%s,   # %+d" % [str(tb[i]), Reach.DY_MIN + i])
		print("]")
