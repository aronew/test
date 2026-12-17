class_name Shot extends Node2D
## A projectile: arrows, knives, bolts, flasks and enemy bullets. Moves in cells per tick on the grid.

var world: World
var team := "hero"
var p := Vector2.ZERO
var pp := Vector2.ZERO
var v := Vector2.ZERO
var origin := Vector2.ZERO
var grav := 0.0
var life := 60
var radius := 0.25
var kind := "arrow"
var power := 10.0
var crit_mul := 1.0
var kb := 0.05
var pierce := 0
var explode := 0.0
var burn := 0.0
var item = null
var combat: HeroCombat = null
var stop := 2
var shake := 0.05
var dmg := 0.0               # enemy shots carry a final damage value
var owner_mob: Node = null
var dead := false
var stuck := 0
var hit_set := {}
var age := 0
var fuse := -1
var bounce := 0.0
var homing := 0.0
var reflected := false

func setup(w: World, team_: String, at: Vector2, vel: Vector2, sd: Dictionary) -> void:
	world = w
	team = team_
	p = at
	pp = at
	origin = at
	v = vel
	grav = float(sd.get("grav", 0.0))
	life = int(sd.get("life", 60))
	kind = String(sd.get("kind", "arrow"))
	pierce = int(sd.get("pierce", 0))
	explode = float(sd.get("explode", 0.0))
	burn = float(sd.get("burn", 0.0))
	radius = float(sd.get("radius", 0.25))
	fuse = int(sd.get("fuse", -1))
	bounce = float(sd.get("bounce", 0.0))
	homing = float(sd.get("homing", 0.0))
	position = (p * K.CELL).round()

func tick() -> void:
	age += 1
	pp = p
	if stuck > 0:
		stuck -= 1
		if stuck == 0:
			dead = true
		return
	life -= 1
	if fuse > 0:
		fuse -= 1
		if fuse == 0:
			_boom()
			return
	if life <= 0:
		if explode > 0.0:
			_boom()
		else:
			dead = true
		return
	v.y += grav
	if homing > 0.0 and team == "mob" and world.hero and not reflected:
		var want := (world.hero.center() - p).normalized() * v.length()
		v = v.lerp(want, homing)
	var steps := int(ceil(v.length() / 0.3))
	for i in maxi(1, steps):
		p += v / float(maxi(1, steps))
		var cx := int(floor(p.x))
		var cy := int(floor(p.y))
		if world.level.solid_roll(cx, cy):
			_hit_wall()
			return
		if _hit_targets():
			return

func _hit_wall() -> void:
	if bounce > 0.0 and fuse != 0:
		p = pp
		var cx := int(floor(pp.x + v.x))
		if world.level.solid_roll(cx, int(floor(pp.y))):
			v.x = -v.x * bounce
		else:
			v.y = -v.y * bounce
			v.x *= 0.8
		if absf(v.y) < 0.02:
			v.y = 0.0
		return
	if explode > 0.0:
		p = pp
		_boom()
		return
	world.fx.shot_wall(self)
	if kind == "arrow" or kind == "knife" or kind == "bolt":
		stuck = 90
		Sfx.play("arrow_wall", -3.0, randf_range(0.93, 1.07))
	else:
		dead = true

func _hit_targets() -> bool:
	if team == "hero":
		for m: Mob in world.mobs:
			if not m.targetable() or hit_set.has(m.get_instance_id()):
				continue
			if m.rect().grow(radius).has_point(p):
				hit_set[m.get_instance_id()] = true
				if explode > 0.0:
					_boom()
					return true
				var dealt := combat.shot_hit(self, m) if combat else 0.0
				if dealt <= 0.0 and pierce <= 0:
					dead = true
					return true
				if pierce > 0:
					pierce -= 1
					continue
				dead = true
				return true
	else:
		var h := world.hero
		if h and h.st != Hero.St.DEAD and h.rect().grow(radius * 0.6).has_point(p):
			if explode > 0.0:
				_boom()
				return true
			var res := h.hurt(dmg, p.x - v.x * 4.0, kb, self)
			if res == Hero.HURT_PARRIED:
				# parried: send it back
				team = "hero"
				reflected = true
				v = -v * 1.3
				power = dmg * 3.0
				combat = h.combat
				item = G.weapons[h.combat.block_slot]
				hit_set.clear()
				return false
			if res == Hero.HURT_DODGED:
				return false
			dead = true
			return true
	return false

func _boom() -> void:
	dead = true
	world.fx.explosion(p, explode, burn > 0.0)
	world.add_shake(shake + 0.25)
	Sfx.play("explode")
	if team == "hero":
		var any := false
		for m: Mob in world.mobs:
			if m.targetable() and m.center().distance_to(p) <= explode + m.hw:
				any = true
				var dmgv := combat.damage_for(item, power, m, false, 1.0) if combat else power
				var dealt := m.take_hit({"dmg": dmgv, "crit": false, "dir": (1 if m.p.x >= p.x else -1), "kb": 0.3, "src": "aoe", "burn": burn, "item": item})
				G.rally_heal(dealt)
		if any:
			world.hitstop(stop)
	else:
		var h := world.hero
		if h and h.center().distance_to(p) <= explode + 0.3:
			h.hurt(dmg, p.x, 0.35, self)

func render_pos(f: float) -> Vector2:
	return pp.lerp(p, f) * K.CELL

# ------------------------------------------------------------------ visuals
var _glow: Node2D
var _trail: PackedVector2Array = PackedVector2Array()

func _ready() -> void:
	_glow = Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_glow.material = m
	add_child(_glow)
	_glow.draw.connect(_draw_glow)

func _process(_d: float) -> void:
	if stuck == 0 and not dead:
		_trail.append(global_position)
		if _trail.size() > 7:
			_trail.remove_at(0)
	elif _trail.size() > 0:
		_trail.remove_at(0)
	queue_redraw()
	_glow.queue_redraw()

func _col() -> Color:
	match kind:
		"arrow": return Color(0.95, 0.9, 0.7)
		"knife": return Color(0.85, 0.9, 1.0)
		"bolt": return Color(1.0, 0.85, 0.5)
		"bolt_e": return Color(1.0, 0.45, 0.3)
		"glob": return Color(0.75, 1.0, 0.3)
		"bomb", "firepot": return Color(1.0, 0.6, 0.2)
		"frost": return Color(0.6, 0.9, 1.0)
		"wave": return Color(1.0, 0.8, 0.4)
	return Color.WHITE

func _draw() -> void:
	var d := v.normalized() if v.length() > 0.0001 else Vector2.RIGHT
	var n := Vector2(-d.y, d.x)
	var out := Color("0a0b16")
	var cl := _col()
	if reflected:
		cl = Color(0.6, 1.0, 1.0)
	match kind:
		"arrow", "bolt", "bolt_e":
			var ln := 9.0 if kind != "bolt" else 12.0
			draw_line(-d * ln, d * 2.0, out, 3.0)
			draw_line(-d * ln, d * 1.0, Color(0.55, 0.4, 0.3) if kind != "bolt_e" else Color(0.4, 0.2, 0.2), 1.0)
			draw_colored_polygon(PackedVector2Array([d * 3.0, d * -1.0 + n * 1.6, d * -1.0 - n * 1.6]), cl)
			draw_line(-d * ln, -d * (ln - 2.5) + n * 1.5, cl.darkened(0.2), 1.0)
			draw_line(-d * ln, -d * (ln - 2.5) - n * 1.5, cl.darkened(0.2), 1.0)
		"knife":
			var a := age * 0.55 if stuck == 0 else 0.6
			var kd := Vector2.from_angle(a)
			draw_line(-kd * 4.0, kd * 4.5, out, 3.0)
			draw_line(-kd * 3.5, -kd * 0.5, Color(0.4, 0.3, 0.3), 1.4)
			draw_line(-kd * 0.5, kd * 4.0, cl, 1.4)
		"glob":
			var wob := 1.0 + sin(age * 0.6) * 0.15
			draw_circle(Vector2.ZERO, 4.2, out)
			draw_circle(Vector2.ZERO, 3.2 * wob, Color(0.45, 0.7, 0.15))
			draw_circle(Vector2(-0.8, -0.8), 1.4, cl)
		"bomb", "firepot":
			draw_circle(Vector2.ZERO, 4.4, out)
			draw_circle(Vector2.ZERO, 3.4, Color(0.2, 0.2, 0.26) if kind == "bomb" else Color(0.55, 0.3, 0.2))
			draw_circle(Vector2(-1.0, -1.0), 1.0, Color(0.5, 0.5, 0.6))
			var fl := (age / 3) % 2 == 0
			if fuse > 0 and fuse < 30 and fl:
				draw_circle(Vector2.ZERO, 3.4, Color(1.0, 0.4, 0.3))
			draw_rect(Rect2(Vector2(-0.5, -6.0), Vector2(1.2, 2.0)), Color(1.0, 0.8, 0.3) if fl else Color(1.0, 0.5, 0.2))
		"wave":
			var sg := signf(v.x)
			var hgt := 15.0 + sin(age * 0.7) * 2.0
			draw_colored_polygon(PackedVector2Array([Vector2(-7 * sg, 11), Vector2(-2 * sg, -hgt * 0.5), Vector2(4 * sg, -hgt + 11), Vector2(7 * sg, 11)]), out)
			draw_colored_polygon(PackedVector2Array([Vector2(-5 * sg, 10), Vector2(-1 * sg, -hgt * 0.4), Vector2(3.5 * sg, -hgt + 13), Vector2(5.5 * sg, 10)]), Color(0.75, 0.55, 0.3))
			draw_colored_polygon(PackedVector2Array([Vector2(-1 * sg, 10), Vector2(2 * sg, -hgt * 0.3), Vector2(3.5 * sg, -hgt + 15), Vector2(4.5 * sg, 10)]), cl)
		"frost":
			draw_circle(Vector2.ZERO, 3.6, out)
			draw_colored_polygon(PackedVector2Array([Vector2(0, -3), Vector2(3, 0), Vector2(0, 3), Vector2(-3, 0)]), cl)
			draw_rect(Rect2(Vector2(-0.8, -0.8), Vector2(1.6, 1.6)), Color.WHITE)
		_:
			draw_circle(Vector2.ZERO, 3.0, out)
			draw_circle(Vector2.ZERO, 2.0, cl)

func _draw_glow() -> void:
	var cl := _col()
	var n := _trail.size()
	for i in range(1, n):
		var a := float(i) / float(n)
		_glow.draw_line(_trail[i - 1] - global_position, _trail[i] - global_position, Color(cl.r, cl.g, cl.b, 0.35 * a), 1.0 + a * 1.5)
	if stuck == 0 and kind in ["glob", "bomb", "firepot", "frost", "bolt_e", "bolt", "wave"]:
		_glow.draw_circle(Vector2.ZERO, 7.0, Color(cl.r, cl.g, cl.b, 0.12))
		_glow.draw_circle(Vector2.ZERO, 4.0, Color(cl.r, cl.g, cl.b, 0.18))
