class_name HeroCombat extends RefCounted
## Weapons, skills, blocking and the healing phial. A strike is: charge (wind-up) -> release (hit) -> lock (recovery).
## Presses are buffered, strikes chain while the combo window is open, and a dodge roll cancels anything.

const BUFFER := 14           # 0.23 s input buffer
const COMBO_WINDOW := 34     # 0.57 s to continue a chain
const PARRY_WINDOW := 10     # 0.17 s after raising the shield
const DRINK_TICKS := 40      # 0.67 s
const KB := 0.3              # strike knock-back values are scaled to cells/tick of bump

var hero: Hero
var world: World
var slot := -1
var item = null
var d: Dictionary = {}
var s: Dictionary = {}
var idx := 0
var phase := 0               # 0 idle, 1 charge, 2 release / recovery
var t := 0
var charge_t := 0
var lock_t := 0
var active := 0
var combo_t := 0
var chain_slot := -1
var hit_set := {}
var last_roll_end := -9999
var swing_seq := 0
var release_tick := -9999
var blocking := false
var block_slot := -1
var block_t := 0
var parry_t := -9999         # world tick of the last parry
var reload_t := [0, 0]
var skill_cd := [0, 0]
var skill_cd_max := [1, 1]
var drink_t := 0
var drink_cd := 0
var last_crit := false
var aim := 0                 # -1 up, 0 level, 1 down (ranged)

func cancel() -> void:
	phase = 0
	active = 0
	blocking = false
	drink_t = 0
	hero.face_lock = false
	hero.move_scale = 1.0

func busy() -> bool:
	return phase != 0 or blocking or drink_t > 0

## 0..1 progress of the wind-up, then 1..2 through the recovery; the rig poses from this.
func strike_time() -> float:
	if phase == 1:
		return float(t) / maxf(1.0, charge_t)
	if phase == 2:
		return 1.0 + float(t) / maxf(1.0, lock_t)
	return 0.0

func pre_tick(free: bool) -> void:
	_reload()
	for i in 2:
		if skill_cd[i] > 0:
			skill_cd[i] -= 1
	if drink_cd > 0:
		drink_cd -= 1
	if combo_t > 0:
		combo_t -= 1
		if combo_t == 0 and phase == 0:
			idx = 0
			chain_slot = -1
	if free:
		_skills()
		_phial()
	_shield(free)
	if drink_t > 0:
		drink_t += 1
		hero.move_scale = 0.35
		if drink_t >= DRINK_TICKS:
			drink_t = 0
			drink_cd = 30
			hero.move_scale = 1.0
			G.phials -= 1
			G.heal(G.max_hp * 0.6)
			world.fx.heal(hero)
			Sfx.play("heal")
		return
	if free and not blocking and phase == 0:
		for sl in 2:
			var act := "attack" if sl == 0 else "attack2"
			var want := Inp.pressed(act, BUFFER) or (Inp.down(act) and sl == chain_slot and combo_t > 0)
			if want and G.weapons[sl] != null and _try_start(sl):
				Inp.consume(act)
				break
	match phase:
		1:
			t += 1
			hero.move_scale = 0.12 if hero.on_ground else 0.75
			if t >= charge_t:
				_release()
		2:
			t += 1
			if active > 0:
				_scan()
				active -= 1
			hero.move_scale = 0.3 if hero.on_ground else 0.8
			if t >= lock_t:
				_finish()

func post_tick() -> void:
	pass

func _try_start(sl: int) -> bool:
	var it = G.weapons[sl]
	var def: Dictionary = Items.def(it["id"])
	if def["kind"] == "shield":
		return false
	if def["kind"] == "bow" and int(it["ammo"]) <= 0:
		if Inp.pressed("attack" if sl == 0 else "attack2", 0):
			Sfx.play("empty")
		return false
	var strikes: Array = def["strikes"]
	if sl == chain_slot and combo_t > 0 and idx + 1 < strikes.size():
		idx += 1
	else:
		idx = 0
	slot = sl
	chain_slot = sl
	item = it
	d = def
	s = strikes[idx]
	charge_t = maxi(1, K.ticks(float(s["c"])))
	lock_t = maxi(3, K.ticks(float(s["l"])))
	phase = 1
	t = 0
	hit_set.clear()
	var dir := Inp.dir_x()
	if dir != 0:
		hero.facing = dir
	aim = Inp.dir_y() if def["kind"] == "bow" else 0
	hero.face_lock = true
	return true

func _release() -> void:
	phase = 2
	t = 0
	swing_seq += 1
	release_tick = world.tick
	if d["kind"] == "bow":
		_fire()
		return
	active = 3
	var lunge: float = float(s.get("lunge", 0.0))
	hero.v.x += hero.facing * lunge * (1.0 if hero.on_ground else 0.6)
	if not hero.on_ground and hero.v.y > 0.0:
		hero.v.y *= 0.3
	world.fx.swing(hero, s, d)
	Sfx.play("swing_heavy" if float(s["pw"]) >= 80.0 else "swing", 0.0, G.rng.randf_range(0.92, 1.1))
	_scan()

func _finish() -> void:
	phase = 0
	active = 0
	combo_t = COMBO_WINDOW
	hero.face_lock = false
	hero.move_scale = 1.0
	var strikes: Array = d["strikes"]
	if idx + 1 >= strikes.size():
		combo_t = 1          # chain is over; the next press starts a new one

func hit_rect() -> Rect2:
	var c := hero.center()
	var x0 := c.x - 0.45 * hero.facing
	var x1 := c.x + float(s["reach"]) * hero.facing
	var up: float = float(s.get("up", 0.0))
	var down: float = float(s.get("down", 0.0))
	return Rect2(minf(x0, x1), hero.p.y - hero.hh - up, absf(x1 - x0), hero.hh + up + down)

func _scan() -> void:
	var r := hit_rect()
	var hits := []
	for m: Mob in world.mobs:
		if m.targetable() and not hit_set.has(m.get_instance_id()) and r.intersects(m.rect()):
			hits.append(m)
	for m: Mob in hits:
		hit_set[m.get_instance_id()] = true
		_hit(m, hits.size())
	world.hit_props(r, hero.facing, float(s["pw"]))
	if s.get("quake", false) and active == 3 and hero.on_ground:
		world.fx.quake(hero.p + Vector2(hero.facing * 1.6, 0.0))

func is_crit(m: Mob, n_hits: int, dist: float = 0.0) -> bool:
	match String(d.get("crit", "none")):
		"finisher": return idx == (d["strikes"] as Array).size() - 1
		"backstab": return m.facing == hero.facing and m.turn_t <= 0
		"stunned": return m.stun_t > 0 or m.frozen > 0
		"multi": return n_hits >= 2
		"after_roll": return world.tick - last_roll_end <= 60
		"wounded": return m.hp < m.max_hp * 0.4
		"far": return dist >= 7.0
		"bleeding": return m.bleed > 0.0
		"always": return true
	return false

func damage_for(it: Dictionary, power: float, m: Mob, crit: bool, crit_mul: float) -> float:
	var base := power * G.rng.randf_range(0.9, 1.1)
	var mul := (1.0 + Items.level_bonus(it)) * G.hero_damage_mul(G.stat_tier_of(it))
	var bonus := 1.0
	if m and (m.burn > 0.0 or m.bleed > 0.0):
		bonus += Items.affix_sum(it, "vs_dot")
	if G.has_perk("frenzy") and G.hp < G.max_hp * 0.5:
		bonus += 0.3
	if G.has_perk("opener") and m and m.hp >= m.max_hp:
		bonus += 0.5
	var raw := base * mul * bonus
	if crit:
		raw *= 2.0 * (crit_mul + Items.affix_sum(it, "crit"))
	return maxf(1.0, round(raw))

func _hit(m: Mob, n_hits: int) -> void:
	var crit := is_crit(m, n_hits)
	last_crit = crit
	var dmg := damage_for(item, float(s["pw"]), m, crit, float(s.get("cm", 1.0)))
	var dealt := m.take_hit({"dmg": dmg, "crit": crit, "dir": hero.facing, "kb": float(s.get("kb", 0.1)) * KB * (1.4 if crit else 1.0),
		"breach": float(s.get("br", 0.0)) + Items.affix_sum(item, "breach"), "src": "melee",
		"burn": Items.affix_sum(item, "burn"), "bleed": Items.affix_sum(item, "bleed"), "item": item})
	if dealt <= 0.0:
		return
	G.rally_heal(dealt)
	world.hitstop(int(s.get("stop", 3)) + (3 if crit else 0) + (2 if m.hp <= 0.0 else 0))
	world.add_shake(float(s.get("shake", 0.1)) * (1.6 if crit else 1.0), Vector2(hero.facing, 0.0))
	Inp.rumble(0.25 if not crit else 0.6, 0.1)

# ---------------------------------------------------------------- ranged
func _fire() -> void:
	item["ammo"] = int(item["ammo"]) - 1
	reload_t[slot] = K.ticks(float(d["reload"])) * 2
	var sd: Dictionary = d["shot"]
	var ang := 0.0
	if aim < 0:
		ang = -0.5
	elif aim > 0 and not hero.on_ground:
		ang = 0.6
	var dirv := Vector2(hero.facing * cos(ang), sin(ang))
	var shot := Shot.new()
	shot.setup(world, "hero", hero.center() + Vector2(hero.facing * 0.5, -0.15), dirv * float(sd["speed"]), sd)
	shot.power = float(s["pw"])
	shot.crit_mul = float(s.get("cm", 1.0))
	shot.kb = float(s.get("kb", 0.05))
	shot.item = item
	shot.stop = int(s.get("stop", 2))
	shot.shake = float(s.get("shake", 0.05))
	shot.combat = self
	world.add_shot(shot)
	hero.v.x -= hero.facing * 0.03
	Sfx.play("bow", 0.0, G.rng.randf_range(0.95, 1.08))
	world.fx.muzzle(shot.p, dirv)
	G.inventory_changed.emit()

func _reload() -> void:
	for sl in 2:
		var it = G.weapons[sl]
		if it == null or it["kind"] != "bow":
			continue
		var def: Dictionary = Items.def(it["id"])
		if int(it["ammo"]) >= int(def["ammo"]):
			continue
		if reload_t[sl] > 0:
			reload_t[sl] -= 1
		else:
			it["ammo"] = int(it["ammo"]) + 1
			reload_t[sl] = K.ticks(float(def["reload"]))
			G.inventory_changed.emit()

## Called when a hero projectile connects.
func shot_hit(shot: Shot, m: Mob) -> float:
	var def: Dictionary = Items.def(shot.item["id"])
	var dist := absf(m.p.x - shot.origin.x)
	var save := d
	d = def
	var crit := is_crit(m, 1, dist)
	d = save
	var dmg := damage_for(shot.item, shot.power, m, crit, shot.crit_mul)
	var sd: Dictionary = def["shot"]
	var dealt := m.take_hit({"dmg": dmg, "crit": crit, "dir": (1 if shot.v.x >= 0.0 else -1), "kb": shot.kb * KB, "breach": 0.0, "src": "shot",
		"burn": Items.affix_sum(shot.item, "burn"), "bleed": Items.affix_sum(shot.item, "bleed") + float(sd.get("bleed", 0.0)), "item": shot.item})
	if dealt > 0.0:
		G.rally_heal(dealt)
		world.hitstop(shot.stop + (2 if crit else 0))
		world.add_shake(shot.shake * (1.6 if crit else 1.0), shot.v.normalized())
	return dealt

# ---------------------------------------------------------------- shield
func _shield(free: bool) -> void:
	var sl := -1
	for i in 2:
		if G.weapons[i] != null and G.weapons[i]["kind"] == "shield":
			sl = i
	if sl < 0:
		blocking = false
		return
	var act := "attack" if sl == 0 else "attack2"
	var held := free and Inp.down(act) and phase == 0 and hero.st == Hero.St.NORMAL
	if held and not blocking:
		blocking = true
		block_slot = sl
		block_t = 0
		Inp.consume(act)
		Sfx.play("shield_up")
	elif not held and blocking:
		blocking = false
		hero.face_lock = false
		hero.move_scale = 1.0
	if blocking:
		block_t += 1
		hero.face_lock = true
		hero.move_scale = 0.3

## Resolve an incoming hit against the shield. Returns the damage multiplier (0 when parried).
func incoming(from_x: float, src: Node) -> float:
	if not blocking:
		return 1.0
	var front := signf(from_x - hero.p.x) == float(hero.facing) or absf(from_x - hero.p.x) < 0.2
	if not front:
		return 1.0
	if block_t <= PARRY_WINDOW:
		parry_t = world.tick
		var it = G.weapons[block_slot]
		var def: Dictionary = Items.def(it["id"])
		var st: Dictionary = def["strikes"][0]
		world.fx.parry(hero)
		world.hitstop(8)
		world.slowmo(0.35, 14)
		world.add_shake(0.5, Vector2(hero.facing, 0))
		Sfx.play("parry")
		Inp.rumble(0.8, 0.15)
		if src is Mob and absf(src.p.x - hero.p.x) < 4.0:
			var dmg := damage_for(it, float(st["pw"]), src, true, float(st["cm"]))
			src.take_hit({"dmg": dmg, "crit": true, "dir": hero.facing, "kb": float(st["kb"]), "breach": 999.0, "src": "parry", "item": it, "force_break": true})
		return 0.0
	Sfx.play("block")
	world.fx.block(hero)
	hero.bump.x -= hero.facing * 0.08
	return 0.25

# ---------------------------------------------------------------- skills
func _skills() -> void:
	for i in 2:
		var it = G.skills[i]
		if it == null:
			continue
		var act := "skill1" if i == 0 else "skill2"
		if skill_cd[i] <= 0 and Inp.take(act, BUFFER):
			_cast(i, it)

func _cast(i: int, it: Dictionary) -> void:
	var def: Dictionary = Items.def(it["id"])
	var cd := float(def["cd"])
	if G.has_perk("focus"):
		cd *= 0.75
	skill_cd[i] = K.ticks(cd)
	skill_cd_max[i] = skill_cd[i]
	var pw := float(def["pw"])
	match String(it["id"]):
		"firepot":
			var shot := Shot.new()
			var sd := {"speed": 0.3, "grav": 0.012, "life": 120, "kind": "flask", "explode": float(def["radius"]), "burn": float(def["burn"])}
			shot.setup(world, "hero", hero.center() + Vector2(hero.facing * 0.4, -0.3), Vector2(hero.facing * 0.28, -0.2) + hero.v * 0.5, sd)
			shot.power = pw
			shot.item = it
			shot.combat = self
			shot.stop = 5
			shot.shake = 0.4
			world.add_shot(shot)
			Sfx.play("throw")
		"frost":
			world.fx.nova(hero.center(), float(def["radius"]), Color(0.6, 0.9, 1.0))
			Sfx.play("frost")
			world.add_shake(0.3)
			for m: Mob in world.mobs:
				if m.targetable() and m.center().distance_to(hero.center()) <= float(def["radius"]):
					m.take_hit({"dmg": damage_for(it, pw, m, false, 1.0), "crit": false, "dir": signi(int(signf(m.p.x - hero.p.x))), "kb": 0.05, "src": "aoe", "item": it, "freeze": K.ticks(float(def["freeze"]))})
		"blink":
			_blink(it, def)
		"thorns":
			world.add_trap(hero.p, float(def["radius"]), K.ticks(float(def["life"])), damage_for(it, pw, null, false, 1.0), it)
			Sfx.play("thorns")
	G.inventory_changed.emit()

func _blink(it: Dictionary, def: Dictionary) -> void:
	var from := hero.p
	var dist := float(def["dist"])
	var steps := int(dist / 0.25)
	var to := from
	for k in range(1, steps + 1):
		var q := from + Vector2(hero.facing * 0.25 * k, 0.0)
		if not hero.free_at(q, hero.hh):
			break
		to = q
	var x0 := minf(from.x, to.x) - 0.5
	var r := Rect2(x0, hero.p.y - hero.hh - 0.3, absf(to.x - from.x) + 1.0, hero.hh + 0.6)
	hero.p = to
	hero.pp = to
	hero.v.y = 0.0
	hero.invuln = maxi(hero.invuln, 18)
	world.fx.blink(from, to, hero)
	Sfx.play("blink")
	var any := false
	for m: Mob in world.mobs:
		if m.targetable() and r.intersects(m.rect()):
			any = true
			var dealt := m.take_hit({"dmg": damage_for(it, float(def["pw"]), m, true, 1.0), "crit": true, "dir": hero.facing, "kb": 0.15, "src": "skill", "item": it})
			G.rally_heal(dealt)
	if any:
		world.hitstop(6)
		world.add_shake(0.35, Vector2(hero.facing, 0))

# ---------------------------------------------------------------- phial
func _phial() -> void:
	if drink_t > 0 or drink_cd > 0 or phase != 0:
		return
	if Inp.take("heal", 6):
		if G.phials > 0 and G.hp < G.max_hp:
			drink_t = 1
			Sfx.play("drink")
		else:
			Sfx.play("empty")
