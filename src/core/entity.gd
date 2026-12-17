class_name Entity extends Node2D
## A body on the collision grid. Position `p` is the feet centre in cells; velocity is in cells per tick.
## One physics tick follows the kit's order: X move, X friction, gravity, Y move, Y drag.

var world: World = null
var lvl: Level = null
var p := Vector2.ZERO
var pp := Vector2.ZERO          # position at the previous tick, for render interpolation
var v := Vector2.ZERO
var bump := Vector2.ZERO        # knock-back velocity, decays on its own
var hw := 0.3
var hh := 1.6
var facing := 1
var on_ground := false
var wall := 0                   # -1 / 1 when a wall stopped the body this tick
var ceil_hit := false
var just_landed := false
var land_height := 0.0          # cells fallen, valid on the landing tick
var air_top := 0.0
var use_gravity := true
var gravity_mul := 1.0
var fric_x := K.FRIC_X
var collide_oneway := true
var drop_y := -1.0e9            # one-way platforms are ignored while feet are above this
var roll_pass := false          # may pass roll-only gaps
var skip_gravity := false       # one tick, set by a ground jump
var dead := false
var alive_ticks := 0

func teleport(c: Vector2) -> void:
	p = c
	pp = c
	air_top = c.y
	position = (p * K.CELL).round()

func center() -> Vector2:
	return Vector2(p.x, p.y - hh * 0.5)

func rect() -> Rect2:
	return Rect2(p.x - hw, p.y - hh, hw * 2.0, hh)

func _blocked(cx: int, cy: int) -> bool:
	return lvl.solid_roll(cx, cy) if roll_pass else lvl.solid(cx, cy)

func _oneway_ok(cx: int, cy: int) -> bool:
	return collide_oneway and p.y >= drop_y and lvl.oneway(cx, cy)

func ground_below() -> bool:
	var r := int(round(p.y))
	if absf(p.y - r) > K.EPS * 2.0:
		return false
	var c0 := int(floor(p.x - hw + K.EPS))
	var c1 := int(floor(p.x + hw - K.EPS))
	for cx in range(c0, c1 + 1):
		if _blocked(cx, r) or _oneway_ok(cx, r):
			return true
	return false

## True when the box at feet position `at` with height `height` overlaps no blocking cell.
func free_at(at: Vector2, height: float) -> bool:
	var c0 := int(floor(at.x - hw + K.EPS))
	var c1 := int(floor(at.x + hw - K.EPS))
	var r0 := int(floor(at.y - height + K.EPS))
	var r1 := int(floor(at.y - K.EPS))
	for cy in range(r0, r1 + 1):
		for cx in range(c0, c1 + 1):
			if _blocked(cx, cy):
				return false
	return true

func phys() -> void:
	pp = p
	alive_ticks += 1
	wall = 0
	ceil_hit = false
	just_landed = false
	var was_ground := on_ground
	_move_x(v.x + bump.x)
	v.x *= fric_x
	bump.x *= K.BUMP_FX
	on_ground = (v.y + bump.y) >= 0.0 and ground_below()
	if use_gravity and not on_ground and not skip_gravity:
		v.y += K.GRAVITY * gravity_mul
	skip_gravity = false
	if not on_ground or v.y + bump.y < 0.0:
		_move_y(v.y + bump.y)
	else:
		v.y = 0.0
	v.y *= K.DRAG_Y
	bump.y *= K.BUMP_FY
	if on_ground:
		if not was_ground:
			just_landed = true
			land_height = maxf(0.0, p.y - air_top)
		air_top = p.y
	else:
		air_top = minf(air_top, p.y)

func _move_x(dx: float) -> void:
	var rem := dx
	while absf(rem) > 1e-6:
		var s := clampf(rem, -0.25, 0.25)
		rem -= s
		var nx := p.x + s
		var d := 1 if s > 0.0 else -1
		var edge := nx + hw * d
		var cx := int(floor(edge)) if d > 0 else int(floor(edge))
		var r0 := int(floor(p.y - hh + K.EPS))
		var r1 := int(floor(p.y - K.EPS))
		var hit := false
		for cy in range(r0, r1 + 1):
			if _blocked(cx, cy):
				hit = true
				break
		if hit:
			p.x = (float(cx) - hw - K.EPS * 0.5) if d > 0 else (float(cx + 1) + hw + K.EPS * 0.5)
			v.x = 0.0
			bump.x = 0.0
			wall = d
			return
		p.x = nx

func _move_y(dy: float) -> void:
	var rem := dy
	while absf(rem) > 1e-6:
		var s := clampf(rem, -0.4, 0.4)
		rem -= s
		var c0 := int(floor(p.x - hw + K.EPS))
		var c1 := int(floor(p.x + hw - K.EPS))
		if s > 0.0:
			var ny := p.y + s
			var rb0 := int(ceil(p.y - K.EPS)) - 1
			var rb1 := int(ceil(ny - K.EPS)) - 1
			if rb1 > rb0:
				var hit := false
				for cx in range(c0, c1 + 1):
					if _blocked(cx, rb1) or _oneway_ok(cx, rb1):
						hit = true
						break
				if hit:
					p.y = float(rb1)
					v.y = 0.0
					bump.y = 0.0
					on_ground = true
					return
			p.y = ny
		else:
			var head := p.y - hh
			var nh := head + s
			var rt0 := int(floor(head + K.EPS))
			var rt1 := int(floor(nh + K.EPS))
			if rt1 < rt0:
				var hit2 := false
				for cx in range(c0, c1 + 1):
					if _blocked(cx, rt1):
						hit2 = true
						break
				if hit2:
					if _corner_nudge(rt1):
						p.y += s
						continue
					p.y = float(rt1 + 1) + hh
					v.y = 0.0
					bump.y = 0.0
					ceil_hit = true
					return
			p.y += s

## Slide sideways past a ceiling corner when a small shift clears the head.
func _corner_nudge(row: int) -> bool:
	for k in [0.1, 0.2, 0.3, 0.4]:
		for d in [-1.0, 1.0]:
			var nx: float = p.x + d * k
			var c0 := int(floor(nx - hw + K.EPS))
			var c1 := int(floor(nx + hw - K.EPS))
			var ok := true
			for cx in range(c0, c1 + 1):
				if _blocked(cx, row):
					ok = false
					break
			if ok and free_at(Vector2(nx, p.y), hh):
				p.x = nx
				return true
	return false

## Interpolated render position in pixels.
func render_pos(f: float) -> Vector2:
	return pp.lerp(p, f) * K.CELL
