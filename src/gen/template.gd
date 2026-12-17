extends RefCounted
## Room template format, door anchors, mirroring, random-block variants and pools
## (port of the level kit's template.js, plus the prepared pool the GDScript stitcher runs on).
##
## One template (rows are top-down):
##   { id, type, group, flags:[...], w, h, rows:[String], links:[{side,kind,pos,size}],
##     rnd:[{kind,x,y,w,h}], markers:[{type,x,y,w,h,...}] }
## Tiles: '#' wall  '.' air  '=' one-way platform  'H' ladder  'i' invisible wall  'r' roll-only gap  '/' '\' slopes
## Links sit on the border. side L/R: rows pos..pos+size-1 of column 0 / w-1.  side T/B: columns pos..pos+size-1 of row 0 / h-1.
##   kind: 'enter' (the parent connects here), 'exit' (children connect here) or 'either'.
## Door anchor (used to align two rooms): L/R = bottom cell of the opening, T/B = left cell of the opening.
##
## No class_name on purpose:  const Template = preload("res://src/gen/template.gd")

const Rng = preload("res://src/gen/rng.gd")

const OPP := {"L": "R", "R": "L", "T": "B", "B": "T"}
const SIDE_INDEX := {"L": 0, "R": 1, "T": 2, "B": 3}
const SIDE_NAME: Array = ["L", "R", "T", "B"]
const OPP_INDEX: Array = [1, 0, 3, 2]
const KIND_ENTER: int = 0
const KIND_EXIT: int = 1
const KIND_EITHER: int = 2

const CH_WALL: int = 35    # '#'
const CH_AIR: int = 46     # '.'

# Candidate list layout (one Array per parent side / link size / child count), see build_table().
const CL_N: int = 0
const CL_OX: int = 1
const CL_OY: int = 2
const CL_W: int = 3
const CL_H: int = 4
const CL_TPL: int = 5
const CL_LINK: int = 6
const CL_USE: int = 7
const CL_MINX: int = 8
const CL_MINY: int = 9
const CL_MAXX: int = 10
const CL_MAXY: int = 11


# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

## Read one JSON file holding a template or an array of templates. Returns [] on error.
static func load_file(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("template: cannot open %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return []
	var text: String = f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(text)
	if data is Array:
		return data
	if data is Dictionary:
		return [data]
	push_error("template: %s is not a template or an array of templates" % path)
	return []


## Read every *.json of a folder, in file-name order (the kit's loadDir).
static func load_dir(dir: String) -> Array:
	var out: Array = []
	var names: Array = Array(DirAccess.get_files_at(dir))
	names.sort()
	for n: String in names:
		if n.ends_with(".json"):
			out.append_array(load_file(dir.path_join(n)))
	return out


## Copy of a template with every number an int and the optional arrays present.
## JSON.parse_string returns floats; the generator needs ints.
static func normalize(t: Dictionary) -> Dictionary:
	var out: Dictionary = t.duplicate()
	out["id"] = String(t.get("id", ""))
	out["type"] = String(t.get("type", ""))
	out["group"] = String(t.get("group", ""))
	out["w"] = int(t.get("w", 0))
	out["h"] = int(t.get("h", 0))
	var flags: Array = []
	var v: Variant = t.get("flags")
	if v is Array:
		for f: Variant in v:
			flags.append(String(f))
	out["flags"] = flags
	var rows: Array = []
	for r: Variant in t.get("rows", []):
		rows.append(String(r))
	out["rows"] = rows
	var links: Array = []
	for l: Dictionary in t.get("links", []):
		var nl: Dictionary = l.duplicate()
		nl["side"] = String(l["side"])
		nl["kind"] = String(l.get("kind", "either"))
		nl["pos"] = int(l["pos"])
		nl["size"] = int(l["size"])
		links.append(nl)
	out["links"] = links
	var rnd: Array = []
	v = t.get("rnd")
	if v is Array:
		for b: Dictionary in v:
			var nb: Dictionary = b.duplicate()
			nb["kind"] = String(b["kind"])
			for k: String in ["x", "y", "w", "h"]:
				nb[k] = int(b[k])
			rnd.append(nb)
	out["rnd"] = rnd
	var markers: Array = []
	v = t.get("markers")
	if v is Array:
		for m: Dictionary in v:
			var nm: Dictionary = m.duplicate()
			nm["type"] = String(m["type"])
			for k: String in ["x", "y", "w", "h"]:
				nm[k] = int(m.get(k, 1 if (k == "w" or k == "h") else 0))
			markers.append(nm)
	out["markers"] = markers
	return out


# ---------------------------------------------------------------------------
# Kit functions
# ---------------------------------------------------------------------------

## Door anchor cell [x, y] of a link, in template cells.
static func door(t: Dictionary, l: Dictionary) -> Array:
	var side: String = l["side"]
	var pos: int = int(l["pos"])
	var size: int = int(l["size"])
	if side == "L":
		return [0, pos + size - 1]
	if side == "R":
		return [int(t["w"]) - 1, pos + size - 1]
	if side == "T":
		return [pos, 0]
	return [pos, int(t["h"]) - 1]


static func _flip_row(r: String) -> String:
	var n: int = r.length()
	var b := PackedByteArray()
	b.resize(n)
	var src: PackedByteArray = r.to_ascii_buffer()
	for i: int in n:
		var c: int = src[n - 1 - i]
		if c == 47:       # '/'
			c = 92
		elif c == 92:     # '\'
			c = 47
		b[i] = c
	return b.get_string_from_ascii()


## Mirrored copy (left-right): id gets "~f", L and R links swap, slopes swap, blocks and markers move.
## Expects a normalized template.
static func flip(t: Dictionary) -> Dictionary:
	var w: int = t["w"]
	var m: Dictionary = t.duplicate()
	m["id"] = String(t["id"]) + "~f"
	m["flipped"] = true
	var rows: Array = []
	for r: String in t["rows"]:
		rows.append(_flip_row(r))
	m["rows"] = rows
	var links: Array = []
	for l: Dictionary in t["links"]:
		var nl: Dictionary = l.duplicate()
		var side: String = l["side"]
		if side == "L":
			nl["side"] = "R"
		elif side == "R":
			nl["side"] = "L"
		if side == "T" or side == "B":
			nl["pos"] = w - int(l["pos"]) - int(l["size"])
		links.append(nl)
	m["links"] = links
	var rnd: Array = []
	for b: Dictionary in t["rnd"]:
		var nb: Dictionary = b.duplicate()
		nb["x"] = w - int(b["x"]) - int(b["w"])
		rnd.append(nb)
	m["rnd"] = rnd
	var markers: Array = []
	for k: Dictionary in t["markers"]:
		var nk: Dictionary = k.duplicate()
		nk["x"] = w - int(k["x"]) - int(k["w"])
		markers.append(nk)
	m["markers"] = markers
	return m


## Row-major ASCII bytes (w*h) of a normalized template.
static func cells_of(t: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	for r: String in t["rows"]:
		out.append_array(r.to_ascii_buffer())
	return out


## Variant: every random block is applied with 50% (one rng.chance per block, in order).
## Returns the row strings, like the kit's T.variant.
static func variant(t: Dictionary, rng: Rng) -> Array:
	var w: int = t["w"]
	var h: int = t["h"]
	var g: PackedByteArray = cells_of(t)
	for b: Dictionary in t["rnd"]:
		if rng.chance(0.5):
			var c: int = CH_WALL if b["kind"] == "add" else CH_AIR
			# blocks may hang over the edge; only cells inside the template count
			for y: int in range(maxi(int(b["y"]), 0), mini(int(b["y"]) + int(b["h"]), h)):
				for x: int in range(maxi(int(b["x"]), 0), mini(int(b["x"]) + int(b["w"]), w)):
					g[y * w + x] = c
	var rows: Array = []
	for y: int in h:
		rows.append(g.slice(y * w, (y + 1) * w).get_string_from_ascii())
	return rows


## The kit's pool: { group: { type: [template, mirrored copy, template, ...] } }.
## Templates without the NoFlip flag also offer a mirrored copy. Expects raw or normalized templates.
static func pool(templates: Array) -> Dictionary:
	var p: Dictionary = {}
	for raw: Dictionary in templates:
		var t: Dictionary = normalize(raw)
		_pool_add(p, t)
		if not t["flags"].has("NoFlip"):
			_pool_add(p, flip(t))
	return p


static func _pool_add(p: Dictionary, x: Dictionary) -> void:
	var g: String = x["group"]
	var ty: String = x["type"]
	if not p.has(g):
		p[g] = {}
	if not p[g].has(ty):
		p[g][ty] = []
	p[g][ty].append(x)


# ---------------------------------------------------------------------------
# Prepared pool: everything the stitcher needs, precomputed once per library.
# Immutable after prepare(); safe to share between threads.
# ---------------------------------------------------------------------------

## Build the prepared pool for a template library (an Array of template Dictionaries, raw from JSON is fine).
## The result may mix several groups (for example a biome plus "common").
static func prepare(templates: Array) -> Dictionary:
	var tpls: Array = []                 # pooled templates incl. mirrored copies
	var by_group: Dictionary = {}        # group -> type -> PackedInt32Array of pool indices (insertion order)
	for raw: Dictionary in templates:
		var t: Dictionary = normalize(raw)
		_prep_add(tpls, by_group, t)
		if not t["flags"].has("NoFlip"):
			_prep_add(tpls, by_group, flip(t))
	var n: int = tpls.size()
	var ids := PackedStringArray()
	var tw := PackedInt32Array()
	var th := PackedInt32Array()
	var use_idx := PackedInt32Array()
	ids.resize(n)
	tw.resize(n)
	th.resize(n)
	use_idx.resize(n)
	var cells: Array = []
	var link_side: Array = []
	var link_size: Array = []
	var link_kind: Array = []
	var link_dx: Array = []
	var link_dy: Array = []
	var link_free: Array = []
	var use_of: Dictionary = {}
	for i: int in n:
		var t: Dictionary = tpls[i]
		ids[i] = t["id"]
		tw[i] = t["w"]
		th[i] = t["h"]
		if not use_of.has(t["id"]):
			use_of[t["id"]] = use_of.size()
		use_idx[i] = use_of[t["id"]]
		cells.append(cells_of(t))
		var links: Array = t["links"]
		var ls := PackedInt32Array()
		var lz := PackedInt32Array()
		var lk := PackedInt32Array()
		var lx := PackedInt32Array()
		var ly := PackedInt32Array()
		var lf := PackedInt32Array()
		for j: int in links.size():
			var l: Dictionary = links[j]
			ls.append(int(SIDE_INDEX.get(l["side"], 3)))
			lz.append(int(l["size"]))
			var kind: int = KIND_ENTER if l["kind"] == "enter" else (KIND_EXIT if l["kind"] == "exit" else KIND_EITHER)
			lk.append(kind)
			var d: Array = door(t, l)
			lx.append(d[0])
			ly.append(d[1])
			if kind != KIND_ENTER:
				lf.append(j)
		link_side.append(ls)
		link_size.append(lz)
		link_kind.append(lk)
		link_dx.append(lx)
		link_dy.append(ly)
		link_free.append(lf)
	var p: Dictionary = {
		"templates": tpls, "ids": ids, "w": tw, "h": th, "use_idx": use_idx, "use_n": use_of.size(),
		"cells": cells, "link_side": link_side, "link_size": link_size, "link_kind": link_kind,
		"link_dx": link_dx, "link_dy": link_dy, "link_free": link_free, "by_group": by_group,
		"tables": {}, "empty_table": {},
	}
	p["empty_table"] = build_table(p, PackedInt32Array())
	# candidate tables per group and type, with the kit's fallback to the "common" group
	var common: Dictionary = by_group.get("common", {})
	var common_tables: Dictionary = {}
	for ty: String in common:
		common_tables[ty] = build_table(p, common[ty])
	var tables: Dictionary = {}
	for g: String in by_group:
		var tg: Dictionary = {}
		if g == "common":
			tg = common_tables
		else:
			for ty: String in by_group[g]:
				tg[ty] = build_table(p, by_group[g][ty])
			for ty: String in common_tables:
				if not tg.has(ty):
					tg[ty] = common_tables[ty]
		tables[g] = tg
	p["tables"] = tables
	p["common_tables"] = common_tables
	return p


static func _prep_add(tpls: Array, by_group: Dictionary, x: Dictionary) -> void:
	var g: String = x["group"]
	var ty: String = x["type"]
	if not by_group.has(g):
		by_group[g] = {}
	if not by_group[g].has(ty):
		by_group[g][ty] = PackedInt32Array()
	var arr: PackedInt32Array = by_group[g][ty]
	arr.append(tpls.size())
	by_group[g][ty] = arr
	tpls.append(x)


## Candidate table of a node without a forced template (the kit's candidatesFor, own group first, else "common").
static func table_for(p: Dictionary, group: String, type: String) -> Dictionary:
	var tg: Variant = p["tables"].get(group)
	if tg == null:
		tg = p["common_tables"]
	var t: Variant = tg.get(type)
	if t == null:
		return p["empty_table"]
	return t


## Pool indices for a node with a forced template id: every template of the node's group, then of "common",
## whose id (without the first "~f") equals the forced id. Same order (and duplicates) as the kit.
static func list_for_template(p: Dictionary, group: String, template_id: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var by_group: Dictionary = p["by_group"]
	var ids: PackedStringArray = p["ids"]
	for src: Dictionary in [by_group.get(group, {}), by_group.get("common", {})]:
		for ty: String in src:
			for i: int in src[ty]:
				var id: String = ids[i]
				var k: int = id.find("~f")
				if k >= 0:
					id = id.substr(0, k) + id.substr(k + 2)
				if id == template_id:
					out.append(i)
	return out


## Precompute, for an ordered list of pool indices, the root pools and the candidate lists the placer uses.
##   table.root[nch]                         pool indices with at least nch non-enter links
##   table.cand[side | size << 2 | nch << 14] candidate list for a parent link on `side` with `size`
##                                            and a child that has nch children; candidates keep the kit's order
##                                            (templates in list order, links in template order)
## A candidate stores the child's offset from the parent-link anchor, so the placer only adds and compares.
static func build_table(p: Dictionary, list: PackedInt32Array) -> Dictionary:
	var tw: PackedInt32Array = p["w"]
	var th: PackedInt32Array = p["h"]
	var use_idx: PackedInt32Array = p["use_idx"]
	var max_free: int = 0
	for ti: int in list:
		max_free = maxi(max_free, p["link_free"][ti].size())
	var root: Array = []
	var cand: Dictionary = {}
	for nch: int in max_free + 1:
		var rp := PackedInt32Array()
		for ti: int in list:
			var free_n: int = p["link_free"][ti].size()
			if free_n < nch:
				continue
			rp.append(ti)
			var ls: PackedInt32Array = p["link_side"][ti]
			var lz: PackedInt32Array = p["link_size"][ti]
			var lk: PackedInt32Array = p["link_kind"][ti]
			var lx: PackedInt32Array = p["link_dx"][ti]
			var ly: PackedInt32Array = p["link_dy"][ti]
			for li: int in ls.size():
				var kind: int = lk[li]
				if kind == KIND_EXIT:
					continue
				var free_excl: int = free_n - (1 if kind != KIND_ENTER else 0)
				if free_excl < nch:
					continue
				var cside: int = ls[li]
				var pside: int = OPP_INDEX[cside]
				var key: int = pside | (lz[li] << 2) | (nch << 14)
				var cl: Variant = cand.get(key)
				if cl == null:
					cl = [0, PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array(),
						PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), 0, 0, 0, 0]
					cand[key] = cl
				var ox: int = 0
				var oy: int = 0
				if cside == 0:        # child link on L, parent link on R
					oy = -ly[li]
				elif cside == 1:      # child link on R, parent link on L
					ox = -tw[ti]
					oy = -ly[li]
				elif cside == 3:      # child link on B, parent link on T
					ox = -lx[li]
					oy = -th[ti]
				else:                 # child link on T, parent link on B
					ox = -lx[li]
				cl[CL_OX].append(ox)
				cl[CL_OY].append(oy)
				cl[CL_W].append(tw[ti])
				cl[CL_H].append(th[ti])
				cl[CL_TPL].append(ti)
				cl[CL_LINK].append(li)
				cl[CL_USE].append(use_idx[ti])
				if cl[CL_N] == 0:
					cl[CL_MINX] = ox
					cl[CL_MINY] = oy
					cl[CL_MAXX] = ox + tw[ti]
					cl[CL_MAXY] = oy + th[ti]
				else:
					cl[CL_MINX] = mini(cl[CL_MINX], ox)
					cl[CL_MINY] = mini(cl[CL_MINY], oy)
					cl[CL_MAXX] = maxi(cl[CL_MAXX], ox + tw[ti])
					cl[CL_MAXY] = maxi(cl[CL_MAXY], oy + th[ti])
				cl[CL_N] += 1
		root.append(rp)
	return {"list": list, "root": root, "cand": cand, "max_free": max_free}
