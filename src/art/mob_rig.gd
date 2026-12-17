class_name MobRig extends Rig
## Enemy visuals. Humanoid creatures reuse the skeleton with their own proportions, heads and weapons;
## the moth, the root and the boss add their own parts. Poses follow the mob's state machine so that
## every attack shows its wind-up, release and recovery.

const LOOKS := {
	"husk": {"cfg": {"head_kind": "skull", "body": Color("5d6b58"), "body_d": Color("404b40"), "leg": Color("3b3f3a"), "leg_d": Color("2a2d2a"), "boot": Color("1d1f1d"),
			"sleeve": Color("6f7d68"), "sleeve_d": Color("48523f"), "skin": Color("cfc9b4"), "glove": Color("cfc9b4"), "eye": Color("ff8a3a"), "acc": Color("8a5a3a"), "acc_d": Color("5a3a26"),
			"hunch": 1.6, "skirt": 4.0, "w_sh": 6.5},
		"weapon": {"shape": "saber", "len": 13.0, "w": 2.2, "tint": Color(0.72, 0.62, 0.52)}, "idle_ang": 1.2},
	"stalker": {"cfg": {"head_kind": "skull", "thigh": 5.5, "shin": 6.0, "arm": 7.5, "fore": 8.0, "torso": 10.0, "head": 4.6, "body": Color("4d6a4a"), "body_d": Color("334a33"),
			"leg": Color("3c5139"), "leg_d": Color("28382a"), "boot": Color("1a241b"), "sleeve": Color("5c7d55"), "sleeve_d": Color("3a5238"), "skin": Color("b9c9a0"), "glove": Color("b9c9a0"),
			"eye": Color("d6ff4a"), "hunch": 4.0, "skirt": 1.0, "belt": false, "w_sh": 7.5, "w_arm": 3.2},
		"weapon": {"shape": "claw", "len": 4.5, "w": 1.0, "tint": Color(0.9, 0.9, 0.8)}, "idle_ang": 0.9, "lean": 0.55},
	"archer": {"cfg": {"head_kind": "mask", "body": Color("7a7684"), "body_d": Color("55525f"), "leg": Color("44424f"), "leg_d": Color("2f2e38"), "boot": Color("1e1d25"),
			"sleeve": Color("8f8b99"), "sleeve_d": Color("5d5a68"), "hood": Color("6a6675"), "hood_d": Color("4a4754"), "skin": Color("e6dfd0"), "glove": Color("3a3844"),
			"eye": Color("ff7a4a"), "acc": Color("b8553a"), "acc_d": Color("7a3626"), "skirt": 5.0, "scarf": 5},
		"weapon": {"shape": "bow", "len": 15.0, "w": 1.5, "tint": Color(0.7, 0.6, 0.5)}, "idle_ang": 0.3},
	"ram": {"cfg": {"head_kind": "helm", "thigh": 6.0, "shin": 6.5, "arm": 7.0, "fore": 7.0, "torso": 12.0, "head": 5.2, "w_leg": 5.0, "w_shin": 4.2, "w_arm": 4.6, "w_fore": 4.0,
			"w_sh": 12.0, "w_hip": 8.0, "body": Color("7a4a42"), "body_d": Color("56332f"), "leg": Color("4a3a3a"), "leg_d": Color("342828"), "boot": Color("201818"),
			"sleeve": Color("96584c"), "sleeve_d": Color("663a34"), "skin": Color("e0d2b0"), "glove": Color("3a2a2a"), "metal": Color("9a8f86"), "metal_d": Color("5e5650"),
			"eye": Color("ffd24a"), "horn": 4.5, "hunch": 3.5, "skirt": 2.0, "acc": Color("c9a24a"), "acc_d": Color("8a6a2a")},
		"weapon": {}, "idle_ang": 1.2, "lean": 0.3},
	"sapper": {"cfg": {"head_kind": "goggles", "thigh": 6.0, "shin": 6.0, "arm": 5.0, "fore": 5.0, "torso": 9.0, "head": 4.6, "body": Color("8a5a3a"), "body_d": Color("5e3c28"),
			"leg": Color("4a4038"), "leg_d": Color("332c27"), "boot": Color("1f1a17"), "sleeve": Color("a36a44"), "sleeve_d": Color("6e452c"), "skin": Color("d9b08a"), "glove": Color("3a302a"),
			"hood": Color("5a4a40"), "eye": Color("ffb03a"), "metal_d": Color("3a3a42"), "pack": true, "skirt": 2.0, "acc": Color("e0a03a"), "acc_d": Color("9a6a22")},
		"weapon": {"shape": "bomb", "len": 4.0, "w": 2.6, "tint": Color(0.3, 0.3, 0.35)}, "idle_ang": 0.6},
	"bulwark": {"cfg": {"head_kind": "helm", "thigh": 9.0, "shin": 9.0, "arm": 7.0, "fore": 7.0, "torso": 13.0, "head": 4.8, "w_leg": 4.4, "w_shin": 3.8, "w_arm": 4.0, "w_fore": 3.6,
			"w_sh": 10.0, "w_hip": 7.0, "body": Color("6c7890"), "body_d": Color("4a5468"), "leg": Color("505a70"), "leg_d": Color("373f52"), "boot": Color("242a38"),
			"sleeve": Color("8794ae"), "sleeve_d": Color("56617a"), "glove": Color("9aa6c0"), "metal": Color("aab6d0"), "metal_d": Color("66718a"), "eye": Color("ff5a4a"),
			"skirt": 4.0, "acc": Color("b84a4a"), "acc_d": Color("7a2e2e"), "cape": 5, "hood_d": Color("7a2e2e")},
		"weapon": {"shape": "club", "len": 14.0, "w": 4.0, "tint": Color(0.75, 0.78, 0.85)}, "off": {"shape": "tower", "len": 20.0, "w": 3.0, "tint": Color(0.62, 0.68, 0.82)}, "idle_ang": 1.3},
	"shade": {"cfg": {"head_kind": "mask", "thigh": 8.0, "shin": 9.0, "torso": 12.0, "body": Color("5a3f7a"), "body_d": Color("3c2a56"), "leg": Color("2e2244"), "leg_d": Color("20182f"),
			"boot": Color("150f20"), "sleeve": Color("6e4e96"), "sleeve_d": Color("453063"), "hood": Color("4a3368"), "hood_d": Color("30214a"), "skin": Color("f0e6ff"), "glove": Color("d8c8f0"),
			"eye": Color("c88aff"), "skirt": 9.0, "cape": 6, "belt": false, "w_sh": 6.0},
		"weapon": {"shape": "dagger", "len": 10.0, "w": 2.0, "tint": Color(0.85, 0.7, 1.0)}, "idle_ang": 0.9, "float": true},
	"boss": {"cfg": {"head_kind": "helm", "thigh": 9.0, "shin": 9.5, "arm": 8.5, "fore": 8.5, "torso": 15.0, "head": 5.6, "w_leg": 5.4, "w_shin": 4.6, "w_arm": 5.0, "w_fore": 4.4,
			"w_sh": 14.0, "w_hip": 9.0, "body": Color("6a5a8a"), "body_d": Color("463a62"), "leg": Color("3e3558"), "leg_d": Color("2a2440"), "boot": Color("1a1628"),
			"sleeve": Color("8a78b4"), "sleeve_d": Color("554878"), "glove": Color("c9b26a"), "metal": Color("c9b26a"), "metal_d": Color("86723a"), "skin": Color("e8d8a0"),
			"eye": Color("ff4a8a"), "horn": 0.0, "hunch": 2.0, "skirt": 6.0, "acc": Color("e0c46a"), "acc_d": Color("9a8236"), "cape": 7, "hood_d": Color("3a2a5a")},
		"weapon": {"shape": "maul", "len": 22.0, "w": 6.0, "tint": Color(0.95, 0.82, 0.45)}, "idle_ang": 1.25, "scale": 1.9},
}

var mob: Mob
var kind := "husk"
var look: Dictionary = {}
var t := 0.0
var walk_ph := 0.0
var _last_x := 0.0
var _rec_arc := false
var base_scale := 1.0
var idle_ang := 1.0
var base_lean := 0.0
var floaty := false
var custom := ""            # "moth" | "spitter"
var wing := 0.0
var mouth := 0.0
var aura: Color = Color(0, 0, 0, 0)

func setup(m: Mob) -> void:
	mob = m
	kind = String(m.def.get("rig", "husk"))
	if kind == "moth" or kind == "spitter":
		custom = kind
		c["eye"] = Color("9affd0") if kind == "moth" else Color("d8ff5a")
	else:
		look = LOOKS.get(kind, LOOKS["husk"])
		configure(look["cfg"])
		weapon = (look["weapon"] as Dictionary).duplicate()
		if look.has("off"):
			off_item = (look["off"] as Dictionary).duplicate()
			off_front = true
		idle_ang = float(look.get("idle_ang", 1.0))
		base_lean = float(look.get("lean", 0.0))
		floaty = bool(look.get("float", false))
		base_scale = float(look.get("scale", 1.0))
	if m.elite:
		base_scale *= 1.18
		aura = Color(1.0, 0.75, 0.2, 0.5)
	_last_x = m.p.x
	t = m.p.x * 0.37
	_target()
	pose.set_from(target)

func _process(d: float) -> void:
	if mob == null or not is_instance_valid(mob) or not is_visible_in_tree():
		return
	t += d
	scale = Vector2(float(mob.facing) * base_scale, base_scale)
	walk_ph += absf(mob.p.x - _last_x) * K.CELL / 30.0 * TAU / base_scale
	_last_x = mob.p.x
	flash_k = 1.0 if mob.flash > 0 else maxf(0.0, flash_k - d * 8.0)
	if mob.tele_on and int(t * 16.0) % 2 == 0:
		flash_k = maxf(flash_k, 0.45)
	tint = Color(0.55, 0.8, 1.25) if mob.frozen > 0 else (Color(1.25, 0.8, 0.75) if mob.enraged else Color.WHITE)
	alpha = 1.0
	if mob.st == Mob.St.DEAD:
		alpha = clampf(1.0 - float(mob.dead_t - 22) / 26.0, 0.0, 1.0)
	elif kind == "shade":
		alpha = 0.86
	if custom != "":
		wing += d * (38.0 if mob.st == Mob.St.DASH else 24.0)
		var want := 0.0
		if mob.st == Mob.St.WINDUP:
			want = mob.cast_progress()
		mouth = lerpf(mouth, want, 1.0 - exp(-d * 14.0))
		queue_redraw()
		glow.queue_redraw()
		return
	var k := _target()
	pose.blend(target, 1.0 - exp(-d * k))
	super._process(d)

func _target() -> float:
	var m := mob
	var P := target
	var H0 := stand_hip()
	var k := 16.0
	var breath := sin(t * 2.0)
	P.roll = 0.0
	P.sq = Vector2.ONE
	string_to = Vector2.INF
	var hover := (sin(t * 2.6) * 1.5 - 3.0) if floaty else 0.0
	# ---- base: idle or walk
	var moving := absf(m.v.x) > 0.004 and m.on_ground
	if moving and not floaty:
		var ph := walk_ph
		var r := clampf(absf(m.v.x) / 0.05, 0.5, 1.3)
		P.foot_f = Vector2(sin(ph) * 5.5 * r, -maxf(0.0, cos(ph)) * 3.0 * r)
		P.foot_b = Vector2(sin(ph + PI) * 5.5 * r, -maxf(0.0, cos(ph + PI)) * 3.0 * r)
		P.hip = Vector2(0.5, H0 + 1.0 + cos(ph * 2.0) * 0.7)
		P.lean = base_lean + 0.12 * r
		P.hand_f = Vector2(-sin(ph) * 2.5 + 2.0, 7.5)
		P.hand_b = Vector2(sin(ph) * 3.0 - 1.0, 7.5)
		k = 20.0
	else:
		P.foot_f = Vector2(3.0, 0)
		P.foot_b = Vector2(-3.0, 0)
		P.hip = Vector2(0, H0 + 0.8 + breath * 0.4 + hover)
		P.lean = base_lean + 0.04
		P.hand_f = Vector2(2.5, 8.0 + breath * 0.3)
		P.hand_b = Vector2(-1.5, 8.2 + breath * 0.3)
	if floaty:
		P.foot_f = Vector2(1.0, hover + 1.0)
		P.foot_b = Vector2(-2.0, hover + 2.0)
		P.lean = base_lean + clampf(m.v.x * 4.0 * m.facing, -0.3, 0.3)
	P.head = -P.lean * 0.5 + breath * 0.02
	P.wang = idle_ang
	if not off_item.is_empty():
		P.hand_b = Vector2(6.5, 4.0)
	if not m.on_ground and not floaty and m.st != Mob.St.LEAP:
		P.foot_f = Vector2(3.0, -3.0)
		P.foot_b = Vector2(-4.0, -2.0)
		P.hand_f = Vector2(4.0, 0.0)
		P.hand_b = Vector2(-5.0, 0.0)
	# ---- states
	match m.st:
		Mob.St.WINDUP:
			var a := m.cast_progress()
			var e := a * a * (3.0 - 2.0 * a)
			var typ: String = m.cur["d"]["type"] if not m.cur.is_empty() else "melee"
			_rec_arc = false
			match typ:
				"shoot":
					if kind == "archer":
						var aim := clampf((m.aim_at - m.center()).angle() if m.facing > 0 else (Vector2(-(m.aim_at.x - m.center().x), m.aim_at.y - m.center().y)).angle(), -0.9, 0.9)
						var ad := Vector2.from_angle(aim)
						P.hand_f = ad * 9.5 + Vector2(0, 1)
						P.hand_b = ad * (7.0 - 9.0 * e) + Vector2(0, 1)
						P.wang = aim
						P.lean = -0.08 * e
						string_to = j_sb + P.hand_b
					else:
						P.hand_f = Vector2(6.0, -2.0 - 3.0 * e)
						P.wang = -0.4
				"lob":
					P.hand_f = Vector2(-5.0 * e, -6.0 * e + 4.0 * (1.0 - e))
					P.wang = -1.9
					P.lean = base_lean - 0.2 * e
					P.hip.y += 1.5 * e
				"rush":
					P.hip.y += 3.0 * e
					P.lean = base_lean + 0.45 * e
					P.head = 0.35 * e
					P.foot_b = Vector2(-5.0 - sin(t * 18.0) * 2.5, 0)
					P.hand_f = Vector2(3.0, 7.0)
					P.hand_b = Vector2(-4.0, 6.0)
				"leap":
					P.hip.y += 4.5 * e
					P.lean = base_lean + 0.3 * e
					P.hand_f = Vector2(-3.0, 6.0)
					P.hand_b = Vector2(-5.0, 5.0)
				"blink":
					P.hand_f = Vector2(3.0, -8.0 * e)
					P.hand_b = Vector2(-3.0, -6.0 * e)
					P.wang = -1.4
					alpha = 0.86 - 0.6 * e
				_:
					P.hand_f = Vector2.from_angle(lerpf(idle_ang, -2.3, e)) * 8.0 + Vector2(1.0, 1.0)
					P.wang = lerpf(idle_ang, -2.5, e)
					P.lean = base_lean - 0.18 * e
					P.hip.x -= 1.5 * e
					P.hip.y += 1.0 * e
					_rec_arc = true
			k = 26.0
		Mob.St.RECOVER:
			var tr := clampf(float(m.st_t) / 4.0, 0.0, 1.0)
			tr = 1.0 - (1.0 - tr) * (1.0 - tr)
			if _rec_arc:
				var ang := lerpf(-2.3, 1.0, tr)
				P.hand_f = Vector2.from_angle(ang) * 8.5 + Vector2(1.0, 1.5)
				P.wang = ang + 0.25
				P.lean = base_lean + 0.35
				P.hip.x += 2.0
				P.foot_f.x = 6.5
				k = 90.0
			elif kind == "sapper":
				P.hand_f = Vector2(8.0, -1.0)
				P.wang = 0.3
				P.lean = base_lean + 0.25
				k = 60.0
			elif kind == "archer":
				P.hand_f = Vector2(9.0, 1.0)
				P.hand_b = Vector2(-3.0, 2.0)
				P.wang = 0.0
				k = 40.0
		Mob.St.RUSH:
			var ph := walk_ph * 0.7
			P.foot_f = Vector2(sin(ph) * 8.0, -maxf(0.0, cos(ph)) * 4.0)
			P.foot_b = Vector2(sin(ph + PI) * 8.0, -maxf(0.0, cos(ph + PI)) * 4.0)
			P.hip = Vector2(2.0, H0 + 3.0)
			P.lean = base_lean + 0.7
			P.head = 0.5
			P.hand_f = Vector2(-4.0, 5.0)
			P.hand_b = Vector2(-6.0, 4.0)
			k = 40.0
		Mob.St.LEAP:
			P.hip = Vector2(0, H0)
			P.lean = base_lean + 0.5
			P.foot_f = Vector2(-3.0, -4.0)
			P.foot_b = Vector2(-7.0, -3.0)
			P.hand_f = Vector2(8.0, 0.0)
			P.hand_b = Vector2(6.0, 2.0)
			P.wang = 0.2
			k = 40.0
		Mob.St.DEAD:
			var e := clampf(float(m.dead_t) / 18.0, 0.0, 1.0)
			e = e * e * (3.0 - 2.0 * e)
			P.hip = Vector2(-2.0 * e, lerpf(H0, -3.5, e))
			P.lean = lerpf(-0.3, -1.45, e)
			P.head = 0.3
			P.foot_f = Vector2(7.0, 0)
			P.foot_b = Vector2(3.0, 0)
			P.hand_f = Vector2(-6.0, -1.0)
			P.hand_b = Vector2(-6.0, 3.0)
			P.wang = 2.9
			k = 40.0
	if m.st != Mob.St.DEAD:
		if m.stun_t > 0:
			P.lean = base_lean + 0.35 + sin(t * 5.0) * 0.08
			P.head = 0.55
			P.hip.y += 2.0
			P.hand_f = Vector2(1.0, 9.0)
			P.hand_b = Vector2(-1.0, 9.0)
			P.wang = 1.5
			k = 18.0
		elif m.micro > 0:
			P.lean -= 0.3
			P.head -= 0.25
			P.hand_f += Vector2(-3.0, -3.0)
			k = 50.0
	return k

func _draw() -> void:
	if custom == "moth":
		_draw_moth()
	elif custom == "spitter":
		_draw_spitter()
	else:
		super._draw()

func draw_extra() -> void:
	if kind == "boss":
		# bell crown on the helm
		var r := float(c["head"])
		var tr := Transform2D(pose.lean + pose.head, j_head)
		poly(PackedVector2Array([tr * Vector2(-r * 1.1, -r * 0.5), tr * Vector2(-r * 0.6, -r * 2.2), tr * Vector2(r * 0.6, -r * 2.2), tr * Vector2(r * 1.1, -r * 0.5)]), col("metal"))
		ball(tr * Vector2(0, -r * 2.4), 1.6, col("metal_d"))
		flush()
		draw_line(tr * Vector2(-r * 0.9, -r * 0.6), tr * Vector2(r * 0.9, -r * 0.6), col("metal_d"), 1.4)
		draw_line(tr * Vector2(-r * 0.35, -r * 2.0), tr * Vector2(-r * 0.6, -r * 0.9), shade((c["metal"] as Color).lightened(0.4)), 1.0)

func draw_glow_extra() -> void:
	if aura.a > 0.0 and alpha > 0.5:
		var p := (j_hip + j_neck) * 0.5
		var pulse := 0.5 + 0.5 * sin(t * 4.0)
		glow.draw_circle(p, 13.0 + pulse * 2.0, Color(aura.r, aura.g, aura.b, 0.07))
		glow.draw_circle(p, 8.0 + pulse, Color(aura.r, aura.g, aura.b, 0.09))

# ------------------------------------------------------------------ custom creatures
func _draw_moth() -> void:
	var m := mob
	var cy := -float(m.hh) * K.CELL * 0.5
	var flap := sin(wing)
	var body := shade(Color("3b3550"))
	var wing_c := shade(Color("6a5a96"))
	var wing_d := shade(Color("453a66"))
	var tilt := clampf(m.v.y * 3.0, -0.5, 0.5) + (0.5 if m.st == Mob.St.DASH else 0.0)
	draw_set_transform(Vector2(0, cy), tilt, Vector2.ONE)
	# wings: two pairs, flapping by scaling their height
	for s: float in [-1.0, 1.0]:
		var wy := s * (3.0 + 8.0 * absf(flap))
		var back := s < 0.0
		poly(PackedVector2Array([Vector2(-1, 0), Vector2(-9, wy * 0.9 - 2.0), Vector2(-12, wy), Vector2(-5, wy * 1.2), Vector2(1, wy * 0.3)]), wing_d if back else wing_c)
	flush()
	cap(Vector2(-5, 0), Vector2(4, 0), 4.0, body)
	ball(Vector2(5.5, -0.5), 2.6, body)
	flush()
	draw_line(Vector2(-4, -1), Vector2(3, -1), shade(Color("5a5078")), 1.0)
	draw_line(Vector2(6, -2.5), Vector2(9, -5.5), OUT, 1.0)
	draw_line(Vector2(7, -2), Vector2(10.5, -3.5), OUT, 1.0)
	draw_rect(Rect2(Vector2(6.0, -1.5), Vector2(1.6, 1.6)), shade(c["eye"]))
	# tail lantern
	draw_circle(Vector2(-6.5, 0.5), 1.8, shade(Color("9affd0")))

func _draw_spitter() -> void:
	var sway := sin(t * 1.7) * 0.06
	var open := mouth
	var stem := shade(Color("3f6a3a"))
	var stem_d := shade(Color("2a4a2a"))
	var bulb := shade(Color("7a8f3a"))
	var bulb_d := shade(Color("55662a"))
	var lip := shade(Color("b84a6a"))
	# roots
	for i in 5:
		var a := -0.9 + i * 0.45
		cap(Vector2(0, -1), Vector2(sin(a) * 9.0, -0.5 - absf(cos(a)) * 1.5 + 2.0), 2.4, stem_d)
	flush()
	var top := Vector2(sin(sway) * 10.0, -15.0 - open * 2.0)
	cap(Vector2(0, -2), Vector2(top.x * 0.4, -8.0), 4.2, stem)
	cap(Vector2(top.x * 0.4, -8.0), top, 3.6, stem)
	# leaves
	poly(PackedVector2Array([Vector2(0, -6), Vector2(-9, -9), Vector2(-5, -4)]), stem_d)
	poly(PackedVector2Array([Vector2(1, -8), Vector2(9, -12), Vector2(6, -6)]), stem)
	flush()
	# bulb head with a hinged jaw
	var hd := top + Vector2(1.0, -4.0)
	var jaw := 0.15 + open * 0.75
	ball(hd, 6.2 + open * 0.8, bulb)
	flush()
	draw_circle(hd + Vector2(-1.5, 1.5), 4.6, bulb_d)
	var m0 := hd + Vector2(1.0, 0.5)
	draw_colored_polygon(PackedVector2Array([m0, m0 + Vector2.from_angle(-jaw) * 7.0, m0 + Vector2(7.5, 0.5), m0 + Vector2.from_angle(jaw) * 7.0]), shade(Color("2a0f1a")))
	draw_line(m0, m0 + Vector2.from_angle(-jaw) * 7.0, lip, 1.4)
	draw_line(m0, m0 + Vector2.from_angle(jaw) * 7.0, lip, 1.4)
	for i in 3:
		var tp := m0 + Vector2.from_angle(-jaw) * (2.5 + i * 1.8)
		draw_line(tp, tp + Vector2(0.3, 1.6), shade(Color("f0f0d0")), 1.0)
	draw_circle(hd + Vector2(-2.0, -3.0), 1.4, shade(Color("c8d86a")))
	draw_rect(Rect2(hd + Vector2(-0.5, -4.5), Vector2(1.6, 1.6)), shade(c["eye"]))

func _draw_glow() -> void:
	if custom == "moth":
		var cy := -float(mob.hh) * K.CELL * 0.5
		glow.draw_circle(Vector2(-6.5, cy + 0.5), 5.0, Color(0.6, 1.0, 0.8, 0.14 * alpha))
		glow.draw_circle(Vector2(-6.5, cy + 0.5), 2.5, Color(0.6, 1.0, 0.8, 0.3 * alpha))
	elif custom == "spitter":
		if mouth > 0.05:
			var top := Vector2(0.0, -19.0 - mouth * 2.0)
			glow.draw_circle(top + Vector2(5.0, 0.5), 3.0 + mouth * 3.0, Color(0.8, 1.0, 0.3, 0.2 * mouth))
	else:
		super._draw_glow()
