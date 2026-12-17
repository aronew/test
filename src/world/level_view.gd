class_name LevelView extends Node2D
## Draws a level: builds the per-cell data texture, chunked terrain and back-wall quads (chunks keep the number of
## lights per canvas item low), shadow occluders traced from the collision outline, and the parallax backdrop.

const CHUNK := 16

var level: Level
var biome: Dictionary
var biome_id := ""
var data_img: Image
var data_tex: ImageTexture
var terrain_mat: ShaderMaterial
var wall_mat: ShaderMaterial
var sky_mat: ShaderMaterial
var chunks_front: Node2D
var chunks_back: Node2D
var occluders: Node2D
var lights: Node2D
var props: Node2D
var modulate_node: CanvasModulate
var sky_layer: CanvasLayer
var sky_rect: ColorRect
var bg_wall := PackedByteArray()     # 1 where a back wall exists (cells)
var dist := PackedByteArray()
var _version := -1
var light_tex: Texture2D
var prop_pal: Dictionary = {}
var mist_mat: ShaderMaterial
var front: Node2D
var ambient: Node2D
var add_mat: CanvasItemMaterial
var _cam_tl := Vector2.ZERO
var _time := 0.0

func _init() -> void:
	chunks_back = Node2D.new(); chunks_back.z_index = -50; add_child(chunks_back)
	props = Node2D.new(); props.z_index = -40; add_child(props)
	chunks_front = Node2D.new(); chunks_front.z_index = 10; add_child(chunks_front)
	occluders = Node2D.new(); add_child(occluders)
	lights = Node2D.new(); add_child(lights)
	modulate_node = CanvasModulate.new(); add_child(modulate_node)
	terrain_mat = ShaderMaterial.new(); terrain_mat.shader = load("res://shaders/terrain.gdshader")
	wall_mat = ShaderMaterial.new(); wall_mat.shader = load("res://shaders/backwall.gdshader")
	sky_layer = CanvasLayer.new(); sky_layer.layer = -10; add_child(sky_layer)
	sky_rect = ColorRect.new(); sky_rect.size = Vector2(K.VIEW_W + 2, K.VIEW_H + 2)
	sky_mat = ShaderMaterial.new(); sky_mat.shader = load("res://shaders/backdrop.gdshader")
	sky_rect.material = sky_mat
	sky_layer.add_child(sky_rect)
	light_tex = make_light_texture()
	front = Node2D.new(); front.z_index = 12; add_child(front)
	ambient = Node2D.new(); ambient.z_index = 14; add_child(ambient)
	add_mat = CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	add_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	ambient.material = add_mat
	ambient.draw.connect(_draw_ambient)
	mist_mat = ShaderMaterial.new(); mist_mat.shader = load("res://shaders/mist.gdshader")

static var _soft: Dictionary = {}

## Shared material that takes lights at a fraction of their strength (see lit_soft.gdshader).
static func soft_mat(gain: float) -> ShaderMaterial:
	var key := int(round(gain * 100.0))
	if not _soft.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/lit_soft.gdshader")
		m.set_shader_parameter("gain", gain)
		_soft[key] = m
	return _soft[key]

static func make_light_texture() -> Texture2D:
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			a = pow(a, 1.35)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)

func build(L: Level, biome_id_: String) -> void:
	level = L
	biome_id = biome_id_
	biome = Biomes.def(biome_id_)
	var tp: Dictionary = biome["terrain"]
	prop_pal = {"id": biome_id_, "stone": tp["c_light"], "stone_d": tp["c_mid"], "stone_l": tp["c_hi"], "leaf": tp["c_moss"], "leaf_l": tp["c_moss_hi"],
		"cloth": biome.get("cloth", Color("a8324a")), "glow": biome.get("glow", Color("7ff6ff")), "sky": biome["sky"]["sky_low"], "emblem": biome.get("emblem", Color("e8b84a"))}
	mist_mat.set_shader_parameter("tint", biome["fog"])
	for n in [chunks_back, chunks_front, occluders, lights, props, front]:
		for c in n.get_children():
			c.queue_free()
	modulate_node.color = biome["ambient"]
	_build_data()
	for k in biome["terrain"]:
		terrain_mat.set_shader_parameter(k, biome["terrain"][k])
	for k in biome["wall"]:
		wall_mat.set_shader_parameter(k, biome["wall"][k])
	for k in biome["sky"]:
		sky_mat.set_shader_parameter(k, biome["sky"][k])
	var sd := float(L.seed % 977) * 0.37 + 1.0
	for m in [terrain_mat, wall_mat]:
		m.set_shader_parameter("data", data_tex)
		m.set_shader_parameter("grid", Vector2(L.w, L.h))
		m.set_shader_parameter("seed", sd)
	sky_mat.set_shader_parameter("seed", sd)
	_build_chunks()
	_build_occluders()

# ------------------------------------------------------------------ data texture
func _solid_i(i: int) -> bool:
	var c := level.cells[i]
	return c == Level.SOLID or c == Level.BREAK

func _build_data() -> void:
	var w := level.w
	var h := level.h
	var n := w * h
	# distance (chamfer, in 1/16 cells) to the nearest cell of the other kind
	var dist16 := PackedInt32Array()
	dist16.resize(n)
	var sol := PackedByteArray()
	sol.resize(n)
	for i in n:
		sol[i] = 1 if _solid_i(i) else 0
	var big := 16 * 16
	for i in n:
		dist16[i] = big
	for y in h:
		for x in w:
			var i := y * w + x
			var s := sol[i]
			var best := big
			if x > 0:
				best = mini(best, 8 if sol[i - 1] != s else dist16[i - 1] + 16)
			if y > 0:
				best = mini(best, 8 if sol[i - w] != s else dist16[i - w] + 16)
				if x > 0:
					best = mini(best, 11 if sol[i - w - 1] != s else dist16[i - w - 1] + 23)
				if x < w - 1:
					best = mini(best, 11 if sol[i - w + 1] != s else dist16[i - w + 1] + 23)
			dist16[i] = best
	for y in range(h - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			var s := sol[i]
			var best := dist16[i]
			if x < w - 1:
				best = mini(best, 8 if sol[i + 1] != s else dist16[i + 1] + 16)
			if y < h - 1:
				best = mini(best, 8 if sol[i + w] != s else dist16[i + w] + 16)
				if x < w - 1:
					best = mini(best, 11 if sol[i + w + 1] != s else dist16[i + w + 1] + 23)
				if x > 0:
					best = mini(best, 11 if sol[i + w - 1] != s else dist16[i + w - 1] + 23)
			dist16[i] = best
	var noise := FastNoiseLite.new()
	noise.seed = level.seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 3
	noise.frequency = 0.03
	var mossn := FastNoiseLite.new()
	mossn.seed = level.seed + 77
	mossn.frequency = 0.05
	var hole: float = float(biome["wall"]["hole"])
	var bytes := PackedByteArray()
	bytes.resize(n * 4)
	bg_wall.resize(n)
	dist.resize(n)
	for y in h:
		for x in w:
			var i := y * w + x
			var nv := clampf(noise.get_noise_2d(x, y * 1.25) * 0.5 + 0.5, 0.0, 1.0)
			# keep the wall solid around special rooms so their furniture has something to hang on
			var ri := level.room_at[i]
			if ri >= 0:
				var rt: String = level.rooms[ri]["type"]
				if rt != "Combat" and rt != "Corridor" and rt != "Trap" and rt != "Entrance":
					nv *= 0.6
			bytes[i * 4] = level.cells[i]
			bytes[i * 4 + 1] = mini(255, dist16[i])
			bytes[i * 4 + 2] = int(nv * 255.0)
			bytes[i * 4 + 3] = int(clampf(mossn.get_noise_2d(x, y) * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			bg_wall[i] = 1 if (nv < hole and sol[i] == 0) else 0
			dist[i] = mini(255, dist16[i])
	data_img = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)
	data_tex = ImageTexture.create_from_image(data_img)
	_version = level.version

func refresh() -> void:
	if level == null or level.version == _version:
		return
	_build_data()
	for m in [terrain_mat, wall_mat]:
		m.set_shader_parameter("data", data_tex)
	for c in occluders.get_children():
		c.queue_free()
	_build_occluders()

func has_back_wall(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= level.w or y >= level.h:
		return false
	return bg_wall[y * level.w + x] == 1

# ------------------------------------------------------------------ chunks
func _build_chunks() -> void:
	var w := level.w
	var h := level.h
	for cy in range(0, h, CHUNK):
		for cx in range(0, w, CHUNK):
			var any_open := false
			for y in range(cy, mini(h, cy + CHUNK)):
				for x in range(cx, mini(w, cx + CHUNK)):
					if level.cells[y * w + x] != Level.SOLID:
						any_open = true
						break
				if any_open:
					break
			var a := Vector2(cx, cy) * K.CELL
			var b := Vector2(mini(w, cx + CHUNK), mini(h, cy + CHUNK)) * K.CELL
			var poly := PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])
			var f := Polygon2D.new()
			f.polygon = poly
			f.material = terrain_mat
			chunks_front.add_child(f)
			if any_open:
				var g := Polygon2D.new()
				g.polygon = poly
				g.material = wall_mat
				chunks_back.add_child(g)

# ------------------------------------------------------------------ shadow occluders
func _occ(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= level.w or y >= level.h:
		return true
	var c := level.cells[y * level.w + x]
	return c == Level.SOLID or c == Level.BREAK or c == Level.INVIS or c == Level.DOOR

func _build_occluders() -> void:
	var w := level.w
	var h := level.h
	var vw := w + 1
	var nxt := {}
	for y in h:
		for x in w:
			if not _occ(x, y):
				continue
			if not _occ(x, y - 1):
				_edge(nxt, y * vw + x, y * vw + x + 1)
			if not _occ(x + 1, y):
				_edge(nxt, y * vw + x + 1, (y + 1) * vw + x + 1)
			if not _occ(x, y + 1):
				_edge(nxt, (y + 1) * vw + x + 1, (y + 1) * vw + x)
			if not _occ(x - 1, y):
				_edge(nxt, (y + 1) * vw + x, y * vw + x)
	while not nxt.is_empty():
		var start: int = nxt.keys()[0]
		var cur := start
		var pts := PackedVector2Array()
		var guard := 0
		while guard < 200000:
			guard += 1
			var outs: Array = nxt[cur]
			var to: int = outs.pop_back()
			if outs.is_empty():
				nxt.erase(cur)
			var pt := Vector2(cur % vw, cur / vw) * K.CELL
			var m := pts.size()
			if m >= 2 and is_zero_approx((pts[m - 1] - pts[m - 2]).cross(pt - pts[m - 1])):
				pts[m - 1] = pt
			else:
				pts.append(pt)
			cur = to
			if cur == start or not nxt.has(cur):
				break
		if pts.size() >= 3:
			var oc := LightOccluder2D.new()
			var op := OccluderPolygon2D.new()
			op.closed = true
			op.polygon = pts
			op.cull_mode = OccluderPolygon2D.CULL_CLOCKWISE
			oc.occluder = op
			occluders.add_child(oc)

func _edge(nxt: Dictionary, a: int, b: int) -> void:
	if nxt.has(a):
		nxt[a].append(b)
	else:
		nxt[a] = [b]

# ------------------------------------------------------------------ lights
func add_light(px: Vector2, radius: float, energy: float, col: Color, shadows: bool = true, flicker: bool = false) -> PointLight2D:
	var l := PointLight2D.new()
	l.texture = light_tex
	l.position = px
	l.texture_scale = radius * 2.0 / 128.0
	l.energy = energy
	l.color = col
	l.shadow_enabled = shadows and not OS.get_cmdline_user_args().has("--noshadow")
	l.shadow_filter = PointLight2D.SHADOW_FILTER_PCF5
	l.shadow_filter_smooth = 2.0
	l.height = 90.0
	l.blend_mode = Light2D.BLEND_MODE_ADD
	l.range_item_cull_mask = 3        # layer 2 is the hero, who is lit by everything except the hero's own glow
	l.set_meta("base", energy)
	l.set_meta("flicker", flicker)
	l.set_meta("phase", lights.get_child_count() * 1.0)
	lights.add_child(l)
	return l

func _process(_d: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for l in lights.get_children():
		if l.get_meta("flicker", false):
			var ph: float = l.get_meta("phase")
			var b: float = l.get_meta("base")
			l.energy = b * (0.86 + 0.09 * sin(t * 9.0 + ph) + 0.06 * sin(t * 23.0 + ph * 2.3) + 0.04 * sin(t * 41.0 + ph * 5.1))

func set_camera(cam_tl: Vector2, time: float) -> void:
	sky_mat.set_shader_parameter("cam", cam_tl)
	sky_mat.set_shader_parameter("time", time)
	_cam_tl = cam_tl
	_time = time
	ambient.queue_redraw()

## Drifting motes in the air: dust in the ramparts, spores in the cisterns, embers in the foundry.
func _draw_ambient() -> void:
	if biome.is_empty():
		return
	var col: Color = biome.get("dust", Color(1, 1, 1, 0.5))
	var rise := float(biome.get("dust_rise", 3.0))
	var w := K.VIEW_W + 40.0
	var h := K.VIEW_H + 40.0
	for i in 64:
		var h1 := fposmod(sin(i * 12.9898) * 43758.5453, 1.0)
		var h2 := fposmod(sin(i * 78.233) * 12543.123, 1.0)
		var h3 := fposmod(sin(i * 39.425) * 9631.77, 1.0)
		var depth := 0.55 + h3 * 0.6
		var x := h1 * w + sin(_time * (0.25 + h2 * 0.5) + i) * 9.0 + _time * 2.5 * (h3 - 0.5)
		var y := h2 * h - _time * rise * (0.4 + h1)
		var sx := fposmod(x - _cam_tl.x * depth, w) - 20.0
		var sy := fposmod(y - _cam_tl.y * depth, h) - 20.0
		var tw := 0.45 + 0.55 * sin(_time * (0.8 + h3 * 1.8) + i * 1.7)
		var a := col.a * maxf(0.0, tw) * (0.35 + 0.65 * depth)
		var size := 1.0 if h3 < 0.8 else 2.0
		ambient.draw_rect(Rect2((_cam_tl + Vector2(sx, sy)).floor(), Vector2(size, size)), Color(col.r, col.g, col.b, a))

# ------------------------------------------------------------------ props
## A static decoration sprite. z < 0 sits behind the actors, z > 10 in front of the terrain.
func add_prop(kind: String, variant: int, px: Vector2, z: int = -6, flip: bool = false, dim: float = 1.0) -> Sprite2D:
	var pr := Props.get_prop(kind, prop_pal, variant)
	var sp := Sprite2D.new()
	sp.texture = pr["tex"]
	sp.centered = false
	var an: Vector2 = pr["anchor"]
	sp.offset = -an
	sp.position = px.round()
	sp.flip_h = flip
	if flip:
		sp.offset.x = -(float(pr["size"].x) - an.x)
	sp.modulate = Color(dim, dim, dim)
	if pr.get("unlit", false):
		var m := CanvasItemMaterial.new()
		m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		sp.material = m
	else:
		sp.material = soft_mat(0.5)
	if z > 10:
		sp.z_index = 0
		front.add_child(sp)
	else:
		sp.z_index = z + 40
		props.add_child(sp)
	if pr.has("light"):
		var small: bool = pr.get("small_light", false) or kind == "candles"
		var lp: Vector2 = px - an + (pr["light"] as Vector2)
		var col: Color = biome["light"]
		if kind == "window":
			col = (biome["sky"]["sky_low"] as Color).lightened(0.35)
			var shaft := Polygon2D.new()
			var lean := -1.0 if (int(px.x / K.CELL) % 2 == 0) else 1.0
			shaft.polygon = PackedVector2Array([Vector2(-7, -12), Vector2(7, -12), Vector2(7 + 62 * lean + 16, 96), Vector2(-7 + 62 * lean - 16, 96)])
			var ca := Color(col.r, col.g, col.b, 0.20)
			var cb := Color(col.r, col.g, col.b, 0.0)
			shaft.vertex_colors = PackedColorArray([ca, ca, cb, cb])
			shaft.material = add_mat
			shaft.position = lp.round()
			shaft.z_index = sp.z_index + 1
			props.add_child(shaft)
		elif kind == "mushroom":
			col = prop_pal["glow"]
		add_light(lp, 46.0 if small else 80.0, 0.6 if small else 0.75, col, false, kind == "candles")
	return sp

func add_mist(px: Vector2, width: float) -> void:
	var g := Polygon2D.new()
	var hgt := 30.0
	g.polygon = PackedVector2Array([Vector2(0, -hgt), Vector2(width, -hgt), Vector2(width, 2), Vector2(0, 2)])
	g.uv = PackedVector2Array([Vector2(0, 0), Vector2(width / hgt, 0), Vector2(width / hgt, 1), Vector2(0, 1)])
	g.position = px
	g.material = mist_mat
	front.add_child(g)
