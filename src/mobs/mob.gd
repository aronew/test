class_name Mob extends Entity
## An enemy running the kit's shared brain: patrol end to end, build threat while the hero is in the detection band,
## chase on its own platform, and fire the first skill whose area the target touches. Every skill is
## wind-up -> telegraph (0.32 s) -> release on the area captured at wind-up start -> lock.

enum St { IDLE, WINDUP, RECOVER, RUSH, LEAP, DASH, DEAD }

const WALK_ACC := 0.0226          # x speed mul -> 3 cells/s
const FLY_ACC := 0.006

var id := ""
var def: Dictionary = {}
var ai := "melee"
var tier := 1
var elite := false
var boss := false
var hp := 100.0
var max_hp := 100.0
var dmg_mul := 1.0
var speed := 1.0
var st := St.IDLE
var st_t := 0
var target: Hero = null
var threat := 0.0
var threat_hold := 0
var unseen := 9999
var turn_t := 0
var turn_to := 1
var gcd := 0
var ai_lock := 0
var stun_t := 0
var micro := 0
var breach := 0.0
var breach_cool := 0
var skills: Array = []
var cur: Dictionary = {}
var cast_t := 0
var cast_len := 0
var area := Rect2()
var aim_at := Vector2.ZERO
var tele_on := false
var flash := 0
var burn := 0.0
var bleed := 0.0
var frozen := 0
var dot_t := 0
var shield_up := false
var enraged := false
var dead_t := 0
var move_from := Vector2.ZERO
var move_to := Vector2.ZERO
var move_len := 1
var rush_left := 0.0
var rush_hit := false
var push_cd := 0
var walking := false
var home := Vector2.ZERO
var room := -1
var loot_gold := 0
var loot_motes := 0
var loot_item = null
var loot_scroll := ""
var loot_key := false
var cast_speed := 1.0
var hurt_dir := 0
var anim_t := 0.0
var sleeping := false
var rig: Node2D = null
var last_dot_item = null

func setup(w: World, id_: String, at: Vector2, tier_: int = 1, elite_: bool = false) -> void:
	world = w
	lvl = w.level
	id = id_
	def = MobDefs.def(id_)
	ai = String(def["ai"])
	tier = tier_
	elite = elite_
	hw = float(def["hw"])
	hh = float(def["hh"])
	boss = bool(def.get("boss", false))
	speed = float(def["speed"])
	var base := float(def["life"])
	if elite:
		max_hp = round((base + 420.0) * G.enemy_life_mul(tier + 1))
		hw *= 1.15
		hh *= 1.15
	else:
		max_hp = round(base * G.enemy_life_mul(tier))
	hp = max_hp
	dmg_mul = G.enemy_damage_mul(tier + (1 if elite else 0))
	for sk in def["skills"]:
		skills.append({"d": sk, "cd": int(G.rng.randf() * 20.0)})
	shield_up = bool(def.get("shield", false))
	if bool(def.get("fly", false)):
		use_gravity = false
		collide_oneway = false
		fric_x = 0.9
		sleeping = true
	facing = 1 if G.rng.randf() < 0.5 else -1
	teleport(at)
	home = at

func targetable() -> bool:
	return st != St.DEAD and not dead

func kb_res() -> float:
	var r := float(def.get("kb_res", 0.0))
	return maxf(r, 0.75) if elite else r

func power(sk: Dictionary) -> float:
	return float(sk["power"]) * dmg_mul

# ------------------------------------------------------------------ tick
func tick() -> void:
	st_t += 1
	anim_t += K.DT
	if flash > 0: flash -= 1
	if gcd > 0: gcd -= 1
	if ai_lock > 0: ai_lock -= 1
	if micro > 0: micro -= 1
	if push_cd > 0: push_cd -= 1
	if breach_cool > 0: breach_cool -= 1
	for sk in skills:
		if sk["cd"] > 0:
			sk["cd"] -= 1
	if st == St.DEAD:
		dead_t += 1
		if not bool(def.get("fly", false)) or true:
			use_gravity = true
		phys()
		if dead_t >= 50:
			dead = true
		return
	_dots()
	if st != St.WINDUP and breach > 0.0:
		breach = maxf(0.0, breach - 20.0 * K.DT)
	if frozen > 0:
		frozen -= 1
		phys()
		return
	if stun_t > 0:
		stun_t -= 1
		walking = false
		phys()
		return
	_sense()
	walking = false
	if turn_t > 0:
		turn_t -= 1
		if turn_t == 0:
			facing = turn_to
		phys()
		return
	match st:
		St.WINDUP: _t_windup()
		St.RECOVER:
			if ai_lock <= 0:
				st = St.IDLE
		St.RUSH: _t_rush()
		St.LEAP: _t_leap()
		St.DASH: _t_dash()
		_:
			if ai_lock <= 0:
				_behave()
	if st != St.LEAP:
		phys()
	_contact()

func _dots() -> void:
	if burn <= 0.0 and bleed <= 0.0:
		return
	dot_t += 1
	if dot_t % 30 != 0:
		return
	var d := 0.0
	if burn > 0.0:
		d += max_hp * 0.02 + 4.0 * G.hero_damage_mul(G.tiers["fury"])
		burn = maxf(0.0, burn - 0.5)
	if bleed > 0.0:
		d += 6.0 * bleed * G.hero_damage_mul(G.tiers["finesse"])
		bleed = maxf(0.0, bleed - 0.5)
	if d > 0.0:
		hp -= d
		world.fx.number(center() + Vector2(0, -hh * 0.5), d, false, Color(1.0, 0.55, 0.25) if burn > 0.0 else Color(0.9, 0.2, 0.3))
		if hp <= 0.0:
			_die(0, false)

# ------------------------------------------------------------------ senses
func _detects(h: Hero) -> bool:
	if h.st == Hero.St.DEAD:
		return false
	var dx := (h.p.x - p.x) * facing
	var ahead := float(def.get("detect", 15.0))
	var behind := float(def.get("detect_back", 7.0))
	if elite and not enraged and target == null:
		ahead = maxf(ahead * 0.5, 6.0)
	if dx > ahead or dx < -behind:
		return false
	var up := float(def.get("detect_up", 3.0))
	var down := float(def.get("detect_down", 1.5))
	if h.p.y < p.y - up - hh * 0.0 - 0.01 or h.p.y > p.y + down + 0.01:
		if not bool(def.get("fly", false)) or h.center().distance_to(center()) > 9.0:
			return false
	return lvl.los(center(), h.center())

func _sense() -> void:
	var h := world.hero
	if h == null:
		return
	if _detects(h):
		unseen = 0
		threat = minf(25.0, threat + 3.0 * K.DT) if threat < 25.0 else threat
		threat_hold = K.ticks(1.7)
		if sleeping:
			sleeping = false
			ai_lock = 20
	else:
		unseen += 1
		if threat_hold > 0:
			threat_hold -= 1
		else:
			threat = maxf(0.0, threat - 16.0 * K.DT)
	if target == null:
		if threat >= 1.0 and absf(h.p.x - p.x) <= 16.0 and h.st != Hero.St.DEAD:
			target = h
			world.fx.alert(self)
	else:
		if h.st == Hero.St.DEAD or (unseen > K.ticks(3.3) and threat <= 0.0 and not boss):
			target = null
			if st == St.WINDUP:
				_interrupt()

# ------------------------------------------------------------------ behaviours
func _behave() -> void:
	match ai:
		"melee", "blinker": _ai_melee()
		"ranged", "bomber": _ai_ranged()
		"charger": _ai_melee()
		"flyer": _ai_flyer()
		"turret": _ai_turret()

func _face(dir: int) -> bool:
	if dir == 0 or dir == facing:
		return true
	_turn(dir)
	return false

func _turn(dir: int) -> void:
	var tt := K.ticks(float(def.get("turn", 0.3)))
	if tt <= 0:
		facing = dir
		return
	turn_to = dir
	turn_t = tt

func _can_step(dir: int) -> bool:
	var ax := p.x + dir * (hw + 0.35)
	var cx := int(floor(ax))
	if lvl.solid(cx, int(floor(p.y - 0.5))) or lvl.solid(cx, int(floor(p.y - hh + 0.1))):
		return false
	return lvl.floor_at(cx, int(round(p.y)))

func _walk(dir: int, mul: float = 1.0) -> bool:
	if not on_ground or not _can_step(dir):
		return false
	v.x += WALK_ACC * speed * mul * dir * (1.3 if enraged else 1.0)
	walking = true
	return true

func _patrol() -> void:
	if speed <= 0.0:
		return
	if not _walk(facing, 0.7):
		if on_ground:
			_turn(-facing)

func _ai_melee() -> void:
	if target == null:
		_patrol()
		return
	var dx := target.p.x - p.x
	var dir := 1 if dx > 0.0 else -1
	if absf(dx) > 0.4 and not _face(dir):
		return
	if _try_skills():
		return
	var same := absf(target.p.y - p.y) < 2.5
	if absf(dx) > float(def.get("keep", 1.2)) and same:
		_walk(dir)

func _ai_ranged() -> void:
	if target == null:
		_patrol()
		return
	var dx := target.p.x - p.x
	var dir := 1 if dx > 0.0 else -1
	if absf(dx) > 0.4 and not _face(dir):
		return
	if _try_skills():
		return
	var flee := float(def.get("flee", 3.0))
	var keep := float(def.get("keep", 7.0))
	if absf(dx) < flee and absf(target.p.y - p.y) < 2.0:
		_walk(-dir, 1.1)        # back off without turning
	elif absf(dx) > keep + 3.0:
		_walk(dir)

func _ai_turret() -> void:
	if target == null:
		return
	var dx := target.p.x - p.x
	if absf(dx) > 0.4:
		facing = 1 if dx > 0.0 else -1
	_try_skills()

func _ai_flyer() -> void:
	v.y *= 0.9
	if sleeping:
		return
	if target == null:
		var back := home - p + Vector2(0.0, sin(anim_t * 1.7) * 0.6)
		v += back.limit_length(1.0) * FLY_ACC * 0.6
		return
	var c := target.center() + Vector2(-facing * float(def.get("keep", 3.0)) * 0.0, -2.4)
	var dx := target.p.x - p.x
	if absf(dx) > 0.5:
		facing = 1 if dx > 0.0 else -1
	if _try_skills():
		return
	var want := c + Vector2(signf(p.x - target.p.x) * float(def.get("keep", 3.0)), sin(anim_t * 2.3) * 0.5)
	var to := want - p
	v += to.limit_length(1.0) * FLY_ACC * speed * 2.0

# ------------------------------------------------------------------ skills
func _area(sk: Dictionary) -> Rect2:
	var reach := float(sk["reach"])
	var up := float(sk.get("up", 0.3))
	var down := float(sk.get("down", 0.2))
	var back := 0.3
	var x0 := p.x - back * facing
	var x1 := p.x + reach * facing
	if bool(sk.get("both", false)):
		x0 = p.x - reach
		x1 = p.x + reach
	return Rect2(minf(x0, x1), p.y - hh - up, absf(x1 - x0), hh + up + down)

func _try_skills() -> bool:
	if target == null or gcd > 0 or micro > 0 or ai_lock > 0:
		return false
	var grounded := on_ground or bool(def.get("fly", false))
	if not grounded:
		return false
	for sk in skills:
		if sk["cd"] > 0:
			continue
		var d: Dictionary = sk["d"]
		var a := _area(d)
		if not a.intersects(target.rect()):
			continue
		if absf(target.p.x - p.x) < float(d.get("min", 0.0)):
			continue
		_start_cast(sk, a)
		return true
	return false

func _start_cast(sk: Dictionary, a: Rect2) -> void:
	st = St.WINDUP
	st_t = 0
	cur = sk
	cast_t = 0
	var d: Dictionary = sk["d"]
	cast_speed = 0.8 if enraged else 1.0
	cast_len = maxi(2, K.ticks(float(d["charge"]) * cast_speed))
	area = a
	aim_at = target.center()
	tele_on = false
	# pack stagger: same-type neighbours within 25 cells wait
	for m: Mob in world.mobs:
		if m != self and m.id == id and m.targetable() and absf(m.p.x - p.x) < 25.0:
			for o in m.skills:
				if o["d"]["id"] == d["id"]:
					o["cd"] = maxi(int(o["cd"]), K.ticks((float(d["charge"]) + float(d["cd"])) * 0.6))

func cast_progress() -> float:
	return float(cast_t) / maxf(1.0, cast_len) if st == St.WINDUP else 0.0

func super_armour() -> bool:
	return st == St.WINDUP and (cast_len - cast_t) <= K.ticks(0.52)

func _t_windup() -> void:
	cast_t += 1
	if target == null:
		_interrupt()
		return
	if not tele_on and cast_len - cast_t <= K.ticks(MobDefs.TELEGRAPH):
		tele_on = true
		world.fx.telegraph(self)
		Sfx.play("telegraph", -4.0)
	if cast_t >= cast_len:
		_release()

func _interrupt() -> void:
	if st == St.WINDUP and not cur.is_empty():
		cur["cd"] = K.ticks(float(cur["d"]["cd"]))
	st = St.IDLE
	tele_on = false
	cur = {}

func _end_cast(d: Dictionary) -> void:
	st = St.RECOVER
	st_t = 0
	ai_lock = maxi(2, K.ticks(float(d["lock"])))
	cur["cd"] = K.ticks(float(d["cd"]))
	gcd = K.ticks(MobDefs.GLOBAL_CD)
	tele_on = false

func _release() -> void:
	var d: Dictionary = cur["d"]
	var h := world.hero
	match String(d["type"]):
		"melee":
			if d.has("lunge"):
				v.x += facing * float(d["lunge"])
			world.fx.mob_swing(self, area)
			Sfx.play("mob_swing", -3.0)
			if h and area.intersects(h.rect()):
				h.hurt(power(d), p.x, float(d["kb"]), self)
			if bool(d.get("quake", false)):
				_quake(p + Vector2(facing * float(d["reach"]) * 0.7, 0.0), power(d) * 0.6)
			_end_cast(d)
		"nova":
			world.fx.nova(center(), 5.0 * K.CELL, Color(1.0, 0.85, 0.4))
			world.add_shake(0.5)
			Sfx.play("bell", 0.0)
			_quake(p, power(d))
			if enraged and h:
				for i in 4:
					var fx_ := h.p.x + (i - 1.5) * 2.4
					var drop := Shot.new()
					drop.setup(world, "mob", Vector2(fx_, h.p.y - 9.0 - i * 1.5), Vector2(0, 0.16), {"kind": "bolt_e", "life": 160, "radius": 0.3})
					drop.dmg = power(d)
					drop.kb = 0.2
					drop.owner_mob = self
					world.add_shot(drop)
			_end_cast(d)
		"shoot":
			var dirs := [facing]
			if bool(d.get("both", false)):
				dirs = [1, -1]
			for dr in dirs:
				var dirv := Vector2(dr, 0.0)
				if bool(d.get("aimed", false)):
					var to: Vector2 = aim_at - center()
					if h:
						to = h.center() - center()
					dirv = to.normalized()
					dirv.y = clampf(dirv.y, -0.5, 0.5)
					dirv = dirv.normalized()
				var shot := Shot.new()
				shot.setup(world, "mob", center() + dirv * 0.5, dirv * float(d["speed"]), {"kind": "bolt_e" if id != "spitter" else "glob", "life": 120, "radius": 0.3})
				shot.dmg = power(d)
				shot.kb = float(d["kb"])
				shot.owner_mob = self
				world.add_shot(shot)
			Sfx.play("mob_shoot", -3.0)
			_end_cast(d)
		"lob":
			var to2 := aim_at - center()
			var T := 46.0
			var vel := Vector2(to2.x / T, (to2.y + 1.2 - 0.5 * 0.006 * T * T) / T)
			var b := Shot.new()
			b.setup(world, "mob", center() + Vector2(0, -0.5), vel, {"kind": "bomb", "grav": 0.006, "life": 400, "radius": 0.3, "explode": float(d["radius"]), "fuse": K.ticks(float(d["fuse"])) + int(T), "bounce": 0.35})
			b.dmg = power(d)
			b.owner_mob = self
			world.add_shot(b)
			Sfx.play("throw", -3.0)
			_end_cast(d)
		"rush":
			st = St.RUSH
			st_t = 0
			rush_left = float(d["dist"])
			rush_hit = false
			Sfx.play("rush", -2.0)
		"leap":
			st = St.LEAP
			st_t = 0
			move_from = p
			var dist := clampf(absf(aim_at.x - p.x) + 0.6, 2.0, float(d["dist"]))
			var tx := p.x + facing * dist
			# stay on the platform: shorten until the landing cell has a floor and is free
			var k := 0
			while k < 12 and not (lvl.floor_at(int(floor(tx)), int(round(p.y))) and free_at(Vector2(tx, p.y), hh)):
				tx -= facing * 0.5
				k += 1
			move_to = Vector2(tx, p.y)
			move_len = maxi(14, int(absf(tx - p.x) / 0.15))
			rush_hit = false
			Sfx.play("leap", -2.0)
		"dash":
			st = St.DASH
			st_t = 0
			var dv := (aim_at - center()).normalized()
			move_to = dv * float(d["speed"])
			rush_left = float(d["dist"])
			rush_hit = false
			Sfx.play("dive", -2.0)
		"blink":
			if h:
				var side := -h.facing
				var best := h.p + Vector2(side * 1.4, 0.0)
				if not free_at(best, hh) or not lvl.floor_at(int(floor(best.x)), int(round(best.y))):
					best = h.p + Vector2(-side * 1.4, 0.0)
				if free_at(best, hh):
					world.fx.blink(p, best, self)
					p = Vector2(best.x, h.p.y if h.on_ground else best.y)
					pp = p
					facing = 1 if h.p.x > p.x else -1
					Sfx.play("blink", -3.0)
			_end_cast(d)
			gcd = 0
			ai_lock = 6

func _t_rush() -> void:
	var d: Dictionary = cur["d"]
	var sp := float(d["speed"])
	fric_x = 0.0
	v.x = facing * sp
	rush_left -= sp
	var h := world.hero
	if h and not rush_hit and rect().grow(0.15).intersects(h.rect()):
		if h.hurt(power(d), p.x - facing, float(d["kb"]), self) == Hero.HURT_TAKEN:
			rush_hit = true
	var stop := rush_left <= 0.0 or wall != 0 or not _can_step(facing)
	if stop:
		fric_x = K.FRIC_X
		if wall != 0:
			stun_t = 40
			world.add_shake(0.25, Vector2(facing, 0))
			world.fx.dust(p + Vector2(facing * hw, -0.6), 8, Vector2(-facing, -0.3))
			Sfx.play("thud")
		v.x = 0.0
		_end_cast(d)
	else:
		if st_t % 4 == 0:
			world.fx.dust(p, 2, Vector2(-facing, -0.2))

func _t_leap() -> void:
	var d: Dictionary = cur["d"]
	pp = p
	var r := clampf(float(st_t) / move_len, 0.0, 1.0)
	var hgt := float(d.get("height", 1.2))
	p.x = lerpf(move_from.x, move_to.x, r)
	p.y = move_from.y - hgt * (1.0 - pow(absf(2.0 * r - 1.0), 3.0))
	var h := world.hero
	if h and not rush_hit and r > 0.35 and rect().grow(0.1).intersects(h.rect()):
		if h.hurt(power(d), move_from.x, float(d["kb"]), self) == Hero.HURT_TAKEN:
			rush_hit = true
	if r >= 1.0:
		p = move_to
		v = Vector2.ZERO
		on_ground = true
		world.fx.dust(p, 6, Vector2(0, -0.3))
		if bool(d.get("quake", false)):
			_quake(p, power(d) * 0.6)
		_end_cast(d)

## Two shock waves that run along the floor, away from `at`. Jump them or roll through.
func _quake(at: Vector2, dmg: float) -> void:
	world.fx.quake(at)
	world.add_shake(0.5)
	Sfx.play("thud", 0.0)
	for dr: int in [-1, 1]:
		var s := Shot.new()
		s.setup(world, "mob", at + Vector2(dr * 0.8, -0.45), Vector2(dr * 0.2, 0.0), {"kind": "wave", "life": 70, "radius": 0.42})
		s.dmg = dmg
		s.kb = 0.3
		s.owner_mob = self
		world.add_shot(s)

func _t_dash() -> void:
	var d: Dictionary = cur["d"]
	v = move_to
	rush_left -= move_to.length()
	var h := world.hero
	if h and not rush_hit and rect().grow(0.1).intersects(h.rect()):
		if h.hurt(power(d), p.x - move_to.x * 3.0, float(d["kb"]), self) == Hero.HURT_TAKEN:
			rush_hit = true
	if rush_left <= 0.0 or wall != 0 or ceil_hit or on_ground:
		v *= 0.2
		_end_cast(d)

func _contact() -> void:
	var h := world.hero
	if h == null or push_cd > 0 or h.st == Hero.St.ROLL or h.st == Hero.St.DEAD or st == St.DEAD:
		return
	if bool(def.get("fly", false)):
		return
	if rect().intersects(h.rect()):
		var dir := 1.0 if h.p.x >= p.x else -1.0
		h.bump.x += dir * 0.11
		push_cd = 18
		threat = minf(50.0, threat + 15.0)

# ------------------------------------------------------------------ damage
## info: dmg, crit, dir, kb, breach, src, burn, bleed, freeze, item, force_break. Returns the damage dealt.
func take_hit(info: Dictionary) -> float:
	if st == St.DEAD or dead:
		return 0.0
	var dir := int(info.get("dir", 0))
	var src := String(info.get("src", "melee"))
	hurt_dir = dir
	if shield_up and stun_t <= 0 and frozen <= 0 and st != St.WINDUP and st != St.RECOVER and src != "aoe" and src != "parry" and dir == -facing:
		world.fx.clang(center() + Vector2(facing * hw, 0.0), dir)
		Sfx.play("clang")
		bump.x += dir * 0.05
		threat += 5.0
		if target == null:
			target = world.hero
		return 0.0
	var dmg := float(info["dmg"])
	hp -= dmg
	flash = 5
	threat += dmg
	threat_hold = K.ticks(1.7)
	unseen = 0
	if target == null and world.hero:
		target = world.hero
		if dir != 0 and facing == dir:
			_turn(-dir)
	sleeping = false
	var crit := bool(info.get("crit", false))
	world.fx.hit(self, dir, crit, src)
	world.fx.number(Vector2(p.x, p.y - hh - 0.2), dmg, crit)
	Sfx.play("hit_crit" if crit else "hit", 0.0, G.rng.randf_range(0.9, 1.12))
	if float(info.get("burn", 0.0)) > 0.0:
		burn = maxf(burn, float(info["burn"]))
	if float(info.get("bleed", 0.0)) > 0.0:
		bleed = minf(8.0, bleed + float(info["bleed"]))
	if int(info.get("freeze", 0)) > 0 and not boss:
		frozen = int(info["freeze"]) / (3 if elite else 1)
		if st == St.WINDUP:
			_interrupt()
	if hp <= 0.0:
		_die(dir, crit, info.get("item"))
		return dmg
	# breach builds only during a wind-up
	if st == St.WINDUP and not boss:
		var mul := 0.08 if elite else 1.0 - float(def.get("breach_res", 0.0))
		breach += dmg * (1.0 + float(info.get("breach", 0.0))) * mul / maxf(1.0, G.enemy_life_mul(tier)) 
		if breach >= 100.0 or bool(info.get("force_break", false)):
			_break()
	elif bool(info.get("force_break", false)) and not boss:
		_break()
	micro = mini(6, micro + 3)
	if not super_armour() and st != St.RUSH and st != St.LEAP:
		bump.x += dir * float(info.get("kb", 0.1)) * (1.0 - kb_res())
		if st == St.IDLE or st == St.RECOVER:
			ai_lock = maxi(ai_lock, 5)
	if (elite or boss) and not enraged and hp < max_hp * 0.55:
		_enrage()
	return dmg

func _break() -> void:
	breach = 0.0
	_interrupt()
	stun_t = K.ticks(1.4)
	world.slowmo(0.3, 18)
	world.fx.breach(self)
	world.add_shake(0.4)
	Sfx.play("breach")

func _enrage() -> void:
	enraged = true
	_interrupt()
	stun_t = 0
	ai_lock = K.ticks(1.0)
	world.fx.enrage(self)
	world.add_shake(0.5)
	Sfx.play("enrage")
	var h := world.hero
	if h and h.center().distance_to(center()) < 4.0:
		h.bump.x += signf(h.p.x - p.x) * 0.35
		h.bump.y = -0.1

func _die(dir: int, crit: bool, item = null) -> void:
	st = St.DEAD
	st_t = 0
	dead_t = 0
	tele_on = false
	hp = 0.0
	use_gravity = true
	collide_oneway = true
	fric_x = 0.88
	bump = Vector2(dir * (0.22 if crit else 0.14), -0.16)
	world.on_mob_died(self, dir, crit, item)

# ---- helpers for rigs
func stunned() -> bool:
	return stun_t > 0
