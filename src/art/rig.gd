class_name Rig extends Node2D
## Procedural pixel skeleton: two-bone IK limbs, layered outlines, cloth chains and weapons, all drawn each frame
## into the low-resolution world so every pose is animated by maths instead of fixed frames.
## Local space: origin at the feet, +x forward (the node is flipped for facing), y down, units are world pixels.

class Pose:
	var hip := Vector2(0, -15.2)
	var lean := 0.0
	var head := 0.0
	var foot_f := Vector2(3, 0)
	var foot_b := Vector2(-3, 0)
	var hand_f := Vector2(2, 9)      # relative to the shoulder
	var hand_b := Vector2(-2, 9)
	var wang := 0.9                  # weapon angle, 0 = forward, positive = down
	var roll := 0.0
	var sq := Vector2.ONE
	func blend(o: Pose, k: float) -> void:
		hip = hip.lerp(o.hip, k)
		lean = lerpf(lean, o.lean, k)
		head = lerpf(head, o.head, k)
		foot_f = foot_f.lerp(o.foot_f, k)
		foot_b = foot_b.lerp(o.foot_b, k)
		hand_f = hand_f.lerp(o.hand_f, k)
		hand_b = hand_b.lerp(o.hand_b, k)
		wang = lerp_angle(wang, o.wang, k)
		roll = o.roll
		sq = o.sq
	func set_from(o: Pose) -> void:
		blend(o, 1.0)

class Chain:
	var p := PackedVector2Array()
	var q := PackedVector2Array()
	var seg := 2.5
	func _init(n: int, seg_: float) -> void:
		seg = seg_
		p.resize(n)
		q.resize(n)
	func reset(at: Vector2) -> void:
		for i in p.size():
			p[i] = at + Vector2(0, i * seg)
			q[i] = p[i]
	func step(anchor: Vector2, grav: Vector2, damp: float) -> void:
		if anchor.distance_squared_to(p[0]) > 3600.0:
			reset(anchor)
		p[0] = anchor
		for i in range(1, p.size()):
			var v := (p[i] - q[i]) * damp
			q[i] = p[i]
			p[i] += v + grav
		for _it in 2:
			for i in range(1, p.size()):
				var d := p[i] - p[i - 1]
				var l := d.length()
				if l > 0.001:
					p[i] = p[i - 1] + d * (seg / l)

const OUT := Color("0a0b16")

var c := {
	"thigh": 8.0, "shin": 8.0, "arm": 6.0, "fore": 6.0, "torso": 11.0, "neck": 1.0, "head": 4.4,
	"w_leg": 3.6, "w_shin": 3.0, "w_arm": 3.0, "w_fore": 2.6, "w_sh": 7.0, "w_hip": 5.4,
	"body": Color("e4dccb"), "body_d": Color("a9a3a8"), "leg": Color("3d3f5c"), "leg_d": Color("2a2b42"), "boot": Color("191a2c"),
	"sleeve": Color("f2ecdf"), "sleeve_d": Color("8f8a96"), "glove": Color("4a3a36"), "skin": Color("d9b27a"),
	"hood": Color("ece5d6"), "hood_d": Color("aaa4ac"), "face": Color("0d0e1c"), "eye": Color("7ff6ff"),
	"acc": Color("ff9f2e"), "acc_d": Color("c9601f"), "metal": Color("b9c4dc"), "metal_d": Color("6b7592"),
	"head_kind": "hood", "cape": 0, "scarf": 0, "skirt": 3.0, "hunch": 0.0, "horn": 0.0, "pack": false, "belt": true,
}
var pose := Pose.new()
var target := Pose.new()
var flash_k := 0.0
var tint := Color.WHITE
var alpha := 1.0
var weapon := {}                 # {"shape", "len", "w", "tint"}
var off_item := {}               # shield or bow drawn with the back hand
var off_front := false           # draw the off-hand item in front of the body
var string_to := Vector2.INF     # bow string pulled to this point (rig space)
var glow: Node2D
var scarf: Chain
var cape: Chain
var wind := 0.0
var _acc := 0.0
var xf := Transform2D()
# solved joints (rig space)
var j_hip: Vector2
var j_neck: Vector2
var j_head: Vector2
var j_sf: Vector2
var j_sb: Vector2
var j_ef: Vector2
var j_eb: Vector2
var j_hf: Vector2
var j_hb: Vector2
var j_kf: Vector2
var j_kb: Vector2
var j_ff: Vector2
var j_fb: Vector2
var _cmds: Array = []

func _init() -> void:
	material = LevelView.soft_mat(0.34)
	glow = Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	glow.material = m
	glow.z_index = 1
	add_child(glow)
	glow.draw.connect(_draw_glow)

func configure(over: Dictionary) -> void:
	for k in over:
		c[k] = over[k]
	if int(c["scarf"]) > 0:
		scarf = Chain.new(int(c["scarf"]), 2.6)
	if int(c["cape"]) > 0:
		cape = Chain.new(int(c["cape"]), 3.0)

func stand_hip() -> float:
	return -(float(c["thigh"]) + float(c["shin"])) + 0.9

# ------------------------------------------------------------------ solve
static func ik(a: Vector2, t: Vector2, l1: float, l2: float, s: float) -> Array:
	var d := t - a
	var dist := clampf(d.length(), absf(l1 - l2) + 0.05, l1 + l2 - 0.05)
	var base := d.angle()
	var ca := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var j := a + Vector2.from_angle(base + s * acos(ca)) * l1
	return [j, a + Vector2.from_angle(base) * dist]

func solve() -> void:
	var up := Vector2(sin(pose.lean), -cos(pose.lean))
	var fw := Vector2(up.y, -up.x) * -1.0
	j_hip = pose.hip
	j_neck = j_hip + up * float(c["torso"]) + fw * float(c["hunch"])
	var hu := Vector2(sin(pose.lean + pose.head), -cos(pose.lean + pose.head))
	j_head = j_neck + hu * (float(c["neck"]) + float(c["head"]) * 0.85) + fw * float(c["hunch"]) * 0.6
	j_sf = j_neck - up * 1.6 + fw * 0.8
	j_sb = j_neck - up * 1.6 - fw * 1.2
	var r: Array = ik(j_sf, j_sf + pose.hand_f, float(c["arm"]), float(c["fore"]), 1.0)
	j_ef = r[0]; j_hf = r[1]
	r = ik(j_sb, j_sb + pose.hand_b, float(c["arm"]), float(c["fore"]), 1.0)
	j_eb = r[0]; j_hb = r[1]
	var hf := j_hip + Vector2(1.0, 0.5)
	var hb := j_hip + Vector2(-1.0, 0.5)
	r = ik(hf, pose.foot_f + Vector2(0, -1.4), float(c["thigh"]), float(c["shin"]), -1.0)
	j_kf = r[0]; j_ff = r[1]
	r = ik(hb, pose.foot_b + Vector2(0, -1.4), float(c["thigh"]), float(c["shin"]), -1.0)
	j_kb = r[0]; j_fb = r[1]
	var pivot := Vector2(0, stand_hip() * 0.55)
	xf = Transform2D(0.0, pose.sq, 0.0, Vector2.ZERO) * Transform2D(0.0, pivot) * Transform2D(pose.roll, Vector2.ZERO) * Transform2D(0.0, -pivot)

func _process(d: float) -> void:
	if not is_visible_in_tree():
		return
	_acc = minf(_acc + d, 0.1)
	while _acc >= 1.0 / 60.0:
		_acc -= 1.0 / 60.0
		_cloth()
	queue_redraw()
	glow.queue_redraw()

func _cloth() -> void:
	if scarf == null and cape == null:
		return
	var g := global_transform * xf
	var t := Time.get_ticks_msec() * 0.001
	var w := Vector2(wind + sin(t * 3.1 + position.x * 0.01) * 0.05, 0.0)
	if scarf:
		scarf.step(g * (j_neck + Vector2(-1.5, 0.5)), Vector2(0, 0.10) + w + Vector2(sin(t * 7.0) * 0.03, cos(t * 5.3) * 0.03), 0.90)
	if cape:
		cape.step(g * (j_neck + Vector2(-2.0, 1.0)), Vector2(0, 0.16) + w * 0.6, 0.86)

# ------------------------------------------------------------------ draw helpers
func col(k: String) -> Color:
	return shade(c[k])

func shade(cl: Color) -> Color:
	var o := Color(cl.r * tint.r, cl.g * tint.g, cl.b * tint.b, alpha)
	if flash_k > 0.0:
		o = o.lerp(Color(1, 1, 1, alpha), flash_k)
	return o

func cap(a: Vector2, b: Vector2, w: float, cl: Color) -> void:
	_cmds.append([0, a, b, w, cl])

func ball(p: Vector2, r: float, cl: Color) -> void:
	_cmds.append([1, p, r, cl])

func poly(pts: PackedVector2Array, cl: Color) -> void:
	if Geometry2D.triangulate_polygon(pts).is_empty():
		pts = Geometry2D.convex_hull(pts)
		if pts.size() > 3:
			pts.remove_at(pts.size() - 1)
		if pts.size() < 3 or Geometry2D.triangulate_polygon(pts).is_empty():
			return
	_cmds.append([2, pts, cl])

func flush(outline: bool = true) -> void:
	if outline:
		var oc := Color(OUT.r, OUT.g, OUT.b, alpha)
		if flash_k > 0.6:
			oc = oc.lerp(Color(1, 1, 1, alpha), 0.35)
		for m: Array in _cmds:
			match int(m[0]):
				0:
					var w: float = m[3]
					draw_line(m[1], m[2], oc, w + 2.0)
					draw_circle(m[1], w * 0.5 + 1.0, oc)
					draw_circle(m[2], w * 0.5 + 1.0, oc)
				1:
					draw_circle(m[1], float(m[2]) + 1.0, oc)
				2:
					var pts: PackedVector2Array = m[1]
					draw_colored_polygon(pts, oc)
					var cl := pts.duplicate()
					cl.append(pts[0])
					draw_polyline(cl, oc, 2.0)
	for m: Array in _cmds:
		match int(m[0]):
			0:
				var w: float = m[3]
				draw_line(m[1], m[2], m[4], w)
				draw_circle(m[1], w * 0.5, m[4])
				draw_circle(m[2], w * 0.5, m[4])
			1:
				draw_circle(m[1], m[2], m[3])
			2:
				draw_colored_polygon(m[1], m[2])
	_cmds.clear()

func ribbon(ch: Chain, w0: float, w1: float, ca: Color, cb: Color) -> void:
	var inv := (global_transform * xf).affine_inverse()
	var n := ch.p.size()
	var l := PackedVector2Array()
	var r := PackedVector2Array()
	var pts := PackedVector2Array()
	for i in n:
		pts.append(inv * ch.p[i])
	for i in n:
		var d := (pts[mini(n - 1, i + 1)] - pts[maxi(0, i - 1)]).normalized()
		var nn := Vector2(-d.y, d.x)
		var w := lerpf(w0, w1, float(i) / float(n - 1)) * 0.5
		l.append(pts[i] + nn * w)
		r.append(pts[i] - nn * w)
	for i in n - 1:
		var quad := PackedVector2Array([l[i], l[i + 1], r[i + 1], r[i]])
		if Geometry2D.triangulate_polygon(quad).is_empty():
			continue
		_cmds.append([2, quad, ca if i % 2 == 0 else cb])

# ------------------------------------------------------------------ draw
func _draw() -> void:
	solve()
	draw_set_transform_matrix(xf)
	var dark := 1.0
	# ---- behind: cape, back arm, back leg
	if cape:
		ribbon(cape, float(c["w_sh"]) + 1.0, float(c["w_sh"]) + 4.0, col("hood_d"), col("hood_d").darkened(0.12))
	if scarf:
		ribbon(scarf, 3.2, 1.6, col("acc"), col("acc_d"))
	flush()
	if not off_item.is_empty() and not off_front:
		draw_item(off_item, j_hb, pose.wang + 0.2, true)
	cap(j_sb, j_eb, float(c["w_arm"]), col("sleeve_d"))
	cap(j_eb, j_hb, float(c["w_fore"]), col("sleeve_d"))
	ball(j_hb, 1.5, col("glove").darkened(0.25))
	leg(j_hip + Vector2(-1.0, 0.5), j_kb, j_fb, pose.foot_b, col("leg_d"), col("boot").darkened(0.2))
	flush()
	# ---- body
	var up := (j_neck - j_hip).normalized()
	var sd := Vector2(-up.y, up.x)
	var sh := float(c["w_sh"]) * 0.5
	var hp := float(c["w_hip"]) * 0.5
	var sk := float(c["skirt"])
	leg(j_hip + Vector2(1.0, 0.5), j_kf, j_ff, pose.foot_f, col("leg"), col("boot"))
	var torso := PackedVector2Array([j_neck - sd * sh - up * 0.5, j_neck + sd * sh - up * 0.5, j_hip + sd * (hp + 0.3), j_hip + sd * (hp + 1.0) - up * sk,
		j_hip - sd * (hp + 1.0) - up * sk, j_hip - sd * (hp + 0.3)])
	poly(torso, col("body"))
	if c["pack"]:
		cap(j_neck - sd * (sh + 1.0) - up * 3.0, j_hip - sd * (hp + 1.5) + up * 2.0, 3.6, col("leg_d"))
	flush()
	# torso shading and belt
	draw_colored_polygon(PackedVector2Array([j_neck - sd * sh - up * 0.5, j_neck - sd * (sh - 2.2) - up * 0.5, j_hip - sd * (hp - 1.6) - up * sk, j_hip - sd * (hp + 1.0) - up * sk]), col("body_d"))
	if c["belt"]:
		draw_line(j_hip - sd * (hp + 0.3) + up * 0.6, j_hip + sd * (hp + 0.3) + up * 0.6, col("acc_d"), 1.4)
		draw_rect(Rect2(j_hip + sd * 0.4 + up * 1.3 - Vector2(0.9, 0.0), Vector2(1.8, 1.6)), col("acc"))
	draw_head()
	# ---- front: weapon, front arm, off-hand item when raised
	if not weapon.is_empty():
		draw_item(weapon, j_hf, pose.wang, false)
	cap(j_sf, j_ef, float(c["w_arm"]), col("sleeve"))
	cap(j_ef, j_hf, float(c["w_fore"]), col("sleeve"))
	ball(j_hf, 1.6, col("glove"))
	flush()
	if not off_item.is_empty() and off_front:
		draw_item(off_item, j_hb, 0.0, false)
	draw_extra()

func leg(h: Vector2, k: Vector2, a: Vector2, foot: Vector2, cl: Color, boot: Color) -> void:
	cap(h, k, float(c["w_leg"]), cl)
	cap(k, a, float(c["w_shin"]), cl)
	var lift := clampf(-foot.y / 5.0, 0.0, 1.0)
	var toe := a + Vector2(3.0, 1.2).rotated(lift * 0.7)
	cap(a + Vector2(-0.3, 0.9), toe, 2.2, boot)

func draw_head() -> void:
	var r := float(c["head"])
	var ang := pose.lean + pose.head
	var t := Transform2D(ang, j_head)
	match String(c["head_kind"]):
		"hood":
			ball(j_head, r, col("hood"))
			poly(PackedVector2Array([t * Vector2(-r * 0.6, -r * 0.95), t * Vector2(-r * 1.75, -r * 0.1), t * Vector2(-r * 0.7, r * 0.9)]), col("hood"))
			flush()
			draw_circle(t * Vector2(-r * 0.45, r * 0.25), r * 0.7, col("hood_d"))
			draw_circle(t * Vector2(r * 0.38, r * 0.18), r * 0.66, col("face"))
			draw_rect(Rect2(t * Vector2(r * 0.42, -r * 0.12) - Vector2(0.9, 0.7), Vector2(1.9, 1.5)), shade(c["eye"]))
			draw_line(t * Vector2(-r * 0.5, -r * 0.92), t * Vector2(r * 0.5, -r * 0.88), col("sleeve"), 1.0)
		"skull":
			ball(j_head, r, col("skin"))
			poly(PackedVector2Array([t * Vector2(-r * 0.1, r * 0.5), t * Vector2(r * 0.95, r * 0.5), t * Vector2(r * 0.8, r * 1.35), t * Vector2(0.0, r * 1.3)]), col("skin"))
			flush()
			draw_circle(t * Vector2(-r * 0.3, r * 0.3), r * 0.6, shade((c["skin"] as Color).darkened(0.25)))
			draw_circle(t * Vector2(r * 0.42, -r * 0.05), r * 0.36, col("face"))
			draw_rect(Rect2(t * Vector2(r * 0.42, -r * 0.05) - Vector2(0.6, 0.6), Vector2(1.3, 1.3)), shade(c["eye"]))
			draw_line(t * Vector2(r * 0.25, r * 0.85), t * Vector2(r * 0.9, r * 0.85), col("face"), 1.0)
		"helm":
			ball(j_head, r, col("metal"))
			poly(PackedVector2Array([t * Vector2(-r, -r * 0.1), t * Vector2(r * 1.05, -r * 0.1), t * Vector2(r * 0.9, r * 1.15), t * Vector2(-r * 0.9, r * 1.0)]), col("metal_d"))
			var hn := float(c["horn"])
			if hn > 0.0:
				cap(t * Vector2(r * 0.2, -r * 0.7), t * Vector2(r * 0.9 + hn, -r * 1.3 - hn * 0.3), 2.2, col("skin"))
				cap(t * Vector2(-r * 0.5, -r * 0.7), t * Vector2(-r * 0.2 + hn * 0.7, -r * 1.5 - hn * 0.4), 2.0, shade((c["skin"] as Color).darkened(0.3)))
			flush()
			draw_line(t * Vector2(-r * 0.6, -r * 0.75), t * Vector2(r * 0.5, -r * 0.8), shade((c["metal"] as Color).lightened(0.35)), 1.0)
			draw_line(t * Vector2(r * 0.05, r * 0.25), t * Vector2(r * 1.0, r * 0.25), col("face"), 1.6)
			draw_rect(Rect2(t * Vector2(r * 0.55, r * 0.25) - Vector2(0.7, 0.6), Vector2(1.5, 1.2)), shade(c["eye"]))
		"mask":
			ball(j_head, r, col("hood"))
			poly(PackedVector2Array([t * Vector2(-r * 0.9, -r * 0.6), t * Vector2(0.0, -r * 1.9), t * Vector2(r * 0.7, -r * 0.7)]), col("hood"))
			flush()
			draw_colored_polygon(PackedVector2Array([t * Vector2(r * 0.0, -r * 0.55), t * Vector2(r * 1.0, -r * 0.35), t * Vector2(r * 0.75, r * 0.95), t * Vector2(r * 0.1, r * 0.7)]), col("skin"))
			draw_line(t * Vector2(r * 0.3, -r * 0.05), t * Vector2(r * 0.9, r * 0.05), col("face"), 1.2)
			draw_rect(Rect2(t * Vector2(r * 0.6, 0.0) - Vector2(0.6, 0.6), Vector2(1.2, 1.2)), shade(c["eye"]))
		"goggles":
			ball(j_head, r, col("skin"))
			poly(PackedVector2Array([t * Vector2(-r * 1.05, -r * 0.2), t * Vector2(-r * 0.5, -r * 1.15), t * Vector2(r * 0.7, -r * 1.1), t * Vector2(r * 1.0, -r * 0.25)]), col("hood"))
			flush()
			draw_circle(t * Vector2(r * 0.45, r * 0.05), r * 0.48, col("metal_d"))
			draw_circle(t * Vector2(r * 0.45, r * 0.05), r * 0.28, shade(c["eye"]))
			draw_line(t * Vector2(-r * 0.9, r * 0.05), t * Vector2(r * 0.1, r * 0.05), col("leg_d"), 1.0)
		_:
			ball(j_head, r, col("skin"))
			flush()

## Overridden by creatures that add parts.
func draw_extra() -> void:
	pass

func _draw_glow() -> void:
	if alpha <= 0.05:
		return
	var e: Color = c["eye"]
	glow.draw_set_transform_matrix(xf)
	var ang := pose.lean + pose.head
	var p := Transform2D(ang, j_head) * Vector2(float(c["head"]) * 0.42, -float(c["head"]) * 0.1)
	glow.draw_circle(p, 3.0, Color(e.r, e.g, e.b, 0.16 * alpha))
	glow.draw_circle(p, 1.6, Color(e.r, e.g, e.b, 0.3 * alpha))
	draw_glow_extra()

func draw_glow_extra() -> void:
	pass

# ------------------------------------------------------------------ weapons
func draw_item(it: Dictionary, hand: Vector2, ang: float, behind: bool) -> void:
	var d := Vector2.from_angle(ang)
	var n := Vector2(-d.y, d.x)
	var ln: float = float(it.get("len", 14.0))
	var w: float = float(it.get("w", 2.0))
	var tc: Color = it.get("tint", Color(0.8, 0.86, 0.95))
	var steel := shade(tc)
	var steel_d := shade(tc.darkened(0.35))
	var wood := shade(Color("6b4a35"))
	var dim := 0.75 if behind else 1.0
	steel = Color(steel.r * dim, steel.g * dim, steel.b * dim, steel.a)
	match String(it.get("shape", "saber")):
		"saber":
			cap(hand - d * 2.5, hand + d * 1.0, 1.6, wood)
			cap(hand + d * 1.5 - n * 2.4, hand + d * 1.5 + n * 2.4, 1.4, col("acc_d"))
			poly(PackedVector2Array([hand + d * 2.0 - n * w * 0.5, hand + d * (ln * 0.7) - n * (w * 0.5 + 1.2), hand + d * ln - n * 2.4, hand + d * (ln * 0.75) + n * w * 0.4, hand + d * 2.0 + n * w * 0.5]), steel)
			flush()
			draw_line(hand + d * 2.5 - n * (w * 0.5 - 0.3), hand + d * (ln * 0.72) - n * (w * 0.5 + 0.9), shade(tc.lightened(0.5)), 1.0)
		"dagger", "needle":
			cap(hand - d * 2.0, hand + d * 0.8, 1.5, wood)
			cap(hand + d * 1.2 - n * 1.8, hand + d * 1.2 + n * 1.8, 1.2, col("acc_d"))
			poly(PackedVector2Array([hand + d * 1.6 - n * w * 0.5, hand + d * ln, hand + d * 1.6 + n * w * 0.5]), steel)
			flush()
			draw_line(hand + d * 2.0, hand + d * (ln - 1.0), shade(tc.lightened(0.5)), 1.0)
			if it.get("dual", false):
				var h2 := j_hb
				var d2 := Vector2.from_angle(ang + 0.5)
				draw_line(h2, h2 + d2 * ln, OUT, 3.0)
				draw_line(h2 + d2, h2 + d2 * (ln - 1.0), steel_d, 1.4)
		"cleaver":
			cap(hand - d * 3.0, hand + d * 1.5, 1.8, wood)
			poly(PackedVector2Array([hand + d * 2.0 - n * 1.0, hand + d * ln - n * 1.0, hand + d * (ln + 1.5) + n * (w * 0.4), hand + d * (ln - 1.0) + n * w, hand + d * 3.0 + n * (w * 0.8), hand + d * 2.0 + n * 1.0]), steel)
			flush()
			draw_line(hand + d * 3.0 + n * (w * 0.75), hand + d * (ln - 1.0) + n * (w * 0.95), shade(tc.lightened(0.5)), 1.0)
		"maul":
			cap(hand - d * 4.0, hand + d * ln, 1.8, wood)
			var hc := hand + d * ln
			poly(PackedVector2Array([hc - d * 3.0 - n * w, hc + d * 3.0 - n * (w + 0.5), hc + d * 3.0 + n * (w + 0.5), hc - d * 3.0 + n * w]), steel_d)
			flush()
			draw_line(hc - d * 2.5 - n * (w - 0.8), hc + d * 2.5 - n * (w - 0.5), steel, 1.4)
			draw_line(hc - d * 3.0 - n * w, hc - d * 3.0 + n * w, shade(tc.lightened(0.3)), 1.0)
		"pike":
			cap(hand - d * 8.0, hand + d * (ln - 5.0), 1.5, wood)
			poly(PackedVector2Array([hand + d * (ln - 6.0) - n * 1.8, hand + d * ln, hand + d * (ln - 6.0) + n * 1.8]), steel)
			cap(hand + d * (ln - 7.0) - n * 2.0, hand + d * (ln - 7.0) + n * 2.0, 1.2, col("acc"))
			flush()
		"club":
			cap(hand - d * 2.0, hand + d * (ln * 0.5), 1.8, wood)
			cap(hand + d * (ln * 0.5), hand + d * ln, w, shade(Color("5a4636")))
			flush()
			draw_rect(Rect2(hand + d * (ln * 0.8) - Vector2(0.6, 0.6), Vector2(1.2, 1.2)), steel)
		"claw":
			for k in 3:
				var dd := Vector2.from_angle(ang - 0.35 + k * 0.35)
				cap(hand, hand + dd * ln, 1.2, steel)
			flush()
		"bomb":
			ball(hand + d * 2.5, w, shade(Color("2a2a33")))
			flush()
			draw_rect(Rect2(hand + d * 2.5 + Vector2(-0.5, -w - 1.5), Vector2(1.2, 1.6)), shade(Color("ffb14a")))
		"staff":
			cap(hand - d * 6.0, hand + d * ln, 1.5, wood)
			ball(hand + d * (ln + 1.0), 2.0, shade(c["eye"]))
			flush()
		"bow":
			var top := hand - n * ln * 0.5 - d * 2.5
			var bot := hand + n * ln * 0.5 - d * 2.5
			var mid := hand + d * 1.5
			cap(top, hand - n * ln * 0.22 + d * 1.2, 1.4, wood)
			cap(hand - n * ln * 0.22 + d * 1.2, mid, 1.6, wood)
			cap(mid, hand + n * ln * 0.22 + d * 1.2, 1.6, wood)
			cap(hand + n * ln * 0.22 + d * 1.2, bot, 1.4, wood)
			flush()
			var sc := shade(Color(0.85, 0.85, 0.8))
			if string_to != Vector2.INF:
				draw_line(top, string_to, sc, 1.0)
				draw_line(string_to, bot, sc, 1.0)
				draw_line(string_to, string_to + d * (ln * 0.75), shade(Color(0.9, 0.85, 0.7)), 1.0)
			else:
				draw_line(top, bot, sc, 1.0)
		"shield", "tower":
			var big := String(it["shape"]) == "tower"
			var hgt := ln * (1.0 if big else 0.7)
			var cpos := hand + Vector2(2.0, 0.0)
			poly(PackedVector2Array([cpos + Vector2(-1.6, -hgt * 0.5), cpos + Vector2(1.8, -hgt * 0.42), cpos + Vector2(2.4, hgt * 0.2), cpos + Vector2(0.5, hgt * 0.55), cpos + Vector2(-1.6, hgt * 0.4)]), steel_d)
			flush()
			draw_line(cpos + Vector2(1.6, -hgt * 0.38), cpos + Vector2(2.0, hgt * 0.18), steel, 1.2)
			draw_rect(Rect2(cpos + Vector2(-0.4, -1.0), Vector2(1.6, 2.0)), col("acc"))
	if not _cmds.is_empty():
		flush()
