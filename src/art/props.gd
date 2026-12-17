class_name Props
## Pixel-art props painted in code at load time. A tiny painter draws simple shapes into an image, then an
## automatic bevel, grain and outline pass turns them into shaded sprites that share the biome's palette.
## get_prop(kind, pal, variant) returns {"tex": Texture2D, "anchor": Vector2 (px from the top-left)}.

class Painter:
	var img: Image
	var w: int
	var h: int
	func _init(w_: int, h_: int) -> void:
		w = w_
		h = h_
		img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	func px(x: int, y: int, c: Color) -> void:
		if x >= 0 and y >= 0 and x < w and y < h:
			img.set_pixel(x, y, c)
	func at(x: int, y: int) -> Color:
		if x < 0 or y < 0 or x >= w or y >= h:
			return Color(0, 0, 0, 0)
		return img.get_pixel(x, y)
	func rect(x: int, y: int, rw: int, rh: int, c: Color) -> void:
		for j in range(y, y + rh):
			for i in range(x, x + rw):
				px(i, j, c)
	func line(x0: int, y0: int, x1: int, y1: int, c: Color) -> void:
		var dx := absi(x1 - x0)
		var dy := -absi(y1 - y0)
		var sx := 1 if x0 < x1 else -1
		var sy := 1 if y0 < y1 else -1
		var err := dx + dy
		while true:
			px(x0, y0, c)
			if x0 == x1 and y0 == y1:
				break
			var e2 := 2 * err
			if e2 >= dy:
				err += dy
				x0 += sx
			if e2 <= dx:
				err += dx
				y0 += sy
	func oval(cx: float, cy: float, rx: float, ry: float, c: Color) -> void:
		for j in range(int(floor(cy - ry)), int(ceil(cy + ry)) + 1):
			for i in range(int(floor(cx - rx)), int(ceil(cx + rx)) + 1):
				var u := (i + 0.5 - cx) / maxf(0.01, rx)
				var v := (j + 0.5 - cy) / maxf(0.01, ry)
				if u * u + v * v <= 1.0:
					px(i, j, c)
	func poly(pts: PackedVector2Array, c: Color) -> void:
		var y0 := h
		var y1 := 0
		for p in pts:
			y0 = mini(y0, int(floor(p.y)))
			y1 = maxi(y1, int(ceil(p.y)))
		for j in range(maxi(0, y0), mini(h, y1 + 1)):
			var yy := j + 0.5
			var xs: Array = []
			for k in pts.size():
				var a := pts[k]
				var b := pts[(k + 1) % pts.size()]
				if (a.y <= yy and b.y > yy) or (b.y <= yy and a.y > yy):
					xs.append(a.x + (yy - a.y) / (b.y - a.y) * (b.x - a.x))
			xs.sort()
			for k in range(0, xs.size() - 1, 2):
				for i in range(int(round(xs[k])), int(round(xs[k + 1]))):
					px(i, j, c)
	## Lightens pixels whose upper or left neighbour is empty and darkens those open below or to the right.
	func bevel(amount: float = 0.22) -> void:
		var src := img.duplicate() as Image
		for j in h:
			for i in w:
				var c := src.get_pixel(i, j)
				if c.a < 0.5:
					continue
				var up := j == 0 or src.get_pixel(i, j - 1).a < 0.5
				var lf := i == 0 or src.get_pixel(i - 1, j).a < 0.5
				var dn := j == h - 1 or src.get_pixel(i, j + 1).a < 0.5
				var rt := i == w - 1 or src.get_pixel(i + 1, j).a < 0.5
				if up or lf:
					c = c.lightened(amount)
				elif dn or rt:
					c = c.darkened(amount * 1.2)
				img.set_pixel(i, j, c)
	func grain(amount: float, seed: int) -> void:
		for j in h:
			for i in w:
				var c := img.get_pixel(i, j)
				if c.a < 0.5:
					continue
				var n := fmod(sin(float(i * 127 + j * 311 + seed * 17) * 12.9898) * 43758.5453, 1.0)
				if absf(n) > 0.8:
					img.set_pixel(i, j, c.darkened(amount) if n > 0.0 else c.lightened(amount * 0.7))
	func outline(c: Color = Color("0a0b16")) -> void:
		var src := img.duplicate() as Image
		for j in h:
			for i in w:
				if src.get_pixel(i, j).a >= 0.5:
					continue
				var near := false
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var x := i + d.x
					var y := j + d.y
					if x >= 0 and y >= 0 and x < w and y < h and src.get_pixel(x, y).a >= 0.5:
						near = true
						break
				if near:
					img.set_pixel(i, j, c)
	func finish(seed: int = 1, bev: float = 0.22, do_outline: bool = true) -> ImageTexture:
		bevel(bev)
		grain(0.08, seed)
		if do_outline:
			outline()
		return ImageTexture.create_from_image(img)

static var _cache: Dictionary = {}

const WOOD := Color("6b4a35")
const WOOD_D := Color("4a3226")
const WOOD_L := Color("8f6a48")
const IRON := Color("5a6072")
const IRON_L := Color("8e96aa")
const BONE := Color("cfc8b0")
const GOLD := Color("e8b84a")
const FLAME := Color("ffd27a")

static func clear() -> void:
	_cache.clear()

static func get_prop(kind: String, pal: Dictionary, variant: int = 0) -> Dictionary:
	var key := "%s|%s|%d" % [kind, pal.get("id", ""), variant]
	if _cache.has(key):
		return _cache[key]
	var r := _make(kind, pal, variant)
	_cache[key] = r
	return r

static func _res(p: Painter, anchor: Vector2, seed: int = 1, bev: float = 0.22, outline: bool = true) -> Dictionary:
	return {"tex": p.finish(seed, bev, outline), "anchor": anchor, "size": Vector2(p.w, p.h)}

static func _make(kind: String, pal: Dictionary, v: int) -> Dictionary:
	var stone: Color = pal.get("stone", Color("4a5578"))
	var stone_d: Color = pal.get("stone_d", Color("2b3049"))
	var stone_l: Color = pal.get("stone_l", Color("8fa3cf"))
	var cloth: Color = pal.get("cloth", Color("a8324a"))
	var cloth_d: Color = cloth.darkened(0.35)
	var leaf: Color = pal.get("leaf", Color("3f8a5a"))
	var leaf_l: Color = pal.get("leaf_l", Color("7fd08a"))
	var glow: Color = pal.get("glow", Color("7ff6ff"))
	match kind:
		"barrel":
			var p := Painter.new(16, 20)
			p.oval(8, 10, 6.5, 9, WOOD)
			p.rect(2, 3, 12, 14, WOOD)
			for x in [5, 8, 11]:
				p.line(x, 2, x, 17, WOOD_D)
			p.rect(1, 5, 14, 2, IRON)
			p.rect(1, 13, 14, 2, IRON)
			p.rect(3, 1, 10, 1, WOOD_L)
			return _res(p, Vector2(8, 19), v)
		"crate":
			var p := Painter.new(18, 16)
			p.rect(1, 1, 16, 14, WOOD)
			p.rect(1, 1, 16, 2, WOOD_L)
			p.rect(1, 13, 16, 2, WOOD_D)
			p.rect(1, 1, 2, 14, WOOD_L)
			p.rect(15, 1, 2, 14, WOOD_D)
			p.line(3, 12, 14, 3, WOOD_D)
			p.line(3, 11, 13, 3, WOOD_L)
			p.px(2, 2, IRON_L); p.px(15, 2, IRON_L); p.px(2, 13, IRON_L); p.px(15, 13, IRON_L)
			return _res(p, Vector2(9, 15), v, 0.1)
		"urn":
			var p := Painter.new(12, 15)
			var clay := Color("9a6a4a") if v % 2 == 0 else stone
			p.oval(6, 9, 5, 5, clay)
			p.rect(4, 2, 4, 4, clay)
			p.rect(3, 1, 6, 2, clay.lightened(0.15))
			p.rect(2, 8, 8, 1, clay.darkened(0.3))
			p.px(4, 6, clay.lightened(0.4)); p.px(4, 7, clay.lightened(0.4))
			return _res(p, Vector2(6, 14), v)
		"rubble":
			var p := Painter.new(16, 7)
			var rng := RandomNumberGenerator.new()
			rng.seed = v * 77 + 5
			for i in 5:
				var cx := rng.randf_range(2, 14)
				var r := rng.randf_range(1.2, 2.6)
				p.oval(cx, 6.0 - r, r, r, [stone, stone_d, stone.lightened(0.1)][i % 3])
			return _res(p, Vector2(8, 6), v)
		"bones":
			var p := Painter.new(16, 8)
			p.oval(5, 4.5, 3, 2.8, BONE)
			p.rect(4, 6, 3, 1, BONE.darkened(0.15))
			p.px(4, 4, Color("1a1420")); p.px(6, 4, Color("1a1420"))
			p.line(9, 6, 14, 4, BONE)
			p.line(8, 4, 13, 7, BONE.darkened(0.12))
			p.px(14, 3, BONE); p.px(15, 4, BONE)
			if v % 2 == 1:
				p.line(10, 7, 15, 7, BONE.darkened(0.2))
			return _res(p, Vector2(8, 7), v, 0.12)
		"candles":
			var p := Painter.new(12, 12)
			var wax := Color("e6dcc0")
			p.rect(2, 6, 2, 5, wax); p.rect(5, 3, 2, 8, wax); p.rect(8, 7, 2, 4, wax)
			p.rect(1, 11, 10, 1, WOOD_D)
			p.bevel(0.15)
			p.outline()
			for c: Vector2i in [Vector2i(2, 4), Vector2i(5, 1), Vector2i(8, 5)]:
				p.px(c.x, c.y, FLAME)
				p.px(c.x + 1, c.y, FLAME)
				p.px(c.x, c.y - 1, Color("fff2c0"))
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(6, 11), "size": Vector2(12, 12), "light": Vector2(6, 3)}
		"grave":
			var p := Painter.new(14, 18)
			p.rect(2, 5, 10, 13, stone)
			p.oval(7, 6, 5, 5, stone)
			p.rect(6, 6, 2, 7, stone_d); p.rect(4, 8, 6, 2, stone_d)
			p.rect(1, 16, 12, 2, stone_d)
			return _res(p, Vector2(7, 17), v)
		"banner":
			var ln := 26 + (v % 3) * 8
			var p := Painter.new(14, ln + 4)
			p.rect(0, 0, 14, 2, WOOD)
			p.rect(2, 2, 10, ln - 6, cloth)
			p.rect(2, 2, 2, ln - 6, cloth.lightened(0.12))
			p.rect(10, 2, 2, ln - 6, cloth_d)
			# torn hem
			for x in range(2, 12):
				var cut := (x * 7 + v * 3) % 5
				p.rect(x, ln - 4, 1, 3 + cut - (2 if x % 4 == 0 else 0), cloth if x < 10 else cloth_d)
			# emblem: a bell-shaped sigil
			var em: Color = pal.get("emblem", GOLD)
			var cy := 4 + (ln - 10) / 2
			p.poly(PackedVector2Array([Vector2(7, cy - 4), Vector2(10, cy + 2), Vector2(4, cy + 2)]), em)
			p.rect(6, cy + 3, 2, 1, em)
			return _res(p, Vector2(7, 0), v, 0.1)
		"chain":
			var ln := 14 + (v % 5) * 9
			var end := (v / 5) % 3
			var p := Painter.new(13, ln + 14)
			for y in range(0, ln, 3):
				p.rect(6, y, 1, 2, IRON_L)
				p.rect(5 if (y / 3) % 2 == 0 else 7, y + 1, 1, 2, IRON)
			if end == 0:
				p.line(6, ln, 6, ln + 3, IRON_L); p.line(6, ln + 3, 8, ln + 5, IRON_L); p.line(8, ln + 5, 5, ln + 7, IRON)
				return _res(p, Vector2(6, 0), v, 0.1)
			if end == 1:
				p.rect(3, ln, 7, 2, IRON)
				p.rect(3, ln + 2, 1, 8, IRON); p.rect(9, ln + 2, 1, 8, IRON); p.rect(6, ln + 2, 1, 8, IRON)
				p.rect(3, ln + 10, 7, 2, IRON)
				p.bevel(0.15); p.outline()
				p.rect(4, ln + 4, 2, 4, FLAME); p.rect(7, ln + 4, 2, 4, FLAME)
				return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(6, 0), "size": Vector2(13, ln + 14), "light": Vector2(6, ln + 6)}
			p.rect(2, ln, 9, 1, IRON_L)
			for x in [2, 4, 6, 8, 10]:
				p.line(x, ln + 1, x, ln + 11, IRON)
			p.rect(2, ln + 12, 9, 1, IRON)
			p.oval(6.5, ln + 9, 2.2, 1.6, BONE)
			return _res(p, Vector2(6, 0), v, 0.1)
		"shelf":
			var p := Painter.new(24, 14)
			p.rect(0, 11, 24, 2, WOOD)
			p.rect(2, 13, 2, 1, WOOD_D); p.rect(20, 13, 2, 1, WOOD_D)
			var cols := [Color("a8324a"), Color("3a6a9a"), Color("4a8a5a"), Color("c9a24a"), Color("7a4a9a")]
			var x := 2
			var i := v
			while x < 15:
				var bw := 2 + (i % 2)
				var bh := 6 + (i * 3) % 4
				p.rect(x, 11 - bh, bw, bh, cols[i % cols.size()])
				p.px(x, 11 - bh + 2, GOLD)
				x += bw + (1 if i % 3 == 0 else 0)
				i += 1
			p.oval(19.5, 8, 2.2, 2.6, Color("5ad0b0"))
			p.rect(19, 3, 1, 3, Color("9adfd0"))
			return _res(p, Vector2(12, 13), v, 0.12)
		"window":
			var p := Painter.new(22, 36)
			p.rect(1, 9, 20, 27, stone)
			p.oval(11, 10, 10, 10, stone)
			var sky: Color = pal.get("sky", Color("4b4f86"))
			p.bevel(0.2); p.outline()
			for y in range(4, 33):
				for xx in range(4, 18):
					var u := (xx + 0.5 - 11.0) / 7.0
					var vv := (y + 0.5 - 11.0) / 7.0
					if y >= 11 or u * u + vv * vv <= 1.0:
						p.px(xx, y, sky.lerp(sky.lightened(0.35), float(y) / 36.0))
			p.rect(10, 4, 2, 29, stone_d)
			p.rect(4, 17, 14, 1, stone_d); p.rect(4, 25, 14, 1, stone_d)
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(11, 18), "size": Vector2(22, 36), "light": Vector2(11, 18), "unlit": true}
		"statue":
			var p := Painter.new(20, 40)
			p.rect(2, 34, 16, 6, stone_d)
			p.rect(4, 31, 12, 3, stone)
			p.poly(PackedVector2Array([Vector2(10, 5), Vector2(16, 31), Vector2(4, 31)]), stone)
			p.oval(10, 7, 4, 4.5, stone)
			p.poly(PackedVector2Array([Vector2(7, 3), Vector2(10, 0), Vector2(13, 3)]), stone)
			p.oval(10.5, 8, 2, 2.6, stone_d.darkened(0.3))
			p.line(10, 14, 10, 30, stone_d)
			if v % 2 == 0:
				p.rect(9, 16, 2, 9, stone_l)
			return _res(p, Vector2(10, 39), v)
		"shackle":
			var p := Painter.new(8, 12)
			p.rect(3, 0, 2, 2, IRON)
			p.line(4, 2, 4, 6, IRON_L)
			p.oval(4, 9, 2.6, 2.6, IRON)
			p.oval(4, 9, 1.2, 1.2, Color(0, 0, 0, 0))
			return _res(p, Vector2(4, 0), v, 0.12)
		"pipe":
			var ln := 30 + (v % 3) * 14
			var p := Painter.new(ln, 12)
			var cu := Color("9a5a3a")
			p.rect(0, 3, ln, 6, cu)
			p.rect(0, 3, ln, 1, cu.lightened(0.3))
			p.rect(0, 8, ln, 1, cu.darkened(0.3))
			for x in [4, ln - 7, ln / 2]:
				p.rect(x, 1, 3, 10, IRON)
			if v % 2 == 0:
				p.oval(ln * 0.3, 6, 3.5, 3.5, Color("b8323a"))
				p.oval(ln * 0.3, 6, 1.2, 1.2, IRON_L)
			return _res(p, Vector2(ln / 2, 6), v, 0.12)
		"grate":
			var p := Painter.new(22, 16)
			p.rect(0, 0, 22, 16, IRON)
			p.bevel(0.2); p.outline()
			for y in range(2, 14):
				for x in range(2, 20):
					if x % 4 != 1:
						var heat := 1.0 - float(y) / 16.0
						p.px(x, y, Color(1.0, 0.35 + 0.4 * heat, 0.1 + 0.2 * heat))
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(11, 8), "size": Vector2(22, 16), "light": Vector2(11, 8), "unlit": true}
		"mushroom":
			var p := Painter.new(14, 12)
			var cap := glow.darkened(0.15)
			p.rect(4, 6, 2, 6, BONE); p.rect(10, 8, 1, 4, BONE)
			p.oval(5, 5, 4.5, 3, cap); p.oval(10.5, 8, 2.5, 1.8, cap)
			p.bevel(0.25); p.outline()
			p.px(3, 4, Color.WHITE); p.px(6, 3, Color.WHITE); p.px(10, 7, Color.WHITE)
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(7, 11), "size": Vector2(14, 12), "light": Vector2(6, 5), "unlit": true, "small_light": true}
		"fern":
			var p := Painter.new(16, 11)
			var rng := RandomNumberGenerator.new()
			rng.seed = v * 31 + 7
			for i in 7:
				var bx := 8 + rng.randi_range(-2, 2)
				var tx := bx + rng.randi_range(-7, 7)
				var ty := rng.randi_range(0, 6)
				p.line(bx, 10, (bx + tx) / 2, ty + 2, leaf if i % 2 == 0 else leaf.darkened(0.2))
				p.line((bx + tx) / 2, ty + 2, tx, ty + 3, leaf_l if i % 3 == 0 else leaf)
			return _res(p, Vector2(8, 10), v, 0.0, false)
		"vine":
			var ln := 12 + (v % 4) * 8
			var p := Painter.new(9, ln)
			var x := 4
			for y in ln:
				if (y * 13 + v * 7) % 5 == 0:
					x = clampi(x + ((y + v) % 3) - 1, 2, 6)
				p.px(x, y, leaf.darkened(0.15))
				if (y + v) % 4 == 0:
					p.px(x - 1, y, leaf_l); p.px(x - 2, y + 1, leaf)
				if (y + v) % 5 == 2:
					p.px(x + 1, y, leaf); p.px(x + 2, y + 1, leaf_l)
			return _res(p, Vector2(4, 0), v, 0.0, false)
		"web":
			var p := Painter.new(16, 16)
			var wc := Color(0.8, 0.85, 0.95, 0.5)
			for i in 4:
				p.line(0, 0, 15 - i * 4, i * 5, wc)
			for r in [5, 9, 13]:
				for i in 3:
					p.line(int(r * cos(i * 0.5)), int(r * sin(i * 0.5)), int(r * cos((i + 1) * 0.5)), int(r * sin((i + 1) * 0.5)), wc)
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(0, 0), "size": Vector2(16, 16)}
		"sconce":
			var p := Painter.new(10, 14)
			p.rect(4, 6, 2, 8, IRON)
			p.rect(2, 4, 6, 3, IRON)
			p.rect(1, 3, 8, 1, IRON_L)
			p.rect(4, 12, 4, 2, IRON)
			return _res(p, Vector2(5, 3), v, 0.15)
		"brazier":
			var p := Painter.new(16, 20)
			p.poly(PackedVector2Array([Vector2(1, 3), Vector2(15, 3), Vector2(12, 9), Vector2(4, 9)]), IRON)
			p.rect(7, 9, 2, 8, IRON)
			p.poly(PackedVector2Array([Vector2(8, 15), Vector2(14, 20), Vector2(2, 20)]), IRON)
			p.rect(1, 2, 14, 1, IRON_L)
			return _res(p, Vector2(8, 19), v, 0.15)
		"chest", "chest_open", "chest_cursed", "chest_paid":
			var p := Painter.new(24, 18)
			var body := WOOD if kind != "chest_cursed" else Color("4a2a5a")
			var band := GOLD if kind != "chest_cursed" else Color("c85aff")
			if kind == "chest_paid":
				body = Color("3a5a7a")
			if kind == "chest_open":
				p.rect(2, 9, 20, 8, body)
				p.rect(2, 9, 20, 2, Color("1a1420"))
				p.poly(PackedVector2Array([Vector2(2, 9), Vector2(4, 1), Vector2(20, 1), Vector2(22, 9)]), body.darkened(0.2))
				p.rect(4, 2, 16, 1, band)
			else:
				p.rect(2, 8, 20, 9, body)
				p.oval(12, 8, 10, 6, body)
				p.rect(2, 8, 20, 1, body.darkened(0.4))
			p.rect(5, 2 if kind != "chest_open" else 9, 2, 15 if kind != "chest_open" else 8, band)
			p.rect(17, 2 if kind != "chest_open" else 9, 2, 15 if kind != "chest_open" else 8, band)
			if kind != "chest_open":
				p.rect(10, 7, 4, 4, band)
				p.px(11, 9, Color("1a1420")); p.px(12, 9, Color("1a1420"))
			p.rect(2, 16, 20, 1, body.darkened(0.35))
			return _res(p, Vector2(12, 17), v, 0.18)
		"gate":
			var p := Painter.new(52, 66)
			p.rect(2, 20, 48, 46, stone)
			p.oval(26, 24, 24, 22, stone)
			p.bevel(0.2)
			p.grain(0.08, 3)
			p.outline()
			for y in range(8, 66):
				for x in range(9, 43):
					var u := (x + 0.5 - 26.0) / 17.0
					var vv := (y + 0.5 - 26.0) / 17.0
					if y >= 26 or u * u + vv * vv <= 1.0:
						var edge := x < 11 or x > 40
						p.px(x, y, Color("06070f") if not edge else stone_d.darkened(0.4))
			# keystone and studs
			p.rect(23, 1, 6, 8, stone_l)
			for y in [30, 44, 58]:
				p.px(5, y, stone_l); p.px(46, y, stone_l)
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(26, 65), "size": Vector2(52, 66)}
		"door_bars":
			var p := Painter.new(34, 58)
			for x in range(1, 34, 5):
				p.rect(x, 0, 2, 58, IRON)
			p.rect(0, 12, 34, 2, IRON_L); p.rect(0, 40, 34, 2, IRON_L)
			return _res(p, Vector2(17, 57), v, 0.15)
		"obelisk":
			var p := Painter.new(22, 40)
			p.poly(PackedVector2Array([Vector2(11, 0), Vector2(17, 8), Vector2(18, 34), Vector2(4, 34), Vector2(5, 8)]), stone)
			p.rect(1, 34, 20, 6, stone_d)
			p.rect(3, 33, 16, 2, stone_l)
			p.bevel(0.22); p.grain(0.08, 2); p.outline()
			for c: Vector2i in [Vector2i(11, 10), Vector2i(10, 12), Vector2i(12, 12), Vector2i(11, 14), Vector2i(11, 15), Vector2i(9, 18), Vector2i(13, 18), Vector2i(11, 18), Vector2i(10, 21), Vector2i(12, 21), Vector2i(11, 24), Vector2i(11, 25), Vector2i(11, 26)]:
				p.px(c.x, c.y, glow)
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(11, 39), "size": Vector2(22, 40), "light": Vector2(11, 18)}
		"fountain":
			var p := Painter.new(36, 26)
			p.poly(PackedVector2Array([Vector2(2, 12), Vector2(34, 12), Vector2(30, 22), Vector2(6, 22)]), stone)
			p.rect(8, 22, 20, 4, stone_d)
			p.rect(1, 10, 34, 3, stone_l)
			p.rect(16, 2, 4, 9, stone)
			p.oval(18, 3, 4, 2.5, stone_l)
			p.bevel(0.2); p.grain(0.08, 4); p.outline()
			p.rect(4, 11, 28, 1, glow)
			p.rect(6, 12, 24, 1, glow.darkened(0.25))
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(18, 25), "size": Vector2(36, 26), "light": Vector2(18, 8)}
		"stall":
			var p := Painter.new(52, 44)
			p.rect(4, 8, 2, 36, WOOD); p.rect(46, 8, 2, 36, WOOD)
			p.rect(2, 28, 48, 4, WOOD_L)
			p.rect(4, 32, 44, 12, WOOD_D)
			for x in range(0, 52, 8):
				p.poly(PackedVector2Array([Vector2(x, 2), Vector2(x + 8, 2), Vector2(x + 8, 9), Vector2(x + 4, 12), Vector2(x, 9)]), cloth if (x / 8) % 2 == 0 else BONE)
			p.rect(0, 0, 52, 3, cloth_d)
			p.oval(14, 25, 3, 3.5, Color("5ad0b0")); p.rect(13, 20, 2, 3, Color("9adfd0"))
			p.rect(30, 22, 8, 6, Color("a8324a")); p.rect(31, 23, 6, 1, GOLD)
			return _res(p, Vector2(26, 43), v, 0.14)
		"lock_seal":
			var p := Painter.new(26, 26)
			p.oval(13, 13, 12, 12, stone_d)
			p.oval(13, 13, 9, 9, stone)
			p.bevel(0.2); p.outline()
			var g: Color = pal.get("seal", glow)
			for i in 8:
				var a := i * TAU / 8.0
				p.px(int(13 + cos(a) * 6.5), int(13 + sin(a) * 6.5), g)
			p.rect(12, 9, 2, 8, g); p.rect(9, 12, 8, 2, g)
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(13, 13), "size": Vector2(26, 26), "light": Vector2(13, 13)}
		"spikes":
			var p := Painter.new(24, 12)
			for i in 4:
				var x := i * 6
				p.poly(PackedVector2Array([Vector2(x + 3, 0 + (i % 2) * 2), Vector2(x + 6, 12), Vector2(x, 12)]), IRON_L)
				p.line(x + 3, 1 + (i % 2) * 2, x + 4, 11, IRON)
			return _res(p, Vector2(0, 11), v, 0.1)
		"pillar":
			var hgt := maxi(24, v)
			var p := Painter.new(20, hgt)
			p.rect(4, 0, 12, hgt, stone_d.lerp(stone, 0.5))
			p.rect(4, 0, 2, hgt, stone)
			p.rect(13, 0, 3, hgt, stone_d)
			for x in [8, 11]:
				p.line(x, 6, x, hgt - 7, stone_d)
			p.rect(1, 0, 18, 4, stone); p.rect(2, 4, 16, 2, stone_d)
			p.rect(1, hgt - 4, 18, 4, stone); p.rect(2, hgt - 6, 16, 2, stone_d)
			p.grain(0.08, hgt)
			return {"tex": ImageTexture.create_from_image(p.img), "anchor": Vector2(10, hgt), "size": Vector2(20, hgt)}
		"bell":
			var p := Painter.new(60, 64)
			var br := Color("b8964a")
			p.rect(26, 0, 8, 8, IRON)
			p.poly(PackedVector2Array([Vector2(20, 8), Vector2(40, 8), Vector2(48, 40), Vector2(56, 54), Vector2(4, 54), Vector2(12, 40)]), br)
			p.rect(2, 52, 56, 5, br.lightened(0.15))
			p.oval(30, 59, 5, 5, IRON)
			p.rect(14, 30, 32, 2, br.darkened(0.3)); p.rect(10, 44, 40, 2, br.darkened(0.3))
			return _res(p, Vector2(30, 0), v, 0.2)
	var q := Painter.new(8, 8)
	q.rect(1, 1, 6, 6, Color.MAGENTA)
	return _res(q, Vector2(4, 7))
