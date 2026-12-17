extends RefCounted
## Level dressing (port of the level kit's decorate.js): cell flags, decor zones, floor and wall junk, wall stamps,
## vegetation, ground smoke, cliff-edge glow, room-type lights and torches. Output: placements, in cells.
##
##   const Decorate = preload("res://src/gen/decorate.gd")
##   var decor := Decorate.decorate(level, {"seed": 5, "biome": {"vegetation": 0.45}})
##
## Pure function of (level, opts); safe on a background thread.

const Rng = preload("res://src/gen/rng.gd")

## The numbers decorate.js reads from the kit's visuals data.
const BIOME_DEFAULTS := {"floorJunkDensity": 0.6, "wallJunkDensity": 0.4, "vegetation": 0.2, "floorStamps": 1,
	"wallStampThreshold": 0.34, "ambientScale": 1.3, "fogScale": 0.5}
const ROOM_LIGHTS := {
	"Exit": {"radius": 140, "intensity": 1.5, "color": "destination biome tint"},
	"Teleport": {"radius": 200, "intensity": 0.7, "color": "blue; 240/4 orange-red once activated"},
	"Healing": {"radius": 250, "intensity": 2, "color": "full; 200/0.5 empty"},
	"EliteRoom": {"radius": 160, "intensity": 2, "color": "red-orange"},
	"Boss": {"radius": 300, "intensity": 5},
	"HiddenDoor": {"radius": 110, "intensity": 4},
	"Shop": {"radius": 160, "intensity": 0.8},
	"Merchant": {"radius": 160, "intensity": 0.8},
}
const LIGHT_TORCH := {"radius": 160, "intensity": 2}
const LIGHT_AMBIENT_FILL := {"radius": 160, "intensity": 0.8}
const LIGHT_HIGHLIGHT := {"radius": 72, "intensity": 1}
const LIGHT_ELITE := {"radius": 240, "intensity": 1.8, "color": "red"}
const RELAX_STEPS: int = 6
const STAMP_NOISE_SCALE: float = 0.3
const VEG_NOISE_SCALE: float = 0.2
const GROUND_FOLIAGE: float = 0.85
const ROOF_MOSS: float = 0.65
const SMOKE_MIN_RUN: int = 4
const JUNK_SIZES: Array = [{"s": 1, "weight": 6}, {"s": 2, "weight": 3}, {"s": 3, "weight": 1}]

# cell flags
const K_NO_DECO: int = 1 << 1
const K_DECORATED: int = 1 << 2
const K_BG_WALL: int = 1 << 3
const K_COLLISION: int = 1 << 6
const K_ONE_WAY: int = 1 << 7
const K_INVISIBLE: int = 1 << 8
const K_ON_GROUND: int = 1 << 9
const K_NEAR_CLIFF: int = 1 << 10
const K_LADDER: int = 1 << 14
const K_DOOR: int = 1 << 17
const K_WALL_USED: int = 1 << 18
const K_GROUND_USED: int = 1 << 19
const K_CEILING: int = 1 << 22
const K_WALL_STAMPED: int = 1 << 23

const C_WALL: int = 35    # '#'
const C_ONEWAY: int = 61  # '='
const C_LADDER: int = 72  # 'H'
const C_INVIS: int = 105  # 'i'
const C_ROLL: int = 114   # 'r'


# Lattice hash of the kit's value noise, with JavaScript's number semantics:
#   n = (x*374761393 + y*668265263 + seed*982451653) | 0;  n = (n ^ (n >>> 13)) * 1274126177 | 0;
#   return ((n ^ (n >>> 16)) >>> 0) / 4294967296
# The second multiply overflows 2^53 in JS, so it is done in doubles here as well.
static func _hash(x: int, y: int, seed: int) -> float:
	var n: int = (x * 374761393 + y * 668265263 + seed * 982451653) & 0xFFFFFFFF
	n = n ^ (n >> 13)
	if n >= 0x80000000:
		n -= 0x100000000
	n = int(float(n) * 1274126177.0) & 0xFFFFFFFF
	n = n ^ (n >> 16)
	return float(n) / 4294967296.0


static func _value(x: float, y: float, seed: int) -> float:
	var xf: float = floor(x)
	var yf: float = floor(y)
	var xi: int = int(xf)
	var yi: int = int(yf)
	var tx: float = x - xf
	var ty: float = y - yf
	var fx: float = tx * tx * (3.0 - 2.0 * tx)
	var fy: float = ty * ty * (3.0 - 2.0 * ty)
	var a: float = _hash(xi, yi, seed)
	var b: float = _hash(xi + 1, yi, seed)
	var c: float = _hash(xi, yi + 1, seed)
	var d: float = _hash(xi + 1, yi + 1, seed)
	return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy


## Value noise with smooth interpolation, octave sum normalised to 0..1 (the kit's noise2).
static func noise(x: float, y: float, scale: float, octaves: int, seed: int) -> float:
	var sum: float = 0.0
	var amp: float = 1.0
	var tot: float = 0.0
	var f: float = scale
	for o: int in octaves:
		sum += _value(x * f, y * f, seed) * amp
		tot += amp
		amp *= 0.5
		f *= 2.0
	return sum / tot


static func _has_any(s: String, words: Array) -> bool:
	for w: String in words:
		if s.contains(w):
			return true
	return false


static func _light(base: Dictionary, preset: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate()
	out.merge(preset, true)
	return out


## Dress a level built by LevelGen.build().
## o: seed (level.seed), biome { floorJunkDensity (0.6), wallJunkDensity (0.4), vegetation (0.2), wallStampThreshold (0.34) }
## Returns { zones:[{x,y,w,h}], floorJunk:[{x,y}], wallJunk:[{x,y,size}], wallStamps:[{x,y,size}],
##   vegetation:[{x,y,kind:"foliage"|"moss"}], smoke:[{x,y,w}], lights:[{x,y,radius,intensity,why?,color?}],
##   props:[{kind:"torch",x,y}], counts:{...} }   (all in cells)
static func decorate(level: Dictionary, o: Dictionary = {}) -> Dictionary:
	var seed_v: Variant = o.get("seed")
	if seed_v == null or float(seed_v) == 0.0:
		seed_v = level.get("seed")
	if seed_v == null or float(seed_v) == 0.0:
		seed_v = 1
	var rng := Rng.new(seed_v)
	var biome: Dictionary = BIOME_DEFAULTS.duplicate()
	var ob: Variant = o.get("biome")
	if ob is Dictionary:
		biome.merge(ob, true)
	var floor_junk_density: float = float(biome["floorJunkDensity"])
	var wall_junk_density: float = float(biome["wallJunkDensity"])
	var veg_level: float = float(biome["vegetation"])
	var stamp_limit: float = float(biome["wallStampThreshold"]) * 0.9
	var w: int = int(level["w"])
	var h: int = int(level["h"])
	# grid with a 2-cell solid apron, so neighbour reads need no bounds checks:  g[(y + 2) * gw + x + 2]
	var gw: int = w + 4
	var gh: int = h + 4
	var g := PackedByteArray()
	g.resize(gw * gh)
	g.fill(C_WALL)
	var rows: Array = level["grid"]
	for y: int in h:
		var row: PackedByteArray = String(rows[y]).to_ascii_buffer()
		var base: int = (y + 2) * gw + 2
		for x: int in w:
			g[base + x] = row[x]
	var solid := PackedByteArray()     # 1 where '#', 'i' or 'r'
	solid.resize(gw * gh)
	for i: int in gw * gh:
		var ch: int = g[i]
		solid[i] = 1 if (ch == C_WALL or ch == C_INVIS or ch == C_ROLL) else 0
	var noise_seed: int = rng.next_int(1000000)
	var flags := PackedInt32Array()
	flags.resize(w * h)
	var in_room := PackedByteArray()
	in_room.resize(w * h)
	var level_rooms: Array = level["rooms"]
	for r: Dictionary in level_rooms:
		var rx: int = int(r["x"])
		var ry: int = int(r["y"])
		for y: int in range(maxi(ry, 0), mini(ry + int(r["h"]), h)):
			for x: int in range(maxi(rx, 0), mini(rx + int(r["w"]), w)):
				in_room[y * w + x] = 1

	# 1. cell flags
	for y: int in h:
		for x: int in w:
			var gi: int = (y + 2) * gw + x + 2
			var c: int = g[gi]
			var fl: int = 0
			var is_solid: bool = solid[gi] == 1
			if is_solid:
				fl |= K_COLLISION
			if c == C_INVIS:
				fl |= K_INVISIBLE
			if c == C_ONEWAY:
				fl |= K_ONE_WAY
			if c == C_LADDER:
				fl |= K_LADDER
			if not is_solid and in_room[y * w + x] == 1:
				fl |= K_BG_WALL
				var ground: bool = solid[gi + gw] == 1 or g[gi + gw] == C_ONEWAY
				if ground:
					fl |= K_ON_GROUND
				if solid[gi - gw] == 1:
					fl |= K_CEILING
				if ground:
					for d: int in [-1, 1]:
						if solid[gi + gw + d] == 0 and g[gi + gw + d] != C_ONEWAY and solid[gi + 2 * gw + d] == 0 \
								and g[gi + 2 * gw + d] != C_ONEWAY and solid[gi + d] == 0:
							fl |= K_NEAR_CLIFF
							break
			flags[y * w + x] = fl
	var loot: Array = level.get("loot", [])
	for m: Dictionary in loot:
		var door: bool = _has_any(String(m["type"]), ["Door", "Exit", "Lock", "Start"])
		var mx: int = int(m["x"])
		var my: int = int(m["y"])
		for k: int in (3 if door else 2):
			if mx >= 0 and my - k >= 0 and mx < w and my - k < h:
				flags[(my - k) * w + mx] |= (K_DOOR | K_NO_DECO) if door else K_NO_DECO

	var zones: Array = []
	var floor_junk: Array = []
	var wall_junk: Array = []
	var wall_stamps: Array = []
	var vegetation: Array = []
	var smoke: Array = []
	var lights: Array = []
	var props: Array = []

	# 2. room-type set pieces first (they claim cells)
	for r: Dictionary in level_rooms:
		var feat: Variant = null
		for m: Dictionary in loot:
			if m["room"] == r["uid"] and not _has_any(String(m["type"]), ["Spikes", "Breakable", "RandomLoot"]):
				feat = m
				break
		if feat == null:
			continue
		var fx: int = int(feat["x"])
		var fy: int = int(feat["y"])
		var rtype: String = r["type"]
		if rtype.contains("Treasure"):
			var rx: int = int(r["x"])
			var ry: int = int(r["y"])
			for y: int in range(maxi(ry, 0), mini(ry + int(r["h"]), h)):
				for x: int in range(maxi(rx, 0), mini(rx + int(r["w"]), w)):
					flags[y * w + x] |= K_NO_DECO
			for d: int in [-7, 7]:
				props.append({"kind": "torch", "x": fx + d, "y": fy - 4})
				lights.append(_light({"x": fx + d, "y": fy - 4}, LIGHT_TORCH))
			lights.append(_light({"x": fx, "y": fy - 6}, LIGHT_AMBIENT_FILL))
		elif ROOM_LIGHTS.has(rtype):
			lights.append(_light({"x": fx, "y": fy - 1, "why": rtype}, ROOM_LIGHTS[rtype]))

	# 3. ground zones: 5 tall, >= 3 wide
	var zone_block: int = K_DOOR | K_NO_DECO | K_DECORATED | K_LADDER
	var above_block: int = K_NO_DECO | K_DOOR
	for y: int in h:
		var x0: int = -1
		for x: int in w + 1:
			var ok: bool = false
			if x < w:
				var fl: int = flags[y * w + x]
				if (fl & K_ON_GROUND) != 0 and (fl & zone_block) == 0:
					ok = true
					for k: int in range(1, 5):
						# cells above the level are solid; flags outside are 0
						if y - k < 0 or solid[(y - k + 2) * gw + x + 2] == 1 or (flags[(y - k) * w + x] & above_block) != 0:
							ok = false
							break
			if ok and x0 < 0:
				x0 = x
			if (not ok or x == w) and x0 >= 0:
				var zw: int = x - x0
				if zw >= 3:
					zones.append({"x": x0, "y": y - 4, "w": zw, "h": 5})
					for i: int in range(x0, x):
						for k: int in 5:
							flags[(y - k) * w + i] |= K_DECORATED
				x0 = -1

	# 4. junk per zone
	var junk_block: int = K_WALL_USED | K_DOOR | K_LADDER | K_COLLISION | K_NO_DECO
	for z: Dictionary in zones:
		var zx: int = z["x"]
		var zy: int = z["y"]
		var zw: int = z["w"]
		var zh: int = z["h"]
		var pieces: int = maxi(1, int(floor(float(zw) / 1.5)))
		var drop: int = int(floor((1.0 - floor_junk_density) * float(pieces)))
		var idx: Array = rng.shuffle(range(pieces))
		var start: int = clampi(drop, 0, pieces) if drop >= 0 else maxi(pieces + drop, 0)   # Array.prototype.slice(drop)
		for q: int in range(start, pieces):
			var i: int = idx[q]
			var x: int = zx + int(floor((float(i) + 0.5) * float(zw) / float(pieces)))
			var gy: int = zy + 4
			if x >= 0 and gy >= 0 and x < w and gy < h:
				if (flags[gy * w + x] & K_GROUND_USED) == 0:
					floor_junk.append({"x": x, "y": gy})
					flags[gy * w + x] |= K_GROUND_USED
			else:
				floor_junk.append({"x": x, "y": gy})
		var budget: float = float(zw) * float(zh - 1) * wall_junk_density
		var np: int = int(ceil(budget)) * 3
		if np < 0:
			np = 0
		var px := PackedFloat64Array()
		var py := PackedFloat64Array()
		px.resize(np)
		py.resize(np)
		for i: int in np:
			px[i] = float(zx) + 0.25 + rng.next_float() * (float(zw) - 0.5)
			py[i] = float(zy) + 0.25 + rng.next_float() * (float(zh) - 1.5)
		var lo_x: float = float(zx) + 0.3
		var hi_x: float = float(zx + zw) - 0.3
		var lo_y: float = float(zy) + 0.3
		var hi_y: float = float(zy + zh) - 1.3
		for it: int in RELAX_STEPS:
			for i: int in np:
				var fx: float = 0.0
				var fy: float = 0.0
				var pxi: float = px[i]
				var pyi: float = py[i]
				for j: int in np:
					if j == i:
						continue
					var dx: float = pxi - px[j]
					var dy: float = pyi - py[j]
					var d2: float = dx * dx + dy * dy + 0.01
					if d2 < 4.0:
						fx += dx / d2
						fy += dy / d2
				var nx: float = pxi + fx * 0.1
				if nx < lo_x:
					nx = lo_x
				if nx > hi_x:
					nx = hi_x
				var ny: float = pyi + fy * 0.1
				if ny < lo_y:
					ny = lo_y
				if ny > hi_y:
					ny = hi_y
				px[i] = nx
				py[i] = ny
		for i: int in np:
			if budget <= 0.0:
				break
			var size: int = int(rng.weighted(JUNK_SIZES)["s"])
			var x: int = int(floor(px[i]))
			var y: int = int(floor(py[i]))
			var inside: bool = x >= 0 and y >= 0 and x < w and y < h
			if inside and (flags[y * w + x] & junk_block) != 0:
				continue
			wall_junk.append({"x": x, "y": y, "size": size})
			if inside:
				flags[y * w + x] |= K_WALL_USED
			budget -= float(size * size)

	# 5. wall stamps (noise below threshold, square must be free back wall), vegetation, smoke, cliff glow
	var stamp_block: int = K_WALL_USED | K_WALL_STAMPED | K_NO_DECO
	for s: int in [6, 4, 3, 2, 1]:
		var y: int = 0
		while y + s <= h:
			var x: int = 0
			while x + s <= w:
				# the kit tests the noise first; testing the square first gives the same result with far fewer noise calls
				var ok: bool = true
				for j: int in s:
					var o2: int = (y + j) * w + x
					for i: int in s:
						var v: int = flags[o2 + i]
						if (v & K_BG_WALL) == 0 or (v & stamp_block) != 0:
							ok = false
							break
					if not ok:
						break
				if ok and noise(float(x), float(y), STAMP_NOISE_SCALE, 3, noise_seed) < stamp_limit:
					if rng.chance(0.15 if s == 1 else 0.5):
						wall_stamps.append({"x": x, "y": y, "size": s})
						for j: int in s:
							for i: int in s:
								flags[(y + j) * w + x + i] |= K_WALL_STAMPED
				x += s
			y += s
	var veg_min: float = 1.0 - veg_level
	for y: int in h:
		for x: int in w:
			var gi: int = (y + 2) * gw + x + 2
			if g[gi] != C_WALL:
				continue
			var can_foliage: bool = y >= 1 and solid[gi - gw] == 0 and g[gi - gw] != C_LADDER and in_room[(y - 1) * w + x] == 1
			var can_moss: bool = y + 1 < h and solid[gi + gw] == 0 and in_room[(y + 1) * w + x] == 1
			if not can_foliage and not can_moss:
				continue
			if noise(float(x + 999), float(y), VEG_NOISE_SCALE, 4, noise_seed) < veg_min:
				continue
			if can_foliage and rng.chance(GROUND_FOLIAGE):
				vegetation.append({"x": x, "y": y - 1, "kind": "foliage"})
			if can_moss and rng.chance(ROOF_MOSS):
				vegetation.append({"x": x, "y": y + 1, "kind": "moss"})
	for y: int in h:
		var x0: int = -1
		for x: int in w + 1:
			var ok: bool = false
			if x < w:
				var fl: int = flags[y * w + x]
				ok = (fl & K_ON_GROUND) != 0 and (fl & K_DOOR) == 0
			if ok and x0 < 0:
				x0 = x
			if not ok and x0 >= 0:
				if x - x0 >= SMOKE_MIN_RUN:
					smoke.append({"x": x0, "y": y, "w": x - x0})
				x0 = -1
	for y: int in h:
		for x: int in w:
			if (flags[y * w + x] & K_NEAR_CLIFF) != 0:
				lights.append(_light({"x": x, "y": float(y) + 1.5, "why": "cliff edge"}, LIGHT_HIGHLIGHT))
	for m: Dictionary in level.get("mobs", []):
		if m.get("elite", false):
			lights.append(_light({"x": int(m["x"]), "y": int(m["y"]) - 1, "why": "elite"}, LIGHT_ELITE))

	var out: Dictionary = {"zones": zones, "floorJunk": floor_junk, "wallJunk": wall_junk, "wallStamps": wall_stamps,
		"vegetation": vegetation, "smoke": smoke, "lights": lights, "props": props}
	var counts: Dictionary = {}
	for k: String in out:
		counts[k] = out[k].size()
	out["counts"] = counts
	return out
