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
		Sfx.play("arrow_wall", -6.0)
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
