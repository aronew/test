extends RefCounted
## Template placement - the stitcher (port of the level kit's mapgen.js).
##
##  * the root gets a random template of its type; breadth-first, every placed room picks a combination
##    of its exit links for its children
##  * each child takes a template of its type whose enter link faces the parent link; doors are aligned;
##    room rectangles may not overlap
##  * candidates are shuffled, scored (-200 per earlier use of the same template, minus a penalty for
##    growing the map past 90 cells), best wins
##  * a failed child undoes its siblings and tries the next link combination; a dead end restarts the map
##    (up to MAX_TRIES)
##  * GENMAP_TRY maps are made and the one with the fewest repeated templates wins
##
## The results are bit-identical to the kit for the same seed. The speed comes from the prepared pool
## (template.gd): candidates are pre-bucketed by link side, link size and child count, with the child's
## offset from the door anchor precomputed, and overlap tests only look at rooms near the door.
##
## No class_name on purpose:  const MapGen = preload("res://src/gen/mapgen.gd")

const Rng = preload("res://src/gen/rng.gd")
const Template = preload("res://src/gen/template.gd")

const MAX_TRIES: int = 2048
const GENMAP_TRY: int = 5
const REPEAT_PENALTY: int = 25000
const USE_PENALTY: int = 200
const SPREAD: int = 90

## Which parent-link sides a child accepts, as a bit mask (L=1, R=2, T=4, B=8).
const CONSTRAINT_MASK := {
	"All": 15, "NeverDown": 7, "NeverUp": 11, "NeverRight": 13, "NeverLeft": 14,
	"HorizontalOnly": 3, "HorizontalLevelDirOnly": 2, "VerticalOnly": 12,
	"RightOnly": 2, "LeftOnly": 1, "UpOnly": 4, "DownOnly": 8,
}


## Every n-of-m subset of positions 0..m-1 (Gosper's hack over bitmasks), each followed by its reversal
## when it has 2+ entries - the kit's exitCombos, on positions instead of link objects.
static func exit_combos(m: int, n: int) -> Array:
	var out: Array = []
	if n == 0:
		return [PackedInt32Array()]
	if n > m or m > 16:
		return out
	var v: int = (1 << n) - 1
	var lim: int = 1 << m
	while v < lim:
		var c := PackedInt32Array()
		for i: int in m:
			if v & (1 << i):
				c.append(i)
		out.append(c)
		if c.size() >= 2:
			var r: PackedInt32Array = c.duplicate()
			r.reverse()
			out.append(r)
		var t: int = v | (v - 1)
		var low: int = v & -v
		var ctz: int = 0
		while (low >> ctz) != 1:
			ctz += 1
		v = (t + 1) | (((~t & -~t) - 1) >> (ctz + 1))
		if v == 0:
			break
	return out


class GenState extends RefCounted:
	# tree, flattened in pre-order (index 0 is the root)
	var count: int = 0
	var nodes: Array = []
	var n_nch := PackedInt32Array()
	var n_children: Array = []            # PackedInt32Array per node
	var n_cmask := PackedInt32Array()
	var n_cand: Array = []                # candidate Dictionary per node (table.cand)
	var n_type := PackedStringArray()
	var root_pool := PackedInt32Array()
	# pool views
	var tw: PackedInt32Array
	var th: PackedInt32Array
	var use_idx: PackedInt32Array
	var link_side: Array
	var link_size: Array
	var link_dx: Array
	var link_dy: Array
	var link_free: Array
	# per-try state (the result of a successful try is read from here)
	var n_tpl := PackedInt32Array()
	var n_plink := PackedInt32Array()
	var n_x := PackedInt32Array()
	var n_y := PackedInt32Array()
	var n_clinks: Array = []
	var placed := PackedInt32Array()
	var placed_n: int = 0
	var rx0 := PackedInt32Array()
	var ry0 := PackedInt32Array()
	var rx1 := PackedInt32Array()
	var ry1 := PackedInt32Array()
	var use := PackedInt32Array()
	var queue := PackedInt32Array()
	var repeats: int = 0
	# scratch
	var nx0 := PackedInt32Array()
	var ny0 := PackedInt32Array()
	var nx1 := PackedInt32Array()
	var ny1 := PackedInt32Array()
	var cbuf := PackedInt32Array()
	var combo_cache: Dictionary = {}
	# generator state and stats
	var seed: int = 1
	var errors: Dictionary = {}


## Place templates on the room tree under `root` (a Struct.RoomNode).
##   prepared : Template.prepare(templates)
##   opts     : maps (5), maxTries (2048)
## Returns { ok:false, stats:{errors, tries} } or
##   { ok:true, rooms:[{node, tpl, x, y, plink, clinks}], score, repeats, stats:{errors, tries}, mapsMade }
## where tpl is a pool index (prepared.templates[tpl]) and plink / clinks are link indices of that template
## (plink is -1 for the root).
static func generate(root: Variant, prepared: Dictionary, seed: Variant, opts: Dictionary = {}) -> Dictionary:
	var s := _make_state(root, prepared)
	s.seed = Rng.seed_from(seed)
	var v: Variant = opts.get("maps")
	var maps_n: int = int(v) if (v != null and int(v) != 0) else GENMAP_TRY
	v = opts.get("maxTries")
	var max_tries: int = int(v) if (v != null and int(v) != 0) else MAX_TRIES
	var tries: int = 0
	var best: Dictionary = {}
	var best_score: int = 0
	var maps_made: int = 0
	for m: int in maps_n:
		for t: int in max_tries:
			tries += 1
			if _try_map(s):
				var score: int = -(s.repeats - 1) * REPEAT_PENALTY
				# stable sort by score, best first == the first map with the highest score
				if maps_made == 0 or score > best_score:
					best_score = score
					best = {
						"placed": s.placed.slice(0, s.placed_n), "tpl": s.n_tpl.duplicate(), "x": s.n_x.duplicate(),
						"y": s.n_y.duplicate(), "plink": s.n_plink.duplicate(), "clinks": s.n_clinks.duplicate(),
						"repeats": s.repeats,
					}
				maps_made += 1
				break
	var stats: Dictionary = {"errors": s.errors, "tries": tries}
	if maps_made == 0:
		return {"ok": false, "stats": stats}
	var rooms: Array = []
	var b_tpl: PackedInt32Array = best["tpl"]
	var b_x: PackedInt32Array = best["x"]
	var b_y: PackedInt32Array = best["y"]
	var b_plink: PackedInt32Array = best["plink"]
	var b_clinks: Array = best["clinks"]
	for i: int in best["placed"]:
		rooms.append({"node": s.nodes[i], "tpl": b_tpl[i], "x": b_x[i], "y": b_y[i], "plink": b_plink[i], "clinks": b_clinks[i]})
	return {"ok": true, "rooms": rooms, "score": best_score, "repeats": best["repeats"], "stats": stats, "mapsMade": maps_made}


static func _make_state(root: Variant, p: Dictionary) -> GenState:
	var s := GenState.new()
	s.tw = p["w"]
	s.th = p["h"]
	s.use_idx = p["use_idx"]
	s.link_side = p["link_side"]
	s.link_size = p["link_size"]
	s.link_dx = p["link_dx"]
	s.link_dy = p["link_dy"]
	s.link_free = p["link_free"]
	# pre-order walk, like the kit's `all`
	var index_of: Dictionary = {}
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Variant = stack.pop_back()
		index_of[n] = s.nodes.size()
		s.nodes.append(n)
		var kids: Array = n.children
		for k: int in range(kids.size() - 1, -1, -1):
			stack.append(kids[k])
	var count: int = s.nodes.size()
	s.count = count
	var forced: Dictionary = {}
	var max_cand: int = 1
	for i: int in count:
		var n: Variant = s.nodes[i]
		var kids := PackedInt32Array()
		for c: Variant in n.children:
			kids.append(index_of[c])
		s.n_children.append(kids)
		s.n_nch.append(kids.size())
		var cname: String = n.constraint if n.constraint != "" else "All"
		if not CONSTRAINT_MASK.has(cname):
			push_error("mapgen: unknown constraint '%s' (treated as All)" % cname)
		s.n_cmask.append(int(CONSTRAINT_MASK.get(cname, 15)))
		s.n_type.append(n.type)
		var table: Dictionary
		if n.template != null:
			var key: String = n.group + "\n" + String(n.template)
			if not forced.has(key):
				forced[key] = Template.build_table(p, Template.list_for_template(p, n.group, String(n.template)))
			table = forced[key]
		else:
			table = Template.table_for(p, n.group, n.type)
		s.n_cand.append(table["cand"])
		for cl: Array in table["cand"].values():
			max_cand = maxi(max_cand, cl[Template.CL_N])
		if i == 0:
			var nch: int = kids.size()
			s.root_pool = table["root"][nch] if nch < table["root"].size() else PackedInt32Array()
	s.n_tpl.resize(count)
	s.n_plink.resize(count)
	s.n_x.resize(count)
	s.n_y.resize(count)
	s.n_clinks.resize(count)
	for i: int in count:
		s.n_clinks[i] = PackedInt32Array()
	s.placed.resize(count)
	s.rx0.resize(count)
	s.ry0.resize(count)
	s.rx1.resize(count)
	s.ry1.resize(count)
	s.queue.resize(count)
	s.nx0.resize(count)
	s.ny0.resize(count)
	s.nx1.resize(count)
	s.ny1.resize(count)
	s.cbuf.resize(max_cand)
	s.use.resize(maxi(1, int(p["use_n"])))
	return s


# One attempt at a whole map. Returns true when every node is placed; the result is left in `s`.
# place() of the kit is inlined in the innermost loop; all hot state lives in locals.
static func _try_map(s: GenState) -> bool:
	var root_pool: PackedInt32Array = s.root_pool
	if root_pool.is_empty():
		return false   # no template for the root type; the kit does not touch the rng here either
	var tw: PackedInt32Array = s.tw
	var th: PackedInt32Array = s.th
	var use_idx: PackedInt32Array = s.use_idx
	var link_side: Array = s.link_side
	var link_size: Array = s.link_size
	var link_dx: Array = s.link_dx
	var link_dy: Array = s.link_dy
	var link_free: Array = s.link_free
	var n_nch: PackedInt32Array = s.n_nch
	var n_children: Array = s.n_children
	var n_cmask: PackedInt32Array = s.n_cmask
	var n_cand: Array = s.n_cand
	var n_tpl: PackedInt32Array = s.n_tpl
	var n_plink: PackedInt32Array = s.n_plink
	var n_x: PackedInt32Array = s.n_x
	var n_y: PackedInt32Array = s.n_y
	var n_clinks: Array = s.n_clinks
	var placed: PackedInt32Array = s.placed
	var rx0: PackedInt32Array = s.rx0
	var ry0: PackedInt32Array = s.ry0
	var rx1: PackedInt32Array = s.rx1
	var ry1: PackedInt32Array = s.ry1
	var use: PackedInt32Array = s.use
	var queue: PackedInt32Array = s.queue
	var nx0: PackedInt32Array = s.nx0
	var ny0: PackedInt32Array = s.ny0
	var nx1: PackedInt32Array = s.nx1
	var ny1: PackedInt32Array = s.ny1
	var cbuf: PackedInt32Array = s.cbuf
	var combo_cache: Dictionary = s.combo_cache
	var sd: int = s.seed

	n_tpl.fill(-1)
	n_plink.fill(-1)
	use.fill(0)

	sd = sd * 16807 % 2147483647
	var rt: int = root_pool[(sd & 0x3fffffff) % root_pool.size()]
	n_tpl[0] = rt
	n_x[0] = 0
	n_y[0] = 0
	placed[0] = 0
	var placed_n: int = 1
	rx0[0] = 0
	ry0[0] = 0
	rx1[0] = tw[rt]
	ry1[0] = th[rt]
	use[use_idx[rt]] = 1
	var bx0: int = 0
	var by0: int = 0
	var bx1: int = tw[rt]
	var by1: int = th[rt]
	queue[0] = 0
	var qh: int = 0
	var qt: int = 1
	var free := PackedInt32Array()

	while qh < qt:
		var n: int = queue[qh]
		qh += 1
		var nch: int = n_nch[n]
		if nch == 0:
			continue
		var ptpl: int = n_tpl[n]
		var plink: int = n_plink[n]
		# exit links of this room: kind != enter, minus the link its parent used
		free.clear()
		for li: int in link_free[ptpl]:
			if li != plink:
				free.append(li)
		var m: int = free.size()
		var ckey: int = (m << 8) | nch
		var combos: Variant = combo_cache.get(ckey)
		if combos == null:
			combos = exit_combos(m, nch)
			combo_cache[ckey] = combos
		var cn: int = combos.size()
		var perm := PackedInt32Array()
		perm.resize(cn)
		for i: int in cn:
			perm[i] = i
		var si: int = cn - 1
		while si > 0:
			sd = sd * 16807 % 2147483647
			var sj: int = (sd & 0x3fffffff) % (si + 1)
			var tmp: int = perm[si]
			perm[si] = perm[sj]
			perm[sj] = tmp
			si -= 1

		var px: int = n_x[n]
		var py: int = n_y[n]
		var pw: int = tw[ptpl]
		var ph: int = th[ptpl]
		var p_side: PackedInt32Array = link_side[ptpl]
		var p_size: PackedInt32Array = link_size[ptpl]
		var p_dx: PackedInt32Array = link_dx[ptpl]
		var p_dy: PackedInt32Array = link_dy[ptpl]
		var kids: PackedInt32Array = n_children[n]
		var ok: bool = false
		var ci: int = 0
		while ci < cn and not ok:
			var pattern: PackedInt32Array = combos[perm[ci]]
			ci += 1
			ok = true
			var saved: int = placed_n
			for i: int in nch:
				var child: int = kids[i]
				var li: int = free[pattern[i]]
				# ---------------- place(child, n, link li) ----------------
				var side: int = p_side[li]
				if ((n_cmask[child] >> side) & 1) == 0:
					ok = false
					break
				var cl: Variant = n_cand[child].get(side | (p_size[li] << 2) | (n_nch[child] << 14))
				if cl == null:
					ok = false
					break
				var ax: int
				var ay: int
				if side == 1:        # R
					ax = px + pw
					ay = py + p_dy[li]
				elif side == 0:      # L
					ax = px
					ay = py + p_dy[li]
				elif side == 2:      # T
					ax = px + p_dx[li]
					ay = py
				else:                # B
					ax = px + p_dx[li]
					ay = py + ph
				var cnt: int = cl[0]
				var c_ox: PackedInt32Array = cl[1]
				var c_oy: PackedInt32Array = cl[2]
				var c_w: PackedInt32Array = cl[3]
				var c_h: PackedInt32Array = cl[4]
				var c_use: PackedInt32Array = cl[7]
				# placed rooms that can touch any candidate of this door
				var ux0: int = ax + cl[8]
				var uy0: int = ay + cl[9]
				var ux1: int = ax + cl[10]
				var uy1: int = ay + cl[11]
				var nn: int = 0
				for j: int in placed_n:
					if rx0[j] < ux1 and ux0 < rx1[j] and ry0[j] < uy1 and uy0 < ry1[j]:
						nx0[nn] = rx0[j]
						ny0[nn] = ry0[j]
						nx1[nn] = rx1[j]
						ny1[nn] = ry1[j]
						nn += 1
				var cc: int = 0
				if nn == 0:
					for q: int in cnt:
						cbuf[q] = q
					cc = cnt
				else:
					for q: int in cnt:
						var x0: int = ax + c_ox[q]
						var y0: int = ay + c_oy[q]
						var x1: int = x0 + c_w[q]
						var y1: int = y0 + c_h[q]
						var hit: bool = false
						for k: int in nn:
							if nx0[k] < x1 and x0 < nx1[k] and ny0[k] < y1 and y0 < ny1[k]:
								hit = true
								break
						if not hit:
							cbuf[cc] = q
							cc += 1
				if cc == 0:
					ok = false
					break
				# rng.shuffle(cands)
				si = cc - 1
				while si > 0:
					sd = sd * 16807 % 2147483647
					var sj2: int = (sd & 0x3fffffff) % (si + 1)
					var tmp2: int = cbuf[si]
					cbuf[si] = cbuf[sj2]
					cbuf[sj2] = tmp2
					si -= 1
				# score; a stable sort by score (best first) picks the first candidate with the highest score.
				# Scores are never above 0, so the first 0 wins outright.
				var best: int = -1
				if placed_n > 5:
					var bw: int = bx1 - bx0
					var bh: int = by1 - by0
					var best_s: float = 0.0
					for q: int in cc:
						var c: int = cbuf[q]
						var x: int = ax + c_ox[c]
						var y: int = ay + c_oy[c]
						var ex: int = bx0 - x
						var e2: int = x + c_w[c] - bx1
						if e2 > ex:
							ex = e2
						if ex < 0:
							ex = 0
						var ey: int = by0 - y
						e2 = y + c_h[c] - by1
						if e2 > ey:
							ey = e2
						if ey < 0:
							ey = 0
						var sc: float = 0.0
						if bw + ex > 90 or bh + ey > 90:
							# Math.hypot(ex, ey) / 10, as V8 computes it
							var mx: float = float(ex if ex > ey else ey)
							if mx > 0.0:
								var na: float = float(ex) / mx
								var nb: float = float(ey) / mx
								sc = 0.0 - (sqrt(na * na + nb * nb) * mx) / 10.0
						var u: int = use[c_use[c]]
						if u != 0:
							sc -= float(u * 200)
						if best < 0 or sc > best_s:
							best = c
							best_s = sc
							if sc == 0.0:
								break
				else:
					var best_u: int = 0
					for q: int in cc:
						var c: int = cbuf[q]
						var u: int = use[c_use[c]]
						if best < 0 or u < best_u:
							best = c
							best_u = u
							if u == 0:
								break
				var bx: int = ax + c_ox[best]
				var by: int = ay + c_oy[best]
				var bt: int = cl[5][best]
				n_tpl[child] = bt
				n_plink[child] = cl[6][best]
				n_x[child] = bx
				n_y[child] = by
				placed[placed_n] = child
				rx0[placed_n] = bx
				ry0[placed_n] = by
				rx1[placed_n] = bx + c_w[best]
				ry1[placed_n] = by + c_h[best]
				placed_n += 1
				use[c_use[best]] += 1
				if bx < bx0:
					bx0 = bx
				if by < by0:
					by0 = by
				if bx + c_w[best] > bx1:
					bx1 = bx + c_w[best]
				if by + c_h[best] > by1:
					by1 = by + c_h[best]
				# ---------------- end place ----------------
			if ok:
				var order := PackedInt32Array()
				order.resize(nch)
				for i: int in nch:
					order[i] = free[pattern[i]]
				n_clinks[n] = order
			else:
				# undo the siblings placed for this combination (the bounding box is NOT restored, as in the kit)
				for j: int in range(saved, placed_n):
					var k: int = placed[j]
					use[use_idx[n_tpl[k]]] -= 1
					n_tpl[k] = -1
				placed_n = saved
		if not ok:
			var ty: String = s.n_type[n]
			s.errors[ty] = int(s.errors.get(ty, 0)) + 1
			s.seed = sd
			return false
		for i: int in nch:
			queue[qt] = kids[i]
			qt += 1

	s.seed = sd
	s.placed_n = placed_n
	var rep: int = 0
	for u: int in use:
		if u > rep:
			rep = u
	s.repeats = rep
	return true
