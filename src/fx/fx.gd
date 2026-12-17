class_name Fx extends Node2D
## Particles, slash trails, damage numbers and other short-lived effects, drawn straight into the low-res world.
## Two draw layers: `self` (normal blend) and `glow` (additive), both unlit.

const SPARK := 0   # streak along its velocity
const DOT := 1     # square
const PUFF := 2    # soft disc that grows and fades
const CHIP := 3    # square with gravity that bounces on the grid
const RING := 4    # expanding ring
const EMBER := 5   # tiny additive dot that drifts up

class Pt:
	var k := 0
	var x := 0.0
	var y := 0.0
	var vx := 0.0
	var vy := 0.0
	var life := 0.0
	var max := 1.0
	var size := 1.0
	var grow := 0.0
	var grav := 0.0
	var drag := 1.0
	var col := Color.WHITE
	var add := false

class Arc:
	var pos := Vector2.ZERO       # pivot in px (world)
	var follow: Node2D = null
	var off := Vector2.ZERO
	var a0 := 0.0
	var a1 := 0.0
	var r0 := 8.0
	var r1 := 20.0
	var t := 0
	var len := 8
	var col := Color.WHITE
	var flip := 1.0
	var ys := 1.0                 # vertical squash of the crescent
	var thrust := false

class Num:
	var x := 0.0
	var y := 0.0
	var vy := -0.7
	var vx := 0.0
	var t := 0
	var txt := ""
	var col := Color.WHITE
	var big := false

class Mark:
	var who: Node2D
	var t := 0
	var len := 20
	var kind := 0

var world: World
var pts: Array = []
var arcs: Array = []
var nums: Array = []
var marks: Array = []
var glow: Node2D
var font: ImageTexture
var flash := 0.0                 # full-screen flash strength (read by the composite)
var flash_col := Color.WHITE
var hurt_vignette := 0.0
var show_numbers := true
var _rng := RandomNumberGenerator.new()

const GLYPHS := {
	"0": ["111", "101", "101", "101", "111"], "1": ["010", "110", "010", "010", "111"], "2": ["111", "001", "111", "100", "111"],
	"3": ["111", "001", "011", "001", "111"], "4": ["101", "101", "111", "001", "001"], "5": ["111", "100", "111", "001", "111"],
	"6": ["111", "100", "111", "101", "111"], "7": ["111", "001", "010", "010", "010"], "8": ["111", "101", "111", "101", "111"],
	"9": ["111", "101", "111", "001", "111"], "!": ["010", "010", "010", "000", "010"], "+": ["000", "010", "111", "010", "000"],
}
const GLYPH_ORDER := "0123456789!+"

func _ready() -> void:
	z_index = 30
	var m := CanvasItemMaterial.new()
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = m
	glow = Node2D.new()
	var gm := CanvasItemMaterial.new()
	gm.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	gm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = gm
	glow.z_index = 1
	glow.draw.connect(_draw_glow)
	add_child(glow)
	_build_font()

func _build_font() -> void:
	# 5x7 cells per glyph: a 3x5 white glyph with a 1 px black outline baked in
	var n := GLYPH_ORDER.length()
	var img := Image.create(n * 5, 7, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for i in n:
		var g: Array = GLYPHS[GLYPH_ORDER[i]]
		for y in 5:
			for x in 3:
				if g[y][x] == "1":
					for oy in [-1, 0, 1]:
						for ox in [-1, 0, 1]:
							var px: int = i * 5 + 1 + x + ox
							var py: int = 1 + y + oy
							if img.get_pixel(px, py).a < 0.5:
								img.set_pixel(px, py, Color(0.03, 0.02, 0.06, 1))
		for y in 5:
			for x in 3:
				if g[y][x] == "1":
					img.set_pixel(i * 5 + 1 + x, 1 + y, Color.WHITE)
	font = ImageTexture.create_from_image(img)

func clear() -> void:
	pts.clear()
	arcs.clear()
	nums.clear()
	marks.clear()

# ------------------------------------------------------------------ update / draw
func tick() -> void:
	var L := world.level
	var i := pts.size() - 1
	while i >= 0:
		var q: Pt = pts[i]
		q.life -= 1.0
		if q.life <= 0.0:
			pts[i] = pts[pts.size() - 1]
			pts.pop_back()
			i -= 1
			continue
		q.vy += q.grav
		q.vx *= q.drag
		q.vy *= q.drag
		q.x += q.vx
		q.y += q.vy
		q.size += q.grow
		if q.k == CHIP and L:
			var cx := int(floor(q.x / K.CELL))
			var cy := int(floor(q.y / K.CELL))
			if L.solid_roll(cx, cy) or (q.vy > 0.0 and L.oneway(cx, cy) and q.y - q.vy <= cy * K.CELL):
				q.y -= q.vy
				q.x -= q.vx
				if L.solid_roll(int(floor((q.x + q.vx) / K.CELL)), int(floor(q.y / K.CELL))):
					q.vx = -q.vx * 0.5
				else:
					q.vy = -q.vy * 0.4
					q.vx *= 0.7
		i -= 1
	i = arcs.size() - 1
	while i >= 0:
		arcs[i].t += 1
		if arcs[i].t >= arcs[i].len:
			arcs.remove_at(i)
		i -= 1
	i = nums.size() - 1
	while i >= 0:
		var n: Num = nums[i]
		n.t += 1
		n.y += n.vy
		n.x += n.vx
		n.vy = minf(n.vy + 0.035, 0.15)
		n.vx *= 0.92
		if n.t > 46:
			nums.remove_at(i)
		i -= 1
	i = marks.size() - 1
	while i >= 0:
		marks[i].t += 1
		if marks[i].t >= marks[i].len or not is_instance_valid(marks[i].who):
			marks.remove_at(i)
		i -= 1
	flash = maxf(0.0, flash - 0.09)
	hurt_vignette = maxf(0.0, hurt_vignette - 0.02)

func _process(_d: float) -> void:
	queue_redraw()
	glow.queue_redraw()

func _draw() -> void:
	_draw_pts(false)
	for m: Mark in marks:
		_draw_mark(m)
	for n: Num in nums:
		_draw_num(n)

func _draw_glow() -> void:
	_draw_pts_on(glow, true)
	for a: Arc in arcs:
		_draw_arc(a)

func _draw_pts(add: bool) -> void:
	_draw_pts_on(self, add)

func _draw_pts_on(ci: CanvasItem, add: bool) -> void:
	for q: Pt in pts:
		if q.add != add:
			continue
		var f: float = clampf(q.life / q.max, 0.0, 1.0)
		var c: Color = q.col
		match q.k:
			SPARK:
				c.a *= minf(1.0, f * 2.0)
				var tail := Vector2(q.vx, q.vy) * q.size
				ci.draw_line(Vector2(q.x, q.y).round() + Vector2(0.5, 0.5), (Vector2(q.x, q.y) - tail).round() + Vector2(0.5, 0.5), c, 1.0)
			DOT, CHIP, EMBER:
				c.a *= minf(1.0, f * 3.0)
				var s: float = maxf(1.0, round(q.size * (0.5 + 0.5 * f)))
				ci.draw_rect(Rect2((Vector2(q.x, q.y) - Vector2(s, s) * 0.5).round(), Vector2(s, s)), c)
			PUFF:
				c.a *= f * f
				ci.draw_circle(Vector2(q.x, q.y).round(), maxf(1.0, q.size), c)
			RING:
				c.a *= f
				ci.draw_arc(Vector2(q.x, q.y).round(), q.size, 0.0, TAU, 28, c, maxf(1.0, 2.5 * f))

func _draw_arc(a: Arc) -> void:
	var f := float(a.t) / a.len
	var base := a.pos
	if a.follow and is_instance_valid(a.follow):
		base = a.follow.position + a.off
	var fade := 1.0 - f
	if a.thrust:
		var ln := a.r1 * (0.6 + 0.4 * minf(1.0, f * 3.0))
		var w := maxf(1.0, 3.0 * fade)
		var p0 := base + Vector2(a.flip * (a.r0 + (a.r1 - a.r0) * f * 0.6), 0.0)
		var p1 := base + Vector2(a.flip * ln, 0.0)
		var c := a.col
		c.a = fade
		glow.draw_primitive(PackedVector2Array([p0 + Vector2(0, -w), p1 + Vector2(a.flip * 4.0, 0), p0 + Vector2(0, w)]), PackedColorArray([Color(c.r, c.g, c.b, 0.0), c, Color(c.r, c.g, c.b, 0.0)]), PackedVector2Array())
		glow.draw_line(p0.round(), p1.round(), Color(1, 1, 1, fade), 1.0)
		return
	# crescent: the trailing edge catches up with the leading edge as it fades
	var lead := a.a1
	var trail := lerpf(a.a0, a.a1, clampf(f * 1.25, 0.0, 0.92))
	var n := 10
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	var co := PackedColorArray()
	var ci2 := PackedColorArray()
	for k in n + 1:
		var u := float(k) / n
		var ang := deg_to_rad(lerpf(trail, lead, u))
		var dirv := Vector2(cos(ang) * a.flip, sin(ang) * a.ys)
		var thick := sin(u * PI * 0.5)        # thin at the tail, full at the blade
		outer.append(base + dirv * a.r1)
		inner.append(base + dirv * lerpf(a.r1, a.r0, thick * (0.85 - 0.35 * f)))
		var c2 := a.col
		c2.a = fade * (0.25 + 0.75 * u)
		co.append(c2.lerp(Color(1, 1, 1, c2.a), 0.6 * u))
		ci2.append(Color(c2.r, c2.g, c2.b, 0.0))
	for k in n:
		# primitives, not polygons: the tail of the crescent is a sliver and must not go through triangulation
		glow.draw_primitive(PackedVector2Array([outer[k], outer[k + 1], inner[k + 1], inner[k]]), PackedColorArray([co[k], co[k + 1], ci2[k + 1], ci2[k]]), PackedVector2Array())

func _draw_num(n: Num) -> void:
	var s := n.txt
	var scale := 2.0 if n.big else 1.0
	var pop := 1.0
	if n.t < 6 and n.big:
		pop = 1.0 + (6 - n.t) * 0.12
	var w := s.length() * 4.0 * scale * pop
	var a := 1.0 if n.t < 34 else maxf(0.0, 1.0 - (n.t - 34) / 12.0)
	var x := roundf(n.x - w * 0.5)
	var y := roundf(n.y)
	var c := n.col
	c.a = a
	for i in s.length():
		var gi := GLYPH_ORDER.find(s[i])
		if gi < 0:
			continue
		draw_texture_rect_region(font, Rect2(x + i * 4.0 * scale * pop, y, 5.0 * scale * pop, 7.0 * scale * pop), Rect2(gi * 5, 0, 5, 7), c)

func _draw_mark(m: Mark) -> void:
	if not is_instance_valid(m.who):
		return
	var who := m.who
	var e: Entity = who as Entity
	var top := who.position + Vector2(0, -(e.hh if e else 1.5) * K.CELL - 9.0)
	var f := float(m.t) / m.len
	if m.kind == 0:
		# attack telegraph: a bright "!" that pops in
		var pop := 1.0 + maxf(0.0, 1.0 - m.t / 4.0) * 0.8
		var c := Color(1.0, 0.25, 0.2) if (m.t / 3) % 2 == 0 else Color(1.0, 0.85, 0.3)
		var gi := GLYPH_ORDER.find("!")
		var sz := Vector2(10.0, 14.0) * pop
		draw_texture_rect_region(font, Rect2((top - Vector2(sz.x * 0.5, sz.y)).round(), sz), Rect2(gi * 5, 0, 5, 7), c)
	else:
		var c2 := Color(1.0, 0.9, 0.4, 1.0 - f)
		draw_arc(top + Vector2(0, -4), 2.0 + f * 5.0, 0.0, TAU, 12, c2, 1.0)

# ------------------------------------------------------------------ emitters
func _p(k: int, at: Vector2, vel: Vector2, life: float, size: float, col: Color, add: bool = false, grav: float = 0.0, drag: float = 1.0, grow: float = 0.0) -> Pt:
	var q := Pt.new()
	q.k = k
	q.x = at.x
	q.y = at.y
	q.vx = vel.x
	q.vy = vel.y
	q.life = life
	q.max = life
	q.size = size
	q.col = col
	q.add = add
	q.grav = grav
	q.drag = drag
	q.grow = grow
	if pts.size() < 900:
		pts.append(q)
	return q

func _rv(spread: float = TAU, base: float = 0.0, lo: float = 0.5, hi: float = 2.0) -> Vector2:
	return Vector2.from_angle(base + _rng.randf_range(-spread, spread) * 0.5) * _rng.randf_range(lo, hi)

func sparks(px: Vector2, n: int, dir: Vector2, col: Color, speed: float = 3.0, spread: float = 1.2) -> void:
	var base := dir.angle() if dir != Vector2.ZERO else 0.0
	var sp := spread if dir != Vector2.ZERO else TAU
	for i in n:
		_p(SPARK, px, _rv(sp, base, speed * 0.4, speed), _rng.randf_range(6, 14), _rng.randf_range(1.2, 2.6), col, true, 0.06, 0.9)

func dust(cell: Vector2, n: int, dir: Vector2 = Vector2.ZERO, col: Color = Color(0.75, 0.72, 0.68, 0.55)) -> void:
	var px := cell * K.CELL
	for i in n:
		var v := Vector2(_rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.5, 0.0)) + dir * _rng.randf_range(0.3, 1.0)
		_p(PUFF, px + Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-2, 0)), v, _rng.randf_range(12, 22), _rng.randf_range(1.0, 2.5), col, false, -0.005, 0.93, 0.07)

func chips(px: Vector2, n: int, dir: Vector2, col: Color, speed: float = 2.2) -> void:
	for i in n:
		var v := Vector2(dir.x * _rng.randf_range(0.3, 1.0) * speed + _rng.randf_range(-0.6, 0.6), -_rng.randf_range(0.6, 2.2))
		_p(CHIP, px, v, _rng.randf_range(24, 46), _rng.randf_range(1.0, 2.4), col.darkened(_rng.randf_range(0.0, 0.3)), false, 0.14, 0.985)

func ring(px: Vector2, radius: float, col: Color, life: float = 12.0) -> void:
	var q := _p(RING, px, Vector2.ZERO, life, 2.0, col, true)
	q.grow = radius / life

func glow_puff(px: Vector2, size: float, col: Color, life: float = 8.0) -> void:
	_p(PUFF, px, Vector2.ZERO, life, size, col, true, 0.0, 1.0, size * 0.04)

func embers(px: Vector2, n: int, col: Color, spread: float = 8.0) -> void:
	for i in n:
		_p(EMBER, px + Vector2(_rng.randf_range(-spread, spread), _rng.randf_range(-spread, spread) * 0.5), Vector2(_rng.randf_range(-0.2, 0.2), -_rng.randf_range(0.2, 0.9)), _rng.randf_range(20, 50), _rng.randf_range(1.0, 2.0), col, true, -0.004, 0.98)

func number(cell: Vector2, value: float, crit: bool = false, col: Color = Color.WHITE) -> void:
	if not show_numbers:
		return
	var n := Num.new()
	n.x = cell.x * K.CELL + _rng.randf_range(-5, 5)
	n.y = cell.y * K.CELL - 6.0
	n.txt = str(int(round(value)))
	n.big = crit
	n.col = Color(1.0, 0.85, 0.25) if crit and col == Color.WHITE else col
	n.vy = -1.15 if crit else -0.85
	n.vx = _rng.randf_range(-0.3, 0.3)
	nums.append(n)

func text_num(cell: Vector2, txt: String, col: Color) -> void:
	var n := Num.new()
	n.x = cell.x * K.CELL
	n.y = cell.y * K.CELL - 8.0
	n.txt = txt
	n.col = col
	nums.append(n)

func screen_flash(strength: float, col: Color = Color.WHITE) -> void:
	flash = maxf(flash, strength)
	flash_col = col

# ------------------------------------------------------------------ gameplay events
func swing(hero: Hero, s: Dictionary, d: Dictionary) -> void:
	var a := Arc.new()
	a.follow = hero
	a.off = Vector2(hero.facing * 2.0, -hero.hh * K.CELL * 0.62)
	a.flip = float(hero.facing)
	a.col = d.get("tint", Color.WHITE)
	a.r1 = float(s["reach"]) * K.CELL * 0.95
	a.r0 = a.r1 * 0.45
	if s.get("thrust", false):
		a.thrust = true
		a.len = 8
		a.r0 = 6.0
	else:
		var arc: Array = s.get("arc", [-90.0, 60.0])
		a.a0 = float(arc[0])
		a.a1 = float(arc[1])
		a.len = 9 if float(s["pw"]) < 80.0 else 12
		a.ys = 0.84
	arcs.append(a)

func hit(m: Mob, dir: int, crit: bool, src: String) -> void:
	var px := m.center() * K.CELL + Vector2(-dir * m.hw * K.CELL * 0.3, _rng.randf_range(-6, 6))
	var d := Vector2(dir, -0.25)
	sparks(px, 10 if crit else 6, d, Color(1.0, 0.95, 0.8), 4.5 if crit else 3.2, 1.3)
	chips(px, 6 if crit else 3, d, Color(0.55, 0.12, 0.2), 2.4)
	glow_puff(px, 7.0 if crit else 4.5, Color(1.0, 0.9, 0.7, 0.9), 5.0)
	if crit:
		ring(px, 16.0, Color(1.0, 0.85, 0.4, 0.9), 9.0)
		screen_flash(0.12, Color(1.0, 0.9, 0.7))

func clang(cell: Vector2, dir: int) -> void:
	var px := cell * K.CELL
	sparks(px, 8, Vector2(dir, -0.5), Color(0.8, 0.9, 1.0), 3.5, 1.6)
	ring(px, 9.0, Color(0.8, 0.9, 1.0, 0.8), 7.0)

func telegraph(m: Mob) -> void:
	var k := Mark.new()
	k.who = m
	k.len = K.ticks(MobDefs.TELEGRAPH) + 2
	marks.append(k)

func alert(m: Mob) -> void:
	var k := Mark.new()
	k.who = m
	k.len = 16
	k.kind = 1
	marks.append(k)

func mob_swing(m: Mob, area: Rect2) -> void:
	var a := Arc.new()
	a.pos = Vector2(m.p.x * K.CELL + m.facing * 2.0, (m.p.y - m.hh * 0.6) * K.CELL)
	a.flip = float(m.facing)
	a.col = Color(1.0, 0.35, 0.3)
	# sized to the blow: as far as it reaches, about as tall as it hits
	a.r1 = area.size.x * K.CELL * 0.82
	a.r0 = a.r1 * 0.62
	a.ys = clampf(area.size.y * 0.62 / maxf(0.5, area.size.x), 0.45, 0.9)
	a.a0 = -95.0
	a.a1 = 50.0
	a.len = 8
	arcs.append(a)

func breach(m: Mob) -> void:
	var px := m.center() * K.CELL
	ring(px, 26.0, Color(1.0, 0.9, 0.5), 14.0)
	sparks(px, 16, Vector2.ZERO, Color(1.0, 0.9, 0.5), 4.0)
	screen_flash(0.2, Color(1.0, 0.95, 0.8))

func enrage(m: Mob) -> void:
	var px := m.center() * K.CELL
	ring(px, 44.0, Color(1.0, 0.25, 0.2), 18.0)
	ring(px, 30.0, Color(1.0, 0.5, 0.3), 12.0)
	sparks(px, 20, Vector2.ZERO, Color(1.0, 0.4, 0.3), 4.5)

func death(m: Mob, dir: int, crit: bool) -> void:
	var px := m.center() * K.CELL
	chips(px, 14 if crit else 9, Vector2(dir, -0.4), Color(0.5, 0.1, 0.18), 3.0)
	sparks(px, 8, Vector2(dir, -0.3), Color(1.0, 0.8, 0.6), 4.0, 2.0)
	glow_puff(px, 10.0, Color(1.0, 0.7, 0.5, 0.8), 8.0)
	dust(m.p, 5, Vector2(dir * 0.5, -0.2))
	embers(px, 8, Color(0.6, 0.9, 1.0, 0.8), 6.0)

func hero_hurt(h: Hero, _amount: float) -> void:
	var px := h.center() * K.CELL
	sparks(px, 10, Vector2.ZERO, Color(1.0, 0.3, 0.3), 3.5)
	chips(px, 5, Vector2(0, -0.5), Color(0.7, 0.1, 0.15), 2.0)
	screen_flash(0.13, Color(1.0, 0.25, 0.25))      # a blink; the red edge carries the rest
	hurt_vignette = 1.0

func perfect_dodge(h: Hero) -> void:
	var px := h.center() * K.CELL
	ring(px, 18.0, Color(0.6, 0.95, 1.0, 0.8), 10.0)
	embers(px, 6, Color(0.6, 0.95, 1.0), 6.0)

func parry(h: Hero) -> void:
	var px := (h.center() + Vector2(h.facing * 0.5, 0.0)) * K.CELL
	ring(px, 30.0, Color(0.9, 0.95, 1.0), 12.0)
	sparks(px, 18, Vector2(h.facing, 0), Color(0.9, 0.95, 1.0), 5.0, 2.4)
	glow_puff(px, 14.0, Color(1, 1, 1, 0.9), 6.0)
	screen_flash(0.3)

func block(h: Hero) -> void:
	var px := (h.center() + Vector2(h.facing * 0.5, 0.0)) * K.CELL
	sparks(px, 6, Vector2(h.facing, -0.3), Color(0.8, 0.85, 1.0), 3.0, 1.6)

func heal(h: Hero) -> void:
	var px := h.center() * K.CELL
	ring(px, 20.0, Color(0.4, 1.0, 0.6, 0.8), 16.0)
	embers(px, 16, Color(0.5, 1.0, 0.6), 10.0)

func muzzle(cell: Vector2, dir: Vector2) -> void:
	sparks(cell * K.CELL, 3, dir, Color(1.0, 0.95, 0.8), 2.5, 0.6)

func shot_wall(s: Shot) -> void:
	var px := s.p * K.CELL
	sparks(px, 4, -s.v.normalized(), Color(1.0, 0.9, 0.7), 2.5, 1.6)
	dust(s.p, 2, -s.v.normalized() * 0.5)

func explosion(cell: Vector2, radius: float, fire: bool) -> void:
	var px := cell * K.CELL
	var c := Color(1.0, 0.6, 0.25) if fire else Color(1.0, 0.85, 0.55)
	ring(px, radius * K.CELL, c, 12.0)
	glow_puff(px, radius * K.CELL * 0.6, Color(c.r, c.g, c.b, 0.9), 9.0)
	sparks(px, 22, Vector2.ZERO, c, 5.5)
	for i in 10:
		_p(PUFF, px + _rv(TAU, 0.0, 2.0, radius * K.CELL * 0.5), _rv(TAU, 0.0, 0.2, 0.9), _rng.randf_range(18, 34), _rng.randf_range(3, 6), Color(0.2, 0.18, 0.2, 0.6), false, -0.01, 0.95, 0.1)
	if fire:
		embers(px, 24, Color(1.0, 0.6, 0.2), radius * K.CELL * 0.6)
	screen_flash(0.18, c)

func nova(cell: Vector2, radius: float, col: Color) -> void:
	var px := cell * K.CELL
	ring(px, radius * K.CELL, col, 16.0)
	ring(px, radius * K.CELL * 0.7, col.lightened(0.4), 11.0)
	sparks(px, 26, Vector2.ZERO, col, 5.0)
	screen_flash(0.2, col)

func blink(from: Vector2, to: Vector2, _who: Node) -> void:
	var a := from * K.CELL + Vector2(0, -18)
	var b := to * K.CELL + Vector2(0, -18)
	var n := int(a.distance_to(b) / 5.0) + 2
	for i in n:
		var q := a.lerp(b, float(i) / n)
		_p(EMBER, q + Vector2(_rng.randf_range(-2, 2), _rng.randf_range(-10, 10)), Vector2(0, -0.2), _rng.randf_range(10, 26), 2.0, Color(0.75, 0.55, 1.0), true)
	ring(b, 16.0, Color(0.8, 0.6, 1.0), 10.0)

func quake(cell: Vector2) -> void:
	var px := cell * K.CELL
	ring(px, 30.0, Color(1.0, 0.8, 0.5, 0.7), 12.0)
	dust(cell, 10, Vector2(0, -0.4))
	chips(px, 8, Vector2(0, -1), Color(0.4, 0.38, 0.4), 2.5)

func jump_dust(h: Hero, air: bool) -> void:
	if air:
		ring(h.p * K.CELL, 10.0, Color(0.8, 0.95, 1.0, 0.7), 9.0)
		embers(h.p * K.CELL, 5, Color(0.7, 0.95, 1.0), 5.0)
	else:
		dust(h.p, 4, Vector2(-h.facing * 0.2, 0.0))

func land_dust(h: Hero, height: float) -> void:
	var n := clampi(int(2 + height), 2, 12)
	dust(h.p + Vector2(-0.3, 0), n / 2, Vector2(-0.8, 0.0))
	dust(h.p + Vector2(0.3, 0), n / 2, Vector2(0.8, 0.0))

func pickup(cell: Vector2, col: Color) -> void:
	embers(cell * K.CELL, 4, col, 3.0)
	glow_puff(cell * K.CELL, 4.0, Color(col.r, col.g, col.b, 0.8), 6.0)
