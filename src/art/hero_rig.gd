class_name HeroRig extends Rig
## Poses the hero's skeleton from the simulation state. Every pose is a target the rig eases towards, so states
## blend into each other; strikes are driven directly by the combat timeline so the blade lands on the hit frame.

var hero: Hero
var t := 0.0
var _swing_hold := 0.0
var _last_seq := -1
var _last_arc := [-90.0, 60.0]
var _thrust := false
var _dead_k := 0.0
var trail_on := false

func _init() -> void:
	super._init()
	configure({"scarf": 7, "head_kind": "hood"})

func _process(d: float) -> void:
	if hero == null:
		return
	t += d
	scale.x = float(hero.facing)
	position = hero.vis_off * K.CELL
	var k := _pose(d)
	pose.blend(target, 1.0 - exp(-d * k))
	flash_k = maxf(0.0, flash_k - d * 7.0)
	if hero.hurt_t < 4:
		flash_k = 1.0
	var blink := hero.invuln > 0 and hero.st != Hero.St.ROLL and hero.st != Hero.St.DEAD and hero.hurt_t < 60
	alpha = 0.45 if (blink and int(t * 20.0) % 2 == 0) else 1.0
	wind = -0.02 * hero.facing
	super._process(d)

func _weapon_for(slot: int) -> Dictionary:
	var it = G.weapons[slot] if slot >= 0 and slot < 2 else null
	if it == null:
		return {}
	var d: Dictionary = Items.def(it["id"])
	if d["kind"] == "melee":
		var b: Dictionary = d["blade"]
		return {"shape": b["shape"], "len": b["len"], "w": b["w"], "tint": d["tint"], "dual": b.get("dual", false)}
	if d["kind"] == "bow":
		return {"shape": "bow", "len": 15.0, "w": 1.5, "tint": d["tint"]}
	if d["kind"] == "shield":
		return {"shape": "shield", "len": 14.0, "w": 2.0, "tint": d["tint"]}
	return {}

func _melee_slot() -> int:
	for i in 2:
		var it = G.weapons[i]
		if it != null and Items.def(it["id"])["kind"] == "melee":
			return i
	return -1

## Builds `target` and returns the blend speed.
func _pose(d: float) -> float:
	var h := hero
	var cb: HeroCombat = h.combat
	var P := target
	var H0 := stand_hip()
	var k := 24.0
	P.roll = 0.0
	P.sq = h.squash
	string_to = Vector2.INF
	off_item = {}
	off_front = false
	var ms := _melee_slot()
	weapon = _weapon_for(ms) if ms >= 0 else {}
	var spd := absf(h.v.x) / K.RUN_SPEED
	var breath := sin(t * 2.4)
	# ---- base locomotion
	if h.st == Hero.St.DEAD:
		_dead_k = minf(1.0, _dead_k + d * 1.6)
		var e := _dead_k * _dead_k * (3.0 - 2.0 * _dead_k)
		P.hip = Vector2(-2.0 * e, lerpf(H0, -3.5, e))
		P.lean = lerpf(-0.3, -1.45, e)
		P.head = 0.3 * e
		P.foot_f = Vector2(6.0 + 4.0 * e, 0)
		P.foot_b = Vector2(2.0 + 5.0 * e, 0)
		P.hand_f = Vector2(-3.0 - 5.0 * e, 4.0 - 6.0 * e)
		P.hand_b = Vector2(-4.0 - 4.0 * e, 6.0 - 3.0 * e)
		P.wang = 2.9
		alpha = 1.0
		return 30.0
	_dead_k = 0.0
	match h.st:
		Hero.St.ROLL:
			var pr := float(h.st_t) / float(K.ROLL_TICKS)
			P.roll = pr * TAU * 1.0
			P.hip = Vector2(0, H0 + 6.5)
			P.lean = 0.95
			P.head = 0.5
			P.foot_f = Vector2(4.5, -5.0)
			P.foot_b = Vector2(1.5, -6.5)
			P.hand_f = Vector2(4.0, 6.0)
			P.hand_b = Vector2(2.0, 7.0)
			P.wang = 2.6
			P.sq = Vector2.ONE
			pose.set_from(P)
			pose.roll = P.roll
			return 60.0
		Hero.St.LADDER:
			var ph := h.run_phase * 5.0
			P.hip = Vector2(-1.5, H0 + 1.0)
			P.lean = 0.06
			P.head = -0.25
			P.foot_f = Vector2(2.5, -3.0 - sin(ph) * 3.0)
			P.foot_b = Vector2(0.5, -3.0 + sin(ph) * 3.0)
			P.hand_f = Vector2(4.0, -6.0 + sin(ph) * 3.5)
			P.hand_b = Vector2(3.0, -6.0 - sin(ph) * 3.5)
			P.wang = 2.2
			weapon = {}
			return 30.0
		Hero.St.MANTLE:
			var mk := clampf(float(h.st_t) / float(maxi(1, h.mantle_len)), 0.0, 1.0)
			if mk < 0.5:
				P.hip = Vector2(-1.0, H0 + 2.0)
				P.lean = 0.15
				P.foot_f = Vector2(1.0, -2.0)
				P.foot_b = Vector2(-2.5, -1.0)
				P.hand_f = Vector2(6.0, -9.0)
				P.hand_b = Vector2(5.0, -8.0)
			else:
				P.hip = Vector2(1.0, H0 + 5.0)
				P.lean = 0.55
				P.foot_f = Vector2(5.0, -5.0)
				P.foot_b = Vector2(-1.0, -1.0)
				P.hand_f = Vector2(6.0, 3.0)
				P.hand_b = Vector2(3.0, 5.0)
			P.head = -0.2
			P.wang = 2.4
			return 26.0
		Hero.St.POUND:
			P.hip = Vector2(0, H0 - 1.0)
			P.lean = 0.25
			P.head = 0.3
			P.foot_f = Vector2(-2.0, -9.0)
			P.foot_b = Vector2(-5.0, -6.0)
			P.hand_f = Vector2(3.0, 8.5)
			P.hand_b = Vector2(2.0, 8.0)
			P.wang = PI * 0.5
			return 40.0
	if h.on_ground:
		if spd > 0.12 and h.input_dir != 0 or spd > 0.35:
			var ph := h.run_phase * K.CELL / 62.0 * TAU
			var r := clampf(spd, 0.35, 1.15)
			P.foot_f = Vector2(sin(ph) * 9.5 * r, -maxf(0.0, cos(ph)) * 5.5 * r)
			P.foot_b = Vector2(sin(ph + PI) * 9.5 * r, -maxf(0.0, cos(ph + PI)) * 5.5 * r)
			P.hip = Vector2(1.0 * r, H0 + 1.2 + cos(ph * 2.0) * 1.1)
			P.lean = 0.30 * r
			P.head = -0.16 * r
			P.hand_f = Vector2(-sin(ph) * 5.0 - 2.0, 6.5 - absf(sin(ph)) * 1.5)
			P.hand_b = Vector2(sin(ph) * 5.5, 6.0 - absf(sin(ph)) * 1.5)
			P.wang = 2.75 + sin(ph) * 0.12
			k = 30.0
		else:
			P.hip = Vector2(0, H0 + 0.6 + breath * 0.45)
			P.lean = 0.05
			P.head = 0.02 + breath * 0.015
			P.foot_f = Vector2(3.5, 0)
			P.foot_b = Vector2(-3.0, 0)
			P.hand_f = Vector2(2.5, 8.6 + breath * 0.3)
			P.hand_b = Vector2(-2.0, 8.8 + breath * 0.3)
			P.wang = 1.05
			k = 16.0
		# landing crouch
		if h.land_t < 9:
			var lk := 1.0 - float(h.land_t) / 9.0
			P.hip.y += 3.5 * lk
			P.lean += 0.2 * lk
			P.hand_f += Vector2(1.0, 1.5) * lk
			k = 40.0
	else:
		var vy := clampf(h.v.y / 0.25, -1.0, 1.0)
		if vy < 0.0:
			var a := -vy
			P.hip = Vector2(0, H0)
			P.lean = 0.14
			P.head = -0.2
			P.foot_f = Vector2(4.0, -6.0 * a - 1.0)
			P.foot_b = Vector2(-3.5, -1.0)
			P.hand_f = Vector2(4.0, 2.0 - 4.0 * a)
			P.hand_b = Vector2(-5.0, 4.0)
			P.wang = 2.5
		else:
			P.hip = Vector2(0, H0)
			P.lean = -0.04 + 0.1 * vy
			P.head = 0.15 * vy
			P.foot_f = Vector2(2.5, -2.0 - 2.0 * vy)
			P.foot_b = Vector2(-4.0, -3.0 - 3.0 * vy)
			P.hand_f = Vector2(5.0, -2.0 - 4.0 * vy)
			P.hand_b = Vector2(-6.0, -1.0 - 4.0 * vy)
			P.wang = 2.1 - 0.3 * vy
		k = 22.0
	# ---- hurt flinch
	if h.hurt_t < 14:
		var hk := 1.0 - float(h.hurt_t) / 14.0
		P.lean -= 0.45 * hk
		P.head -= 0.3 * hk
		P.hand_f += Vector2(-4.0, -5.0) * hk
		P.hand_b += Vector2(-4.0, -4.0) * hk
		k = 40.0
	# ---- combat overlays
	if cb == null:
		return k
	if cb.drink_t > 0:
		var dk := clampf(float(cb.drink_t) / 10.0, 0.0, 1.0)
		P.hand_f = Vector2(3.5, -3.5) * dk + P.hand_f * (1.0 - dk)
		P.lean -= 0.16 * dk
		P.head -= 0.35 * dk
		weapon = {"shape": "bomb", "len": 3.0, "w": 2.0, "tint": Color(0.5, 1.0, 0.7)}
		P.wang = -1.2
		return 26.0
	if cb.blocking:
		off_item = _weapon_for(cb.block_slot)
		off_front = true
		P.hand_b = Vector2(7.5, 3.0)
		P.hand_f = Vector2(-3.0, 7.0)
		P.lean += 0.12
		P.hip.y += 1.2
		P.wang = 2.3
		return 34.0
	if cb.phase != 0:
		var kind: String = cb.d["kind"]
		var st := cb.strike_time()
		weapon = _weapon_for(cb.slot)
		if kind == "bow":
			var aim := float(cb.aim) * 0.6
			var ad := Vector2.from_angle(aim)
			var draw_k := clampf(st, 0.0, 1.0) if cb.phase == 1 else 0.0
			draw_k = draw_k * draw_k * (3.0 - 2.0 * draw_k)
			P.hand_f = ad * 9.5 + Vector2(0.0, 1.0)
			P.hand_b = ad * (7.0 - 9.0 * draw_k) + Vector2(0.0, 1.0)
			P.wang = aim
			P.lean = -0.06 - 0.06 * draw_k
			P.head = aim * 0.4
			if cb.phase == 1:
				string_to = j_sb + P.hand_b
			return 40.0
		if cb.s.get("thrust", false):
			_thrust = true
			if cb.phase == 1:
				var a := clampf(st, 0.0, 1.0)
				P.hand_f = Vector2(-5.0 * a, 2.5)
				P.hand_b = Vector2(5.0, 3.0)
				P.lean = -0.1 * a
				P.hip.x -= 1.5 * a
				P.wang = 0.0
				return 30.0
			var tr := clampf(float(cb.t) / 3.0, 0.0, 1.0)
			P.hand_f = Vector2(lerpf(2.0, 11.5, tr), 2.0)
			P.hand_b = Vector2(-5.0, 4.0)
			P.lean = 0.42
			P.hip.x += 3.0
			P.foot_f.x = maxf(P.foot_f.x, 8.0)
			P.foot_b.x = minf(P.foot_b.x, -6.0)
			P.wang = 0.0
			_swing_hold = 0.12
			return 90.0
		_thrust = false
		var arc: Array = cb.s.get("arc", [-90.0, 60.0])
		_last_arc = arc
		var a0 := deg_to_rad(float(arc[0]))
		var a1 := deg_to_rad(float(arc[1]))
		var sgn := signf(a1 - a0)
		var ang := a0
		if cb.phase == 1:
			var a := clampf(st, 0.0, 1.0)
			ang = a0 - sgn * 0.35 * a
			P.lean += -0.14 * a * sgn
			P.hip.x -= 1.0 * a
			k = 34.0
		else:
			var tr := clampf(float(cb.t) / 3.0, 0.0, 1.0)
			tr = 1.0 - (1.0 - tr) * (1.0 - tr)
			ang = lerpf(a0, a1 + sgn * 0.15, tr)
			P.lean += 0.34 * sgn if sgn > 0.0 else 0.18
			P.hip.x += 2.0
			P.foot_f.x = maxf(P.foot_f.x, 6.5)
			P.foot_b.x = minf(P.foot_b.x, -5.0)
			_swing_hold = 0.14
			k = 110.0
		P.hand_f = Vector2.from_angle(ang) * 8.5 + Vector2(1.0, 1.5)
		P.hand_b = Vector2(-4.0 - cos(ang) * 2.0, 5.0)
		P.wang = ang + sgn * 0.25
		P.head = clampf(-ang * 0.1, -0.2, 0.2)
		return k
	# follow-through after a strike before returning to the base pose
	if _swing_hold > 0.0:
		_swing_hold -= d
		if _thrust:
			P.hand_f = Vector2(9.0, 2.5)
			P.wang = 0.0
		else:
			var a1 := deg_to_rad(float(_last_arc[1]))
			P.hand_f = Vector2.from_angle(a1) * 8.0 + Vector2(1.0, 1.5)
			P.wang = a1 + 0.2 * signf(a1 - deg_to_rad(float(_last_arc[0])))
		P.lean += 0.15
		return 18.0
	return k
