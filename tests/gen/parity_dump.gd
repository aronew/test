extends SceneTree
## Parity dump for the generator port. Reads the case list and unit vectors written by tools/gen/dump_ref.js,
## runs the GDScript generator on them and writes its own results next to them:
##   gd.jsonl        one line per case: { name, ms, level }
##   gd_units.json   unit results (bit-exact checks are done here, structural ones are compared by compare.js)
##
##   godot --headless --path . -s res://tests/gen/parity_dump.gd -- --dir <scratch dir> [--only <substring>]
##
## Run everything with tools/gen/parity.sh.

const LevelGen = preload("res://src/gen/level_gen.gd")
const Rng = preload("res://src/gen/rng.gd")
const Struct = preload("res://src/gen/struct.gd")
const Recipes = preload("res://src/gen/recipes.gd")
const Template = preload("res://src/gen/template.gd")
const MapGen = preload("res://src/gen/mapgen.gd")
const Loot = preload("res://src/gen/loot.gd")
const World = preload("res://src/gen/world.gd")
const Decorate = preload("res://src/gen/decorate.gd")


# ---- custom recipes, mirrored from tools/gen/dump_ref.js ----------------------------------------------------

static func r_setpiece(s: Variant, o: Dictionary) -> void:
	var a: Variant = s.node("Entrance", {"id": "start"})
	var c: Variant = a.chain(s.node("Combat", {"id": "c1", "template": o.get("tpl")}))
	var x: Variant = c.chain(s.cross("x"))
	var c2: Variant = x.chain(s.node("Combat", {"constraint": "NeverUp"}))
	c2.chain(s.exit("n", {"id": "exitA"}))
	x.chain(s.node("Treasure", {"constraint": "HorizontalOnly"}))
	s.add_rooms("Combat", 3, "start", ["exitA"], 1)
	s.add_between(s.node("Shop"), "start", ["exitA"], 2)
	s.add_after(s.node("Corridor"), "c1")
	s.add_before(s.node("Trap", {"constraint": "NeverDown"}), "exitA")
	s.add_teleports(2)


static func r_constraints(s: Variant, o: Dictionary) -> void:
	var n: Variant = s.node("Entrance", {"id": "start"})
	var list: Array = o.get("list", ["NeverDown", "NeverUp", "NeverRight", "NeverLeft", "HorizontalOnly", "All"])
	for c: String in list:
		n = n.chain(s.node("Combat", {"constraint": c}))
	n.chain(s.exit("next", {"id": "exit"}))
	if o.has("side"):
		s.add_between(s.node("Corridor", {"constraint": o["side"]}), "start", ["exit"], 2)


static func r_fan(s: Variant, o: Dictionary) -> void:
	var a: Variant = s.node("Entrance", {"id": "start"})
	var x: Variant = a.chain(s.cross("x"))
	var count: int = int(o.get("n", 3))
	for i: int in count:
		var g: Variant = o.get("other") if i == 1 else null
		x.chain(s.node("Treasure" if i % 2 == 1 else "Combat", {"group": g}))
	x.chain(s.exit("next", {"id": "exit"}))
	s.add_rooms("Combat", 2, "start", ["exit"], 1)
	s.add_elite_room(1.0)
	s.add_teleports(2)


# ---- helpers ------------------------------------------------------------------------------------------------

static func _args() -> Dictionary:
	var out: Dictionary = {}
	var a: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < a.size():
		if a[i].begins_with("--") and i + 1 < a.size():
			out[a[i].substr(2)] = a[i + 1]
			i += 2
		else:
			i += 1
	return out


static func _read_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("cannot read " + path)
		return null
	return JSON.parse_string(f.get_as_text())


static func _bits(x: float) -> String:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_double(0, x)
	return str(b.decode_s64(0))


static func _from_bits(s: String) -> float:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_s64(0, s.to_int())
	return b.decode_double(0)


class Check:
	var name: String
	var total: int = 0
	var bad: int = 0
	var first: String = ""
	func _init(n: String) -> void:
		name = n
	func eq(got: Variant, want: Variant, what: String = "") -> void:
		total += 1
		var same: bool = (typeof(got) == typeof(want) and got == want) or ((got is int or got is float) and (want is int or want is float) and float(got) == float(want))
		if not same:
			bad += 1
			if first == "":
				first = "%s: got %s, want %s" % [what, str(got), str(want)]
	func to_dict() -> Dictionary:
		return {"name": name, "total": total, "bad": bad, "first": first}


func _initialize() -> void:
	var args: Dictionary = _args()
	var dir: String = args.get("dir", "")
	if dir == "":
		push_error("usage: -- --dir <scratch dir with cases.json>")
		quit(2)
		return
	var only: String = args.get("only", "")
	var skip_levels: bool = args.get("levels", "1") == "0"
	var spec: Variant = _read_json(dir.path_join("cases.json"))
	if spec == null:
		quit(2)
		return
	var extra: Dictionary = {"setpiece": r_setpiece, "constraints": r_constraints, "fan": r_fan}
	var pools: Dictionary = {}
	var raw: Dictionary = {}
	var prep_ms: Dictionary = {}
	var shipped: Dictionary = {}     # libraries of this project (packed with tools/gen/pack_templates.js)
	for lib: String in spec["libs"]:
		raw[lib] = LevelGen.load_library_file(spec["libs"][lib])
		if String(spec["libs"][lib]).contains("/data/templates/"):
			shipped[lib] = true
		var t0: int = Time.get_ticks_usec()
		pools[lib] = LevelGen.prepare(raw[lib])
		prep_ms[lib] = float(Time.get_ticks_usec() - t0) / 1000.0
		print("prepared %s: %d templates -> %d pooled, %.1f ms" % [lib, raw[lib].size(), pools[lib]["templates"].size(), prep_ms[lib]])

	var problems: Array = []
	if not skip_levels:
		var out := FileAccess.open(dir.path_join("gd.jsonl"), FileAccess.WRITE)
		var raw_checked: Dictionary = {}
		var done: int = 0
		var t_all: int = Time.get_ticks_usec()
		for c: Dictionary in spec["cases"]:
			var cname: String = c["name"]
			if only != "" and cname.find(only) < 0:
				continue
			var lib: String = c["lib"]
			var opts: Dictionary = c["opts"].duplicate(true)
			opts["pool"] = pools[lib]
			opts["recipes"] = extra
			var t0: int = Time.get_ticks_usec()
			var level: Dictionary = LevelGen.build(opts)
			var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
			if level["ok"]:
				var err: String = _check_ext(level)
				if err == "" and shipped.has(lib):
					err = _check_markers(level)
				if err != "":
					problems.append(cname + ": " + err)
			# the raw-templates path (no prepared pool) must give the same level; once per library
			if not raw_checked.has(lib) and level["ok"]:
				raw_checked[lib] = true
				var o2: Dictionary = c["opts"].duplicate(true)
				o2["templates"] = raw[lib]
				o2["recipes"] = extra
				var l2: Dictionary = LevelGen.build(o2)
				if JSON.stringify(_strip(l2), "", true, true) != JSON.stringify(_strip(level.duplicate()), "", true, true):
					problems.append(cname + ": build with raw templates differs from build with a prepared pool")
			out.store_line(JSON.stringify({"name": cname, "ms": ms, "level": _strip(level)}, "", true, true))
			done += 1
			if done % 25 == 0:
				print("  %d cases, %.1f s" % [done, float(Time.get_ticks_usec() - t_all) / 1e6])
		out.close()
		print("levels: %d cases in %.1f s" % [done, float(Time.get_ticks_usec() - t_all) / 1e6])

	var units: Variant = _read_json(dir.path_join("units.json"))
	var res: Dictionary = {"checks": [], "prep_ms": prep_ms, "problems": problems}
	if units != null:
		res["checks"] = _unit_checks(units)
		res["struct"] = _structs(units["struct"])
		res["loot"] = _loot(units["loot"])
		res["world"] = _world(units["world"])
		res["decor"] = _decor(units["decor"], dir)
	var f := FileAccess.open(dir.path_join("gd_units.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(res, "", true, true))
	f.close()
	for ch: Dictionary in res["checks"]:
		print("unit %-10s %d checks, %d bad %s" % [ch["name"], ch["total"], ch["bad"], ch["first"]])
	for p: String in problems:
		print("PROBLEM ", p)
	quit(0)


static func _strip(level: Dictionary) -> Dictionary:
	level.erase("ext")
	return level


# What pack_templates.js promises about the shipped libraries, checked on the finished level (random blocks
# applied, unused links walled): every marker can be built where it is.
static func _check_markers(level: Dictionary) -> String:
	var w: int = level["w"]
	var cells: PackedByteArray = level["ext"]["cells"]
	var doorway: Dictionary = {}     # cell index -> true, both sides of every connection
	for d: Dictionary in level["ext"]["doors"]:
		var along_x: bool = d["side"] == "T" or d["side"] == "B"
		for i: int in int(d["size"]):
			var ox: int = i if along_x else 0
			var oy: int = 0 if along_x else i
			doorway[(int(d["y"]) + oy) * w + int(d["x"]) + ox] = true
			doorway[(int(d["cy"]) + oy) * w + int(d["cx"]) + ox] = true
	for m: Dictionary in level["ext"]["markers"]:
		var x: int = m["x"]
		var y: int = m["y"]
		var mw: int = int(m.get("w", 1))
		var mh: int = int(m.get("h", 1))
		var where: String = "%s at %d,%d (room %s)" % [m["type"], x, y, str(m["room"])]
		for i: int in mw:
			if doorway.has(y * w + x + i):
				return where + " is in a doorway"
		if m["type"] == "BreakableFloor":
			for i: int in mw:
				if cells[y * w + x + i] != 35:
					return where + " is not solid"
				var opens: bool = false
				for j: int in range(1, mh + 1):
					if cells[(y + j) * w + x + i] != 35:
						opens = true
				if not opens:
					return where + " has no space below"
				if cells[(y - 1) * w + x + i] == 35:
					return where + " is covered"
		elif m["type"] == "Spikes":
			for i: int in mw:
				var below: int = cells[(y + 1) * w + x + i]
				if cells[y * w + x + i] != 46 or (below != 35 and below != 61):
					return where + " has a cell without air or without a floor"
		else:
			var below: int = cells[(y + 1) * w + x]
			if cells[y * w + x] != 46 or (below != 35 and below != 61):
				return where + " does not stand on a floor"
			if cells[(y - 1) * w + x] == 35 or cells[(y - 2) * w + x] == 35:
				return where + " has no headroom"
	return ""


# The "ext" block is not part of the kit; check it against the grid instead.
static func _check_ext(level: Dictionary) -> String:
	var ext: Dictionary = level["ext"]
	var w: int = level["w"]
	var h: int = level["h"]
	var cells: PackedByteArray = ext["cells"]
	if cells.size() != w * h:
		return "ext.cells has the wrong size"
	for y: int in [0, h / 2, h - 1]:
		if cells.slice(y * w, (y + 1) * w).get_string_from_ascii() != level["grid"][y]:
			return "ext.cells row %d differs from grid" % y
	if ext["markers"].size() != level["loot"].size():
		return "ext.markers count"
	for i: int in level["loot"].size():
		var a: Dictionary = ext["markers"][i]
		var b: Dictionary = level["loot"][i]
		if a["type"] != b["type"] or a["x"] != b["x"] or a["y"] != b["y"] or a["room"] != b["room"] or not a.has("w"):
			return "ext.markers[%d] differs from loot" % i
	if ext["doors"].size() != level["rooms"].size() - 1:
		return "ext.doors count %d for %d rooms" % [ext["doors"].size(), level["rooms"].size()]
	for d: Dictionary in ext["doors"]:
		var dx: int = int(d["cx"]) - int(d["x"])
		var dy: int = int(d["cy"]) - int(d["y"])
		var want: Vector2i = {"L": Vector2i(-1, 0), "R": Vector2i(1, 0), "T": Vector2i(0, -1), "B": Vector2i(0, 1)}[d["side"]]
		if Vector2i(dx, dy) != want:
			return "door %s->%s is not aligned" % [str(d["from"]), str(d["to"])]
		# the opening may be narrowed by the rooms' own walls, but it is never fully walled on either side
		var open_a: int = 0
		var open_b: int = 0
		for i: int in int(d["size"]):
			var ox: int = i if (d["side"] == "T" or d["side"] == "B") else 0
			var oy: int = 0 if (d["side"] == "T" or d["side"] == "B") else i
			if cells[(int(d["y"]) + oy) * w + int(d["x"]) + ox] != 35:
				open_a += 1
			if cells[(int(d["cy"]) + oy) * w + int(d["cx"]) + ox] != 35:
				open_b += 1
		if open_a == 0 or open_b == 0:
			return "door %s->%s is walled shut" % [str(d["from"]), str(d["to"])]
	return ""


static func _unit_checks(u: Dictionary) -> Array:
	var out: Array = []
	var c := Check.new("rng")
	for o: Dictionary in u["rng"]:
		var r := Rng.new(o["seed"])
		for i: int in 20:
			c.eq(r.next(), o["next"][i], "next")
		for i: int in 20:
			c.eq(_bits(r.next_float()), o["float"][i], "float")
		for i: int in 30:
			c.eq(r.next_int(1 + i * 37), o["int"][i], "int")
		c.eq(r.next_int(0), o["int0"][0], "int(0)")
		c.eq(r.next_int(-3), o["int0"][1], "int(-3)")
		c.eq(r.next(), o["int0"][2], "next after int(0)")
		var sh: Array = r.shuffle(range(17))
		for i: int in 17:
			c.eq(sh[i], o["shuffle"][i], "shuffle")
		for i: int in 12:
			c.eq(r.weighted([{"v": 0, "weight": 15}, {"v": 1, "weight": 8}, {"v": 2, "weight": 1}, {"v": 3, "weight": 0.5}])["v"], o["weighted"][i], "weighted")
		for i: int in 10:
			c.eq(r.range_incl(-3, 4), o["range"][i], "range")
		for i: int in 6:
			c.eq(r.pick(["a", "b", "c", "d", "e"]), o["pick"][i], "pick")
		c.eq(r.seed, o["end"], "end seed")
		# the packed shuffle must walk the generator exactly like the Array one
		var r1 := Rng.new(o["seed"])
		var r2 := Rng.new(o["seed"])
		var a1: Array = r1.shuffle(range(40))
		var a2: PackedInt32Array = r2.shuffle_ints(PackedInt32Array(range(40)))
		c.eq(Array(a2), a1, "shuffle_ints")
		c.eq(r2.seed, r1.seed, "shuffle_ints seed")
	out.append(c.to_dict())

	c = Check.new("hypot")
	var k: int = 0
	for a: int in 141:
		for b: int in 141:
			c.eq(_bits(Rng.js_hypot(float(a), float(b))), u["hypot"][k], "hypot(%d,%d)" % [a, b])
			k += 1
	out.append(c.to_dict())

	c = Check.new("round")
	for p: Array in u["round"]:
		var x: float = _from_bits(p[0])
		c.eq(Rng.js_round(x), int(p[1]), "round(%s)" % str(x))
	out.append(c.to_dict())

	c = Check.new("toFixed2")
	for p: Array in u["fixed2"]:
		var x: float = _from_bits(p[0])
		c.eq(_bits(Rng.js_to_fixed2(x)), p[1], "toFixed2(%s)" % str(x))
	out.append(c.to_dict())

	c = Check.new("combos")
	for o: Dictionary in u["combos"]:
		var got: Array = MapGen.exit_combos(int(o["m"]), int(o["n"]))
		c.eq(got.size(), o["c"].size(), "combos(%d,%d) count" % [int(o["m"]), int(o["n"])])
		for i: int in mini(got.size(), o["c"].size()):
			var want := PackedInt32Array()
			for v: Variant in o["c"][i]:
				want.append(int(v))
			c.eq(got[i], want, "combos(%d,%d)[%d]" % [int(o["m"]), int(o["n"]), i])
	out.append(c.to_dict())

	c = Check.new("prettify")
	for p: Array in u["prettify"]:
		c.eq(Loot.prettify(float(p[0])), p[1], "prettify(%s)" % str(p[0]))
	for p: Array in u["price"]:
		c.eq(Loot.price(float(p[0]), float(p[1]), float(p[2])), p[3], "price(%s)" % str(p))
	out.append(c.to_dict())
	return out


static func _structs(list: Array) -> Array:
	var out: Array = []
	for o: Dictionary in list:
		var s := Struct.new(o["seed"], "g")
		Recipes.resolve(o["recipe"]).call(s, {})
		out.append({"recipe": o["recipe"], "seed": o["seed"], "nodes": s.to_json()})
	return out


static func _loot(list: Array) -> Array:
	var out: Array = []
	for o: Dictionary in list:
		out.append({"seed": o["seed"], "out": Loot.economy(o["o"], Rng.new(o["seed"]))})
	return out


static func _world(list: Array) -> Array:
	var out: Array = []
	for o: Dictionary in list:
		out.append({"seed": o["seed"], "out": World.build(int(o["seed"]), o["o"])})
	return out


static func _decor(list: Array, dir: String) -> Array:
	var out: Array = []
	if list.is_empty():
		return out
	# the levels to dress come from the reference dump, so this checks decorate on its own
	var levels: Dictionary = {}
	var want: Dictionary = {}
	for o: Dictionary in list:
		want[o["name"]] = true
	var f := FileAccess.open(dir.path_join("ref.jsonl"), FileAccess.READ)
	while f != null and not f.eof_reached():
		var line: String = f.get_line()
		if line.is_empty():
			continue
		var head: String = line.substr(0, 200)
		for n: String in want:
			if head.find('"name":"%s"' % n) >= 0:
				levels[n] = JSON.parse_string(line)["level"]
	for o: Dictionary in list:
		if not levels.has(o["name"]):
			continue
		var t0: int = Time.get_ticks_usec()
		var d: Dictionary = Decorate.decorate(levels[o["name"]], o["o"])
		out.append({"name": o["name"], "ms": float(Time.get_ticks_usec() - t0) / 1000.0, "out": d})
	return out
