extends RefCounted
## Every generated level, checked against what the hero can really do (the reach model, see src/gen/reach.gd):
##   - nothing can trap the hero: every place a body fits can get back to the entrance, locks shut or open;
##   - everything placed in the level can be reached once the locks are open;
##   - a way on can be reached.
## Stage.generate has already repaired the level (Mend); this looks at the result with a fresh analysis.
## Args: --seeds=3  --only=biome/recipe/seed  --dump=1 (out/reach_*.txt)  --notes=1  --why=x,y;x,y  --doors=1  --kinds=1
##       --objects=1 (every combination of single locks, hidden walls and breakable floors: slow)

func run(h) -> void:
	var n_seeds := int(h.args.get("seeds", "3"))
	var combos := [["undercroft", "undercroft", "start"], ["cistern", "cistern", "standard"], ["foundry", "foundry", "standard"],
		["undercroft", "undercroft", "transition"], ["cistern", "cistern", "transition"], ["foundry", "foundry", "transition"], ["belfry", "undercroft", "boss"]]
	var levels := 0
	var unproven := 0
	var trapped_total := 0
	var missed_total := 0
	var no_way_on := 0
	var retried := 0
	var worst_ms := 0
	var sum_ms := 0
	var ladders := 0
	var cuts := 0
	var skipped := 0
	var far_total := 0
	var between_bad := 0
	var between_states := 0
	var object_states := 0
	var object_bad := 0
	var cleared := 0
	var far_kinds := {}
	var far_runs_total := 0
	var air_total := 0
	for combo: Array in combos:
		for s in n_seeds:
			var seed: int = 1000 + s * 37 + String(combo[2]).hash() % 50
			var spec := {"biome": combo[0], "group": combo[1], "recipe": combo[2], "seed": seed, "tier": 1, "scrolls": 3, "raw": true,
				"exits": {"next-a": {"to": "a", "label": "A"}, "next-b": {"to": "b", "label": "B"}, "next": {"to": "n", "label": "N"}}}
			if h.args.has("only") and String(h.args["only"]) != "%s/%s/%d" % [combo[0], combo[2], seed]:
				continue
			if h.args.has("tries"):
				spec["tries"] = int(h.args["tries"])        # --tries=1: what the first attempt looks like
			G.new_run(seed)
			Mend.debug = h.args.has("debug")
			var built: Dictionary = Stage.generate(spec)
			if not built.get("ok", false):
				h.expect("%s/%s/%d builds" % [combo[0], combo[2], seed], false)
				continue
			var gen: Dictionary = built["gen"]
			var fix: Dictionary = gen["ext"]["mend"]
			var markers: Array = gen["ext"]["markers"]
			var pf := Stage.playfield(gen)
			var cells := Stage.shut_cells(pf, markers)
			var L: Level = pf["level"]
			levels += 1
			unproven += 0 if built["proven"] else 1
			retried += int(built["tries"]) - 1
			worst_ms = maxi(worst_ms, int(fix.get("ms", 0)))
			sum_ms += int(fix.get("ms", 0))
			ladders += int(fix.get("ladders", 0))
			cuts += int(fix.get("carved", 0))
			skipped += (fix["skip"] as Dictionary).size()
			cleared += int(fix.get("cleared", 0))
			var mend_line := "  proven %s tries %d: ladders %d (%d cells, %d grounded) cut %d left out %d rounds %d %d ms" % [built["proven"], built["tries"], fix.get("ladders", 0), fix.get("added", 0), fix.get("grounded", 0), fix.get("carved", 0), (fix["skip"] as Dictionary).size(), fix.get("rounds", 0), fix.get("ms", 0)]
			if h.args.has("notes"):
				mend_line += "\n    " + "; ".join(PackedStringArray(fix["notes"]))
			var rows: Array = (gen["grid"] as Array).duplicate()
			var line := "%s/%s/%d %dx%d:" % [combo[0], combo[2], seed, L.w, L.h]
			line += mend_line
			var exit_free := false
			for open: bool in [false, true]:
				var R := Reach.of(cells, L.w, L.h, open)
				var start := -1
				for m: Dictionary in markers:
					if m["type"] == "Start":
						start = R.node_below(int(m["x"]), int(m["y"]))
				if start < 0:
					line += " NO START"
					continue
				var sc := R.node_xy(start)
				var air := R.air_nodes(sc.x, sc.y - 1)
				var back := R.flood(PackedInt32Array([start]), true)
				var fwd := R.flood(PackedInt32Array([start]), false)
				var bad := 0
				var bad_runs := {}
				for a in air:
					if back[a] == 0:
						bad += 1
						bad_runs[R.run[a]] = true
						if open:
							var c := R.node_xy(a)
							rows[c.y - 1] = String(rows[c.y - 1]).substr(0, c.x) + "!" + String(rows[c.y - 1]).substr(c.x + 1)
				if open:
					for id in R.n:
						if fwd[id] == 1 and R.st[id] != 0:
							var c2 := R.node_xy(id)
							if String(rows[c2.y - 1])[c2.x] == ".":
								rows[c2.y - 1] = String(rows[c2.y - 1]).substr(0, c2.x) + "+" + String(rows[c2.y - 1]).substr(c2.x + 1)
				var missed: Array = []
				for mi in markers.size():
					var m: Dictionary = markers[mi]
					if m["type"] in ["Spikes", "BreakableFloor", "Start"] or (fix["skip"] as Dictionary).has(mi):
						continue
					var t := R.node_below(int(m["x"]), int(m["y"]))
					if t >= 0 and fwd[t] == 1 and m["type"] == "ExitDoor" and not open:
						exit_free = true
					if t < 0 or fwd[t] == 0:
						missed.append(String(m["type"]))
						if open:
							var yy := int(m["y"])
							rows[yy] = String(rows[yy]).substr(0, int(m["x"])) + "?" + String(rows[yy]).substr(int(m["x"]) + 1)
				# standing room that looks within reach (same body of air) but is not: scenery the hero cannot get onto
				var far := 0
				var far_runs := {}
				for a in air:
					if fwd[a] == 0 and a < R.n:
						far += 1
						if open and not far_runs.has(R.run[a]):
							var kind_of := "platform" if R.typ[a] == Level.ONEWAY else ("ladder top" if R.typ[a] == Level.LADDER else "stone")
							far_kinds[kind_of] = int(far_kinds.get(kind_of, 0)) + 1
							if h.args.has("far"):
								print("    out of reach: %s floor at %s" % [kind_of, R.node_xy(a)])
						far_runs[R.run[a]] = true
				if open:
					far_total += far
					far_runs_total += far_runs.size()
					air_total += air.size()
				trapped_total += bad
				if open:
					missed_total += missed.size()
				var kinds := {}
				for k in R.e_kind:
					kinds[Reach.KIND_NAMES[k]] = int(kinds.get(Reach.KIND_NAMES[k], 0)) + 1
				line += "  [%s] %d ms, %d moves, air %d, trapped %d cells in %d runs, missed %s" % ["open" if open else "shut", R.ms, R.e_from.size(), air.size(), bad, bad_runs.size(), missed]
				if open and h.args.has("kinds"):
					line += " %s" % kinds
			# the states in between: floors and hidden walls broken with the doors shut; keys used with the seals shut
			var kinds_here := 0
			for c in cells:
				if c >= Level.BREAK:
					kinds_here |= Reach.BREAKS if c == Level.BREAK else (Reach.KEYS if c == Level.DOOR else Reach.SEALS)
			var seen_masks := {0: true, kinds_here: true}
			for m0 in range(1, Reach.OPEN_ALL):
				var mask: int = m0 & kinds_here
				if seen_masks.has(mask):
					continue
				seen_masks[mask] = true
				between_states += 1
				var Rm := Reach.of_state(cells, L.w, L.h, mask)
				var sm := -1
				for m: Dictionary in markers:
					if m["type"] == "Start":
						sm = Rm.node_below(int(m["x"]), int(m["y"]))
				if sm < 0:
					continue
				var scm := Rm.node_xy(sm)
				var back_m := Rm.flood(PackedInt32Array([sm]), true)
				var fwd_m := Rm.flood(PackedInt32Array([sm]), false)
				var in_air := {}
				var bad_m := 0
				for a in Rm.air_nodes(scm.x, scm.y - 1):
					in_air[a] = true
					if back_m[a] == 0:
						bad_m += 1
				var missed_m := 0
				for mi in markers.size():
					var m: Dictionary = markers[mi]
					if m["type"] in ["Spikes", "BreakableFloor", "Start"] or (fix["skip"] as Dictionary).has(mi):
						continue
					var t := Rm.node_below(int(m["x"]), int(m["y"]))
					if t >= 0 and in_air.has(t) and fwd_m[t] == 0:
						missed_m += 1
				between_bad += bad_m + missed_m
				if bad_m + missed_m > 0:
					line += "  [state %d] trapped %d, out of reach %d" % [mask, bad_m, missed_m]
			if h.args.has("objects"):
				# every lock, hidden wall and breakable floor on its own: all the ways some can be open and the rest shut
				var objs: Array = []
				var names: Array = []
				for mi: int in pf["gates"]:
					objs.append(pf["gates"][mi])
					names.append(String(markers[mi]["type"]))
				for m: Dictionary in markers:
					if m["type"] == "BreakableFloor":
						var fc: Array = []
						for fy in range(int(m["y"]), int(m["y"]) + int(m.get("h", 1))):
							for fx in range(int(m["x"]), int(m["x"]) + int(m.get("w", 1))):
								if L.cells[fy * L.w + fx] == Level.BREAK:
									fc.append(Vector2i(fx, fy))
						objs.append(fc)
						names.append("BreakableFloor")
				var o_start := Vector2i(-1, -1)
				var o_targets: Array = []
				for mi in markers.size():
					var m: Dictionary = markers[mi]
					if m["type"] == "Start":
						o_start = Vector2i(int(m["x"]), int(m["y"]))
					elif not (m["type"] in ["Spikes", "BreakableFloor"]) and not (fix["skip"] as Dictionary).has(mi):
						o_targets.append(Vector2i(int(m["x"]), int(m["y"])))
				if objs.size() >= 2 and objs.size() <= 6:
					for sub in range(1, (1 << objs.size()) - 1):
						var cs := L.cells.duplicate()
						var open_names: Array = []
						for oi in objs.size():
							var is_open := sub & (1 << oi) != 0
							if is_open:
								open_names.append(names[oi])
							for c: Vector2i in objs[oi]:
								cs[c.y * L.w + c.x] = Level.AIR if is_open else Level.DOOR
						object_states += 1
						if not Mend._proven(cs, L.w, L.h, o_start, o_targets, [0]):
							object_bad += 1
							line += "\n    NOT PROVEN with only these open: %s" % [open_names]
			var has_exit := false
			for m: Dictionary in markers:
				if m["type"] == "ExitDoor":
					has_exit = true
			if has_exit and not exit_free:
				# every way on is behind a lock: Stage.mend has checked that the key opens one
				line += "  (way on: behind a key lock)" if built["proven"] else "  NO WAY ON"
				no_way_on += 0 if built["proven"] else 1
			print(line)
			if h.args.has("why") and String(h.args.get("only", "")) == "%s/%s/%d" % [combo[0], combo[2], seed]:
				for open: bool in [false, true]:
					var Rw := Reach.of(cells, L.w, L.h, open)
					var sw := -1
					for m: Dictionary in markers:
						if m["type"] == "Start":
							sw = Rw.node_below(int(m["x"]), int(m["y"]))
					var fw := Rw.flood(PackedInt32Array([sw]), false)
					var bw := Rw.flood(PackedInt32Array([sw]), true)
					var lab := Rw.air_labels()
					print("  start node %s label %d" % [Rw.node_xy(sw), lab[sw - L.w]])
					for part: String in String(h.args["why"]).split(";"):
						var xy := part.split(",")
						var qx := int(xy[0])
						var qy := int(xy[1])
						var q := Rw.node_below(qx, qy)
						var rmi: int = L.room_at[qy * L.w + qx]
						var rmd: Dictionary = L.rooms[rmi] if rmi >= 0 else {}
						print("  [%s] cell %d,%d typ %d label %d room %s at %s,%s -> node %s" % ["open" if open else "shut", qx, qy, Rw.typ[qy * L.w + qx], lab[qy * L.w + qx], rmd.get("template", "?"), rmd.get("x", "?"), rmd.get("y", "?"), str(Rw.node_xy(q)) if q >= 0 else "none"])
						if q < 0:
							continue
						print("     st %d fwd %d back %d" % [Rw.st[q], fw[q], bw[q]])
						for e in Rw.e_from.size():
							if Rw.e_from[e] == q:
								print("     out %s -> %s%s  back %d" % [Reach.KIND_NAMES[Rw.e_kind[e]], Rw.node_xy(Rw.e_to[e]), " (ladder)" if Rw.e_to[e] >= Rw.n else "", bw[Rw.e_to[e]]])
							if Rw.e_to[e] == q:
								print("     in  %s <- %s%s  fwd %d" % [Reach.KIND_NAMES[Rw.e_kind[e]], Rw.node_xy(Rw.e_from[e]), " (ladder)" if Rw.e_from[e] >= Rw.n else "", fw[Rw.e_from[e]]])
			if h.args.has("doors"):
				var R2 := Reach.of(cells, L.w, L.h, true)
				var st2 := -1
				for m: Dictionary in markers:
					if m["type"] == "Start":
						st2 = R2.node_below(int(m["x"]), int(m["y"]))
				var f2 := R2.flood(PackedInt32Array([st2]), false)
				var b2 := R2.flood(PackedInt32Array([st2]), true)
				var got := {}
				var tot := {}
				var ret := {}
				for id in R2.n:
					if R2.st[id] != 0:
						var ri := L.room_at[id]
						tot[ri] = int(tot.get(ri, 0)) + 1
						if f2[id] == 1:
							got[ri] = int(got.get(ri, 0)) + 1
						if b2[id] == 1:
							ret[ri] = int(ret.get(ri, 0)) + 1
				var by_uid := {}
				for ri in L.rooms.size():
					by_uid[L.rooms[ri]["uid"]] = ri
				for ri in L.rooms.size():
					var r: Dictionary = L.rooms[ri]
					print("   room %2d %-10s %-28s at %3d,%3d %2dx%2d  reached %3d/%3d  can return %3d" % [ri, r["type"], r["template"], r["x"], r["y"], r["w"], r["h"], int(got.get(ri, 0)), int(tot.get(ri, 0)), int(ret.get(ri, 0))])
				for d: Dictionary in gen["ext"]["doors"]:
					var a: int = by_uid[d["from"]]
					var b: int = by_uid[d["to"]]
					print("   door %2d -> %2d  side %s size %d at %d,%d   %s -> %s" % [a, b, d["side"], d["size"], d["x"], d["y"], "reached" if int(got.get(a, 0)) > 0 else "-", "reached" if int(got.get(b, 0)) > 0 else "-"])
			if h.args.has("dump"):
				var f := FileAccess.open("res://out/reach_%s_%s_%d.txt" % [combo[0], combo[2], seed], FileAccess.WRITE)
				for r: String in rows:
					f.store_line(r)
				f.close()
	print("levels %d: unproven %d, trapped cells %d, unreachable things %d, no way on %d; retries %d; ladders %d, stone cut %d, things left out %d; check+repair avg %d ms, worst %d ms" % [levels, unproven, trapped_total, missed_total, no_way_on, retried, ladders, cuts, skipped, sum_ms / maxi(1, levels), worst_ms])
	print("standing room in the same air that the hero cannot get onto: %d of %d cells, in %d floors %s; idle platform cells taken out: %d" % [far_total, air_total, far_runs_total, far_kinds, cleared])
	h.expect("levels were built", levels > 0)
	h.expect("every level is proven traversable", unproven == 0)
	h.expect("nowhere can the hero be trapped", trapped_total == 0)
	h.expect("everything placed can be reached", missed_total == 0)
	h.expect("a way on can always be reached", no_way_on == 0)
	h.expect("the same holds in the %d lock states in between (%d faults)" % [between_states, between_bad], between_bad == 0)
	if h.args.has("objects"):
		print("every lock, hidden wall and breakable floor taken singly: %d combinations, %d not proven" % [object_states, object_bad])
