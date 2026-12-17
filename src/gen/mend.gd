class_name Mend extends RefCounted
## Repairs a generated level until the reach model (Reach) proves it:
##   - every place the hero's body could end up has a way back to the entrance, and
##   - everything placed in the level can be reached from the entrance,
## with the locks shut, with them open, and with only some kinds of them open (breakable floors and hidden
## walls; key doors; doors that take an ability).
## Ladders that hang out of reach are run down to the floor. Where a pit cannot be left or a ledge cannot be
## climbed, a ladder is stood against it; where only a few blocks of stone are in the way (a step under a
## low ceiling, a crawl space too low for the hero), they are cut away.
## Works on Level cell types; turns air into ladder and plain solid into air, nothing else. Pure, thread-safe.

const LADDER_DROP := 20       # a hanging ladder is extended at most this far
const LADDER_MAX := 34        # tallest ladder to add
const ROUNDS := 14
const CARVE_MAX := 4          # stone cut for one jump
const CARVE_TOTAL := 60       # and for a whole level
const CRAWL_RUN := 14         # a crawl space is opened at most this far in one go
static var debug := false

## cells: Level cell types with locks and hidden walls shut. start: the cell the hero stands in. targets: cells
## of the things that must be reachable. keep: cell index -> true for cells that must stay as they are (the
## floor under each is kept too). probes: more cells, only reported on.
## Returns {cells, ok, added (ladder cells), ladders, carved (cells), grounded (cells), rounds, ms,
##   left: {trapped, missed}, sealed: [target indices that are walled in], notes,
##   shut / open: one byte per target, 1 when it can be reached with the locks shut / open,
##   probe_shut / probe_open: the same for the probes}.
static func run(cells: PackedByteArray, w: int, h: int, start: Vector2i, targets: Array, keep_in: Dictionary, probes: Array = []) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var typ := cells.duplicate()
	var out := {"cells": typ, "ok": false, "added": 0, "ladders": 0, "carved": 0, "grounded": 0, "rounds": 0, "states": 1,
		"left": {"trapped": 0, "missed": 0}, "sealed": [], "notes": [], "placed": []}
	# what stands somewhere keeps its cell and the floor under it
	var keep := keep_in.duplicate()
	for tc: Vector2i in targets + [start]:
		keep[tc.y * w + tc.x] = true
	for ci: int in keep.keys():
		for yy in range(ci / w + 1, h):
			var c := typ[yy * w + ci % w]
			if c != Level.AIR and c != Level.LADDER:
				keep[yy * w + ci % w] = true
				break
	var kinds := 0        # the kinds of lock this level has
	for i in typ.size():
		var c := typ[i]
		if c >= Level.BREAK:
			kinds |= Reach.BREAKS if c == Level.BREAK else (Reach.KEYS if c == Level.DOOR else Reach.SEALS)
	var gated := kinds != 0
	out["grounded"] = ground_ladders(typ, w, h, keep)
	# everything open and everything shut are repaired first. The states in between (floors and hidden walls
	# broken while the doors are shut, the key used with the floors whole, ...) are checked after that, and
	# join the repair only when one of them does not hold.
	var states: Array = [Reach.OPEN_ALL, 0] if gated else [Reach.OPEN_ALL]
	var between: Array = []
	for m in range(1, Reach.OPEN_ALL):
		var eff: int = m & kinds
		if eff != 0 and eff != kinds and not between.has(eff):
			between.append(eff)
	out["states"] = states.size() + between.size()
	var clean := false
	var lab := _labels(typ, w, h)        # bodies of air with the locks shut: cutting stone never joins two
	for phase in 2:
		clean = false
		for round in ROUNDS:
			out["rounds"] = int(out["rounds"]) + 1
			var before := int(out["added"]) + int(out["carved"])
			var trapped := 0
			var missed := 0
			var sealed := {}
			for mask: int in states:
				var open := mask == Reach.OPEN_ALL
				var R := Reach.of_state(typ, w, h, mask)
				var s := R.node_below(start.x, start.y)
				if s < 0:
					(out["notes"] as Array).append("no footing at the entrance")
					out["ms"] = Time.get_ticks_msec() - t0
					return out
				var air := R.air_nodes(start.x, start.y)
				var in_air := PackedByteArray()
				in_air.resize(2 * R.n)
				for a in air:
					in_air[a] = 1
				# --- everything placed can be reached
				var fwd := R.flood(PackedInt32Array([s]))
				var reached := PackedInt32Array()
				for a in air:
					if fwd[a] == 1:
						reached.append(a)
				if debug:
					var back0 := R.flood(PackedInt32Array([s]), true)
					var nb := 0
					for a in air:
						if back0[a] == 0:
							nb += 1
					print("   round %d %s: air %d, reached %d, cannot return %d, notes %d, %d ms" % [round, "state %d" % mask, air.size(), reached.size(), nb, (out["notes"] as Array).size(), Time.get_ticks_msec() - t0])
				for ti in targets.size():
					var tc: Vector2i = targets[ti]
					var t := R.node_below(tc.x, tc.y)
					if t < 0 or in_air[t] == 0:
						if open:
							sealed[ti] = true
						continue
					if fwd[t] == 1:
						continue
					var co := R.flood(PackedInt32Array([t]), true)
					var guard := 0
					while fwd[t] == 0 and guard < 8:
						guard += 1
						var c := _best_ladder(R, typ, keep, lab, co, reached, R.node_xy(t))
						var grown := -1
						if not c.is_empty():
							_apply(typ, w, lab, c, out)
							grown = int(c["exit"])
						elif int(out["carved"]) < CARVE_TOTAL:
							# a few blocks between here and there?
							if lab.is_empty():
								lab = _labels(typ, w, h)
							var k := _best_carve(R, typ, keep, lab, co, reached, PackedInt32Array())
							if not k.is_empty():
								_cut(typ, w, lab, k, out)
								grown = int(k["b"])
							else:
								k = _best_carve(R, typ, keep, lab, co, reached, _air_dist(R, tc.y * w + tc.x))
								if not k.is_empty():
									_cut(typ, w, lab, k, out)
									break        # what the opened crawl space leads to shows in the next round
						if grown < 0:
							# no single ladder joins the two: climb toward it instead
							c = _best_ladder(R, typ, keep, lab, in_air, reached, R.node_xy(t), fwd)
							if c.is_empty():
								break
							_apply(typ, w, lab, c, out)
							grown = int(c["exit"])
						for id in R.flood_into(fwd, PackedInt32Array([grown])):
							if id < R.n and R.st[id] != 0:
								reached.append(id)
					if fwd[t] == 0:
						missed += 1
				# (what the hero can get to in this state, as it stood when this round looked)
				var got := PackedByteArray()
				got.resize(targets.size())
				for ti in targets.size():
					var tn := R.node_below(targets[ti].x, targets[ti].y)
					got[ti] = 1 if tn >= 0 and fwd[tn] == 1 else 0
				var pgot := PackedByteArray()
				pgot.resize(probes.size())
				for pi in probes.size():
					var pn := R.node_below(probes[pi].x, probes[pi].y)
					pgot[pi] = 1 if pn >= 0 and fwd[pn] == 1 else 0
				if open or mask == 0:
					out["open" if open else "shut"] = got
					out["probe_open" if open else "probe_shut"] = pgot
				# --- nowhere is a trap
				var back := R.flood(PackedInt32Array([s]), true)
				var stuck := PackedInt32Array()
				for a in air:
					if back[a] == 0:
						stuck.append(a)
				stuck.sort()
				var held := PackedByteArray()
				held.resize(2 * R.n)
				var pit := PackedByteArray()
				pit.resize(2 * R.n)
				var waiting: Array[PackedInt32Array] = []
				var at := stuck.size() - 1
				while at >= 0:
					# the lowest place that cannot get back
					var low := stuck[at]
					if back[low] != 0 or held[low] != 0:
						at -= 1
						continue
					# everything it can get to is stuck with it; the deepest such place is where the way out must start
					var members := PackedInt32Array()
					var all := R.flood_into(pit, PackedInt32Array([low]))
					for id in all:
						pit[id] = 0
						if id < R.n and R.st[id] != 0:
							members.append(id)
					var c2 := _best_ladder(R, typ, keep, lab, back, members, R.node_xy(low))
					if not c2.is_empty():
						_apply(typ, w, lab, c2, out)
						R.flood_into(back, PackedInt32Array([int(c2["bottom"])]), true)
						continue
					# no ladder does it yet: come back to it when the rest is done
					for id in members:
						held[id] = 1
					held[low] = 1
					waiting.append(members)
				var home := PackedInt32Array()
				var step := 0
				while not waiting.is_empty() and step < 40:
					step += 1
					var progress := false
					var still: Array[PackedInt32Array] = []
					for members: PackedInt32Array in waiting:
						var left := PackedInt32Array()
						for id in members:
							if back[id] == 0:
								left.append(id)
						if left.is_empty():
							continue
						var c3 := _best_ladder(R, typ, keep, lab, back, left, R.node_xy(left[left.size() - 1]))
						if not c3.is_empty():
							_apply(typ, w, lab, c3, out)
							R.flood_into(back, PackedInt32Array([int(c3["bottom"])]), true)
							progress = true
						still.append(left)
					waiting = still
					if progress or waiting.is_empty():
						continue
					# ladders have done what they can: cut stone, one pit at a time
					if int(out["carved"]) >= CARVE_TOTAL:
						break
					if lab.is_empty():
						lab = _labels(typ, w, h)
					for members: PackedInt32Array in waiting:
						var k2 := _best_carve(R, typ, keep, lab, back, members, PackedInt32Array())
						if k2.is_empty():
							if home.is_empty():
								home = _air_dist(R, start.y * w + start.x)
							k2 = _best_carve(R, typ, keep, lab, back, members, home)
						if not k2.is_empty():
							_cut(typ, w, lab, k2, out)
							if int(k2["low"]) < 0:
								R.flood_into(back, PackedInt32Array([int(k2["a"])]), true)
							else:
								# the opened crawl space shows in the next round
								for id in members:
									back[id] = 1
							progress = true
							break
					if not progress:
						break
				for members: PackedInt32Array in waiting:
					for id in members:
						if back[id] == 0:
							trapped += 1
			out["sealed"] = sealed.keys()
			out["left"] = {"trapped": trapped, "missed": missed}
			if int(out["added"]) + int(out["carved"]) != before:
				continue        # look again at what the changes made of it
			clean = trapped == 0 and missed == 0
			break
		if not clean:
			break
		# tidying is checked against the repaired states as it goes
		var untidy := typ.duplicate()
		var counts := [out["ladders"], out["added"], (out["notes"] as Array).size(), (out["placed"] as Array).duplicate()]
		_prune_twin_ladders(typ, w, h, start, targets, states, out)
		_clear_idle_platforms(typ, w, h, start, targets, keep, states, out)
		if between.is_empty() or phase == 1 or _proven(typ, w, h, start, targets, between):
			break
		# a state in between does not hold. Was it the tidying?
		if typ != untidy:
			for i in typ.size():
				typ[i] = untidy[i]
			out["ladders"] = counts[0]
			out["added"] = counts[1]
			out["cleared"] = 0
			(out["notes"] as Array).resize(int(counts[2]))
			out["placed"] = counts[3]
			if _proven(typ, w, h, start, targets, between):
				(out["notes"] as Array).append("tidying undone: a lock state in between needs what it took out")
				break
		states = states + between        # it leaves a trap or locks something away: repair it too
		(out["notes"] as Array).append("a lock state in between needed repair")
	if not gated:
		out["shut"] = out["open"]
		out["probe_shut"] = out["probe_open"]
	out["ok"] = clean
	out["ms"] = Time.get_ticks_msec() - t0
	return out

## The whole guarantee, checked on the cells as they are: nowhere a trap, everything placed within reach.
static func _proven(typ: PackedByteArray, w: int, h: int, start: Vector2i, targets: Array, states: Array) -> bool:
	for mask: int in states:
		var R := Reach.of_state(typ, w, h, mask)
		var s := R.node_below(start.x, start.y)
		if s < 0:
			return false
		var back := R.flood(PackedInt32Array([s]), true)
		var fwd := R.flood(PackedInt32Array([s]))
		var in_air := {}
		for a in R.air_nodes(start.x, start.y):
			in_air[a] = true
			if back[a] == 0:
				return false
		for tc: Vector2i in targets:
			var t := R.node_below(tc.x, tc.y)
			if t >= 0 and in_air.has(t) and fwd[t] == 0:
				return false
	return true

## A ladder the repair set right beside another one is taken out again when the level is proven without it
## (the later ladder often does the work of both).
static func _prune_twin_ladders(typ: PackedByteArray, w: int, h: int, start: Vector2i, targets: Array, states: Array, out: Dictionary) -> void:
	var placed: Array = out["placed"]
	var tried := 0
	for li in range(placed.size() - 1, -1, -1):
		var l: Vector3i = placed[li]
		var twin := false
		for y in range(l.y, l.z + 1):
			if typ[y * w + l.x] != Level.LADDER:
				twin = false
				break
			if typ[y * w + l.x - 1] == Level.LADDER or typ[y * w + l.x + 1] == Level.LADDER:
				twin = true
		if not twin or tried >= 6:
			continue
		tried += 1
		for y in range(l.y, l.z + 1):
			typ[y * w + l.x] = Level.AIR
		if _proven(typ, w, h, start, targets, states):
			out["ladders"] = int(out["ladders"]) - 1
			out["added"] = int(out["added"]) - (l.z - l.y + 1)
			(out["notes"] as Array).append("ladder at %d, %d..%d not needed after all" % [l.x, l.y, l.z])
			placed.remove_at(li)
		else:
			for y in range(l.y, l.z + 1):
				typ[y * w + l.x] = Level.LADDER

## Thin platforms that hang where the hero cannot get onto them look like a promise the level does not keep:
## they are taken out, if the level is still proven without them (they are put back otherwise).
static func _clear_idle_platforms(typ: PackedByteArray, w: int, h: int, start: Vector2i, targets: Array, keep: Dictionary, states: Array, out: Dictionary) -> void:
	var R := Reach.of(typ, w, h, true)
	var s := R.node_below(start.x, start.y)
	if s < 0:
		return
	var fwd := R.flood(PackedInt32Array([s]))
	var gone := PackedInt32Array()
	var runs := 0
	var done := {}
	for a in R.air_nodes(start.x, start.y):
		if a >= R.n or fwd[a] == 1 or typ[a] != Level.ONEWAY or done.has(a):
			continue
		# the whole platform, end to end: only when no part of it is stood on or holds something
		var x0 := a
		while typ[x0 - 1] == Level.ONEWAY and x0 % w > 1:
			x0 -= 1
		var x1 := a
		while typ[x1 + 1] == Level.ONEWAY and x1 % w < w - 2:
			x1 += 1
		var idle := true
		for i in range(x0, x1 + 1):
			done[i] = true
			if fwd[i] == 1 or keep.has(i) or typ[i - w] == Level.LADDER or typ[i + w] == Level.LADDER:
				idle = false
		if not idle:
			continue
		runs += 1
		for i in range(x0, x1 + 1):
			gone.append(i)
	if gone.is_empty():
		return
	for i in gone:
		typ[i] = Level.AIR
	var fine := _proven(typ, w, h, start, targets, states)
	if not fine:
		for i in gone:
			typ[i] = Level.ONEWAY
		return
	out["cleared"] = gone.size()
	(out["notes"] as Array).append("%d platforms out of reach taken out (%d cells)" % [runs, gone.size()])

static func _apply(typ: PackedByteArray, w: int, lab: PackedInt32Array, c: Dictionary, out: Dictionary) -> void:
	var x := int(c["x"])
	for y in range(int(c["top"]), int(c["foot"]) + 1):
		typ[y * w + x] = Level.LADDER
	out["added"] = int(out["added"]) + int(c["foot"]) - int(c["top"]) + 1
	if c.has("join"):
		# a block that parted two ladders has become a rung
		lab[int(c["top"]) * w + x] = int(c["join"])
		out["joined"] = int(out.get("joined", 0)) + 1
		(out["notes"] as Array).append("ladder through the block at %d, %d" % [x, int(c["top"])])
		return
	out["ladders"] = int(out["ladders"]) + 1
	(out["placed"] as Array).append(Vector3i(x, int(c["top"]), int(c["foot"])))
	(out["notes"] as Array).append("ladder at %d, %d..%d" % [x, int(c["top"]), int(c["foot"])])

static func _cut(typ: PackedByteArray, w: int, lab: PackedInt32Array, k: Dictionary, out: Dictionary) -> void:
	var cells: PackedInt32Array = k["cells"]
	for i in cells:
		typ[i] = Level.AIR
		lab[i] = int(k["label"])
	out["carved"] = int(out["carved"]) + cells.size()
	(out["notes"] as Array).append("cut %d at %d, %d (%s)" % [cells.size(), cells[0] % w, cells[0] / w, k["why"]])

## The cheapest ladder standing on one of the `from` places whose top lets the hero step onto a `dst` cell (or
## joins a ladder that is in `dst`). `avoid`: cells that may not be the far end. Ties go to the ladder nearest
## `near`. Returns {} when there is none.
static func _best_ladder(R: Reach, typ: PackedByteArray, keep: Dictionary, lab: PackedInt32Array, dst: PackedByteArray, from: PackedInt32Array, near: Vector2i, avoid: PackedByteArray = PackedByteArray()) -> Dictionary:
	var w := R.w
	var best := {}
	var best_cost := 1.0e9
	var use_avoid := not avoid.is_empty()
	for b in from:
		if b >= R.n or R.st[b] == 0:
			continue
		var x := b % w
		var y := b / w
		if typ[b - w] == Level.LADDER:
			# a ladder stands here already. Where it only ends under a single block with another ladder going on
			# above it, that block becomes a rung: better than a second ladder beside the first.
			var t := y - 1
			while t > 4 and typ[(t - 1) * w + x] == Level.LADDER:
				t -= 1
			var stone := (t - 1) * w + x
			var over := stone - w
			if best_cost > 1.0 and typ[over] == Level.LADDER and dst[R.n + over] == 1 and not (use_avoid and avoid[R.n + over] == 1) \
					and lab[t * w + x] != 0 and _cuttable(R, typ, keep, lab, stone, lab[t * w + x]):
				best_cost = 1.0
				best = {"x": x, "top": t - 1, "foot": t - 1, "bottom": b, "exit": R.n + over, "join": lab[t * w + x]}
			continue
		var walled := 0
		var r := y - 1
		while r >= 3 and y - r <= LADDER_MAX:
			var i := r * w + x
			if typ[i] != Level.AIR or keep.get(i, false):
				break        # (a cell kept `false` is only a creature's place: a ladder may pass it, a cut may not)
			if R.blk[i - 1] == 1 or R.blk[i + 1] == 1:
				walled += 1
			var height := y - r
			var above := i - w
			var exit := -1
			if typ[above] == Level.LADDER:
				if dst[R.n + above] == 1 and not (use_avoid and avoid[R.n + above] == 1):
					exit = R.n + above
			elif height >= 2 and R.blk[above] == 0 and R.blk[above - w] == 0 and typ[above] == Level.AIR:
				for d: int in [-1, 1]:
					var g := i + d
					if R.st[g] != 0 and dst[g] == 1 and not (use_avoid and avoid[g] == 1):
						exit = g
						break
			elif height >= 2 and typ[above] >= Level.BREAK and R.blk[above] == 0 and R.blk[above - w] == 0 and R.blk[above - 2 * w] == 0:
				# under a floor that is broken away in this state (a ladder cannot stand in it): the top rung
				# ends one step below the floor beside the hole
				for d: int in [-1, 1]:
					var g := above + d
					if R.st[g] != 0 and dst[g] == 1 and not (use_avoid and avoid[g] == 1):
						exit = g
						break
			if exit >= 0:
				var cost := float(height) + (0.0 if walled * 2 >= height else 2.5) + (1.5 if R.st[b] == 2 else 0.0)
				cost += 0.002 * float(absi(x - near.x) + absi(y - near.y))
				for rr in range(r, y):
					if typ[rr * w + x - 1] == Level.LADDER or typ[rr * w + x + 1] == Level.LADDER:
						cost += 3.0        # two ladders side by side: only when nothing else will do
						break
				if cost < best_cost:
					best_cost = cost
					best = {"x": x, "top": r, "foot": y - 1, "bottom": b, "exit": exit}
				break        # a taller ladder in the same column is never the better one
			r -= 1
	return best

## May this cell be cut away? Plain stone, away from the rim, nothing standing on or in it, and no other body
## of air behind it (so a cut never opens a way around a lock or into another room).
static func _cuttable(R: Reach, typ: PackedByteArray, keep: Dictionary, lab: PackedInt32Array, i: int, label: int) -> bool:
	if typ[i] != Level.SOLID or keep.has(i):
		return false
	var w := R.w
	var x := i % w
	var y := i / w
	if x < 3 or y < 3 or x >= w - 3 or y >= R.h - 3:
		return false
	for j: int in [i - 1, i + 1, i - w, i + w]:
		if lab[j] != 0 and lab[j] != label:
			return false
	return true

## The least stone to cut so that a jump (or a step) from one of the `only` places lands on a `dst` place. With
## `dist` (steps through the air toward the goal, -1 where there is none) the landing is instead a floor with
## too little room over it that lies nearer the goal: the crawl space it belongs to is then opened.
## Returns {} or {cells, label, why, a, b, low}.
static func _best_carve(R: Reach, typ: PackedByteArray, keep: Dictionary, lab: PackedInt32Array, dst: PackedByteArray, only: PackedInt32Array, dist: PackedInt32Array) -> Dictionary:
	var w := R.w
	var h := R.h
	var crawl := not dist.is_empty()
	var from := only
	if crawl:
		# only the starting places nearest the goal are worth trying
		var near_goal := 1 << 30
		for a in only:
			if a < R.n and dist[a - w] >= 0 and dist[a - w] < near_goal:
				near_goal = dist[a - w]
		from = PackedInt32Array()
		for a in only:
			if a < R.n and dist[a - w] >= 0 and dist[a - w] <= near_goal + 16:
				from.append(a)
	var best := {}
	var best_cost := 1.0e9
	for a in from:
		if a >= R.n or R.st[a] == 0:
			continue
		var ax := a % w
		var ay := a / w
		var label := lab[a - w]
		if label == 0:
			continue
		for by in range(maxi(3, ay + Reach.DY_MIN), mini(h - 3, ay + Reach.DY_MAX) + 1):
			for bx in range(maxi(3, ax - Reach.DX_MAX), mini(w - 3, ax + Reach.DX_MAX) + 1):
				var b := by * w + bx
				if b == a:
					continue
				var low := false
				if R.st[b] != 0:
					if crawl or dst[b] == 0:
						continue
				elif crawl and R.blk[b] == 1 and R.blk[b - w] == 0 and R.blk[b - 2 * w] == 1 and dist[b - w] >= 0 and dist[b - w] < dist[a - w]:
					low = true
				else:
					continue
				var cut := R.jump_blockers(ax, ay, bx, by, low)
				if cut.is_empty() or cut[0] < 0 or cut.size() > CARVE_MAX:
					continue
				var cost := float(cut.size()) + 0.05 * float(absi(bx - ax) + absi(by - ay))
				if cost >= best_cost:
					continue
				var fine := true
				for i in cut:
					if not _cuttable(R, typ, keep, lab, i, label):
						fine = false
						break
					if R.st[i] != 0:
						cost += 1.5        # somebody's floor: only when nothing else will do
				if not fine or cost >= best_cost:
					continue
				best_cost = cost
				best = {"cells": cut, "label": label, "why": "crawl space" if low else "low ceiling", "low": b if low else -1, "a": a, "b": b}
	if not best.is_empty() and int(best["low"]) >= 0:
		# open the rest of the crawl space while at it
		var cells: PackedInt32Array = best["cells"]
		for d: int in [-1, 1]:
			var c := int(best["low"]) + d
			var steps := 0
			while steps < CRAWL_RUN and R.blk[c] == 1 and R.blk[c - w] == 0 and R.blk[c - 2 * w] == 1 and _cuttable(R, typ, keep, lab, c - 2 * w, int(best["label"])):
				if not cells.has(c - 2 * w):
					cells.append(c - 2 * w)
				c += d
				steps += 1
			# where the low floor ends over a drop: room for the head, so that one can step off into it
			if R.blk[c] == 0 and R.plat[c] == 0 and R.blk[c - w] == 0 and R.blk[c - 2 * w] == 1 and _cuttable(R, typ, keep, lab, c - 2 * w, int(best["label"])):
				if not cells.has(c - 2 * w):
					cells.append(c - 2 * w)
		best["cells"] = cells
	return best

## Numbers every connected body of air (roll-only gaps included, locks and breakables standing); stone gets 0.
static func _labels(typ: PackedByteArray, w: int, h: int) -> PackedInt32Array:
	var n := w * h
	var lab := PackedInt32Array()
	lab.resize(n)
	var next := 0
	var queue := PackedInt32Array()
	for s0 in n:
		var c0 := typ[s0]
		if lab[s0] != 0 or c0 == Level.SOLID or c0 == Level.INVIS or c0 >= Level.BREAK:
			continue
		next += 1
		lab[s0] = next
		queue.clear()
		queue.append(s0)
		var head := 0
		while head < queue.size():
			var i := queue[head]
			head += 1
			var x := i % w
			for j: int in [i - 1, i + 1, i - w, i + w]:
				if j < 0 or j >= n or lab[j] != 0 or (j == i - 1 and x == 0) or (j == i + 1 and x == w - 1):
					continue
				var c := typ[j]
				if c == Level.SOLID or c == Level.INVIS or c >= Level.BREAK:
					continue
				lab[j] = next
				queue.append(j)
	return lab

## Steps through the air (roll-only gaps count) from a cell to every other; -1 where there is no way.
static func _air_dist(R: Reach, from: int) -> PackedInt32Array:
	var w := R.w
	var dist := PackedInt32Array()
	dist.resize(R.n)
	dist.fill(-1)
	if R.rblk[from] == 1:
		return dist
	dist[from] = 0
	var queue := PackedInt32Array([from])
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var d := dist[i] + 1
		var x := i % w
		if x > 0 and dist[i - 1] < 0 and R.rblk[i - 1] == 0:
			dist[i - 1] = d
			queue.append(i - 1)
		if x < w - 1 and dist[i + 1] < 0 and R.rblk[i + 1] == 0:
			dist[i + 1] = d
			queue.append(i + 1)
		if i >= w and dist[i - w] < 0 and R.rblk[i - w] == 0:
			dist[i - w] = d
			queue.append(i - w)
		if i + w < R.n and dist[i + w] < 0 and R.rblk[i + w] == 0:
			dist[i + w] = d
			queue.append(i + w)
	return dist

## Ladders ending in mid-air are continued down to the floor below them. Returns the number of cells added.
static func ground_ladders(typ: PackedByteArray, w: int, h: int, keep: Dictionary) -> int:
	var added := 0
	for x in range(1, w - 1):
		for y in range(2, h - 2):
			var i := y * w + x
			if typ[i] != Level.LADDER or typ[i + w] != Level.AIR:
				continue
			var yy := y + 1
			var cells := PackedInt32Array()
			while yy < h - 1 and typ[yy * w + x] == Level.AIR and not keep.get(yy * w + x, false) and cells.size() <= LADDER_DROP:
				cells.append(yy * w + x)
				yy += 1
			var stop := typ[yy * w + x]
			if cells.size() > LADDER_DROP or stop == Level.AIR or stop == Level.LADDER:
				continue
			for c in cells:
				typ[c] = Level.LADDER
			added += cells.size()
	return added
