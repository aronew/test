class_name Hud extends Control
## In-play overlay: health with rally, phials, stats, weapon and skill slots, purse, mini-map, boss bar,
## interaction prompt with item cards, floating messages and the area title card.

var run: Node
var world: World
var map: MapView
var alpha := 0.0
var want := 0.0
var hp_lag := 100.0
var hp_shown := 100.0
var hp_hit := 0.0
var gold_shown := 0.0
var gold_bump := 0.0
var mote_bump := 0.0
var toasts: Array = []
var card_t := 99.0
var card_len := 4.2
var card_title := ""
var card_sub := ""
var card_col := UiKit.PALE
var boss_a := 0.0
var boss_lag := 0.0
var prompt_a := 0.0
var _focus: Node = null
var _focus_px := Vector2.ZERO
var _last_gold := 0
var _last_motes := 0
var _last_hp := 100.0
var _t := 0.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	UiKit.ensure()
	map = MapView.new()
	map.world = world
	world.toast_added.connect(func(px: Vector2, s: String, col: Color): toasts.append({"px": px, "s": s, "col": col, "t": 0.0}))
	world.item_taken.connect(func(it: Dictionary):
		if world.hero:
			toasts.append({"px": world.hero.position + Vector2(0, -52), "s": Items.name_of(it), "col": (Items.def(it["id"])["tint"] as Color).lightened(0.2), "t": 0.0}))
	G.currency_changed.connect(_on_currency)
	G.hp_changed.connect(_on_hp)
	hp_lag = G.hp
	hp_shown = G.hp
	_last_gold = G.gold
	gold_shown = G.gold
	_last_motes = G.motes

func _on_currency() -> void:
	if G.gold != _last_gold:
		gold_bump = 1.0
	if G.motes > _last_motes:
		mote_bump = 1.0
	_last_gold = G.gold
	_last_motes = G.motes

func _on_hp() -> void:
	if G.hp < _last_hp - 0.5:
		hp_hit = 1.0
	_last_hp = G.hp

## Big centred words: area names, the boss's name, a victory line.
func card(title: String, sub: String = "", col: Color = UiKit.PALE, secs: float = 4.2) -> void:
	card_title = title
	card_sub = sub
	card_col = col
	card_len = secs
	card_t = 0.0

func snap() -> void:
	hp_lag = G.hp
	hp_shown = G.hp
	gold_shown = G.gold
	toasts.clear()
	boss_a = 0.0

func _process(d: float) -> void:
	_t += d
	alpha = move_toward(alpha, want, d * 3.0)
	visible = alpha > 0.01
	modulate.a = alpha
	if not visible:
		return
	hp_shown = lerpf(hp_shown, G.hp, 1.0 - exp(-d * 18.0))
	if hp_lag < G.hp:
		hp_lag = G.hp
	else:
		hp_lag = move_toward(hp_lag, G.hp, d * maxf(20.0, G.max_hp * 0.55) * (0.25 if hp_hit > 0.6 else 1.0))
	hp_hit = maxf(0.0, hp_hit - d * 2.5)
	gold_shown = lerpf(gold_shown, float(G.gold), 1.0 - exp(-d * 9.0))
	if absf(gold_shown - G.gold) < 0.6:
		gold_shown = G.gold
	gold_bump = maxf(0.0, gold_bump - d * 4.0)
	mote_bump = maxf(0.0, mote_bump - d * 4.0)
	card_t += d
	var i := toasts.size() - 1
	while i >= 0:
		toasts[i]["t"] += d
		if toasts[i]["t"] > 1.9:
			toasts.remove_at(i)
		i -= 1
	var b := world.boss
	var boss_on := b != null and is_instance_valid(b) and not b.dead and b.st != Mob.St.DEAD and (b.target != null or b.hp < b.max_hp)
	boss_a = move_toward(boss_a, 1.0 if boss_on else 0.0, d * 2.0)
	if boss_on:
		boss_lag = maxf(b.hp, move_toward(boss_lag, b.hp, d * b.max_hp * 0.25))
	var f := world.focus
	if f != null and is_instance_valid(f):
		_focus = f
		_focus_px = f.position
		prompt_a = move_toward(prompt_a, 1.0, d * 8.0)
	else:
		prompt_a = move_toward(prompt_a, 0.0, d * 8.0)
		if prompt_a <= 0.0:
			_focus = null
	map.update()
	queue_redraw()

func to_screen(px: Vector2) -> Vector2:
	var o: Vector2 = world.get_viewport().canvas_transform.origin
	return (px + o - Vector2(1, 1) - world.cam_frac) * 2.0

func _draw() -> void:
	if world == null or world.level == null:
		return
	_draw_toasts()
	_draw_prompt()
	_draw_health(Vector2(28, 24))
	_draw_slots(Vector2(28, 720 - 28 - 76))
	_draw_map_and_purse()
	_draw_boss()
	_draw_card()

# ------------------------------------------------------------------ health
func _draw_health(at: Vector2) -> void:
	var w := clampf(230.0 + G.max_hp * 0.3, 260.0, 520.0)
	var h := 24.0
	var r := Rect2(at, Vector2(w, h))
	var cursed := G.curse > 0
	draw_rect(r.grow(5.0), Color(0, 0, 0, 0.4))
	draw_rect(r.grow(4.0), UiKit.BRASS_D)
	draw_rect(r.grow(2.0), UiKit.INK)
	draw_rect(r, Color(0.13, 0.06, 0.08))
	var k := clampf(hp_shown / maxf(1.0, G.max_hp), 0.0, 1.0)
	var kl := clampf(hp_lag / maxf(1.0, G.max_hp), 0.0, 1.0)
	var kr := clampf((G.hp + G.rally) / maxf(1.0, G.max_hp), 0.0, 1.0)
	if kr > k:
		var pulse := 0.65 + 0.25 * sin(_t * 9.0)
		draw_rect(Rect2(at + Vector2(w * k, 0), Vector2(w * (kr - k), h)), Color(UiKit.RALLY.r, UiKit.RALLY.g, UiKit.RALLY.b, pulse))
		draw_rect(Rect2(at + Vector2(w * k, h - 6), Vector2(w * (kr - k), 6)), Color(0.5, 0.25, 0.05, 0.6))
	if kl > k:
		draw_rect(Rect2(at + Vector2(w * k, 0), Vector2(w * (kl - k), h)), Color(1.0, 0.95, 0.9, 0.9))
	var base := UiKit.BLOOD if not cursed else Color("9a3ad6")
	var low := G.hp / maxf(1.0, G.max_hp) < 0.3
	if low:
		base = base.lerp(Color(1.0, 0.75, 0.6), 0.25 + 0.25 * sin(_t * 10.0))
	base = base.lerp(Color.WHITE, hp_hit * 0.7)
	draw_rect(Rect2(at, Vector2(w * k, h)), base)
	draw_rect(Rect2(at, Vector2(w * k, 4)), base.lightened(0.35))
	draw_rect(Rect2(at + Vector2(0, h - 6), Vector2(w * k, 6)), base.darkened(0.3))
	var step := 50.0
	if G.max_hp > 600.0:
		step = 200.0
	elif G.max_hp > 250.0:
		step = 100.0
	var x := step
	while x < G.max_hp - 1.0:
		draw_rect(Rect2(at + Vector2(roundf(w * x / G.max_hp), 0), Vector2(2, h)), Color(0, 0, 0, 0.28))
		x += step
	# end caps
	for sx: float in [-1.0, 1.0]:
		var cx := at.x + (-6.0 if sx < 0.0 else w + 6.0)
		draw_colored_polygon(PackedVector2Array([Vector2(cx, at.y - 6), Vector2(cx + 8 * sx, at.y + h * 0.5), Vector2(cx, at.y + h + 6), Vector2(cx - 6 * sx, at.y + h * 0.5)]), UiKit.BRASS)
		draw_colored_polygon(PackedVector2Array([Vector2(cx, at.y), Vector2(cx + 4 * sx, at.y + h * 0.5), Vector2(cx, at.y + h), Vector2(cx - 2 * sx, at.y + h * 0.5)]), UiKit.INK)
	UiKit.text(self, at + Vector2(w * 0.5, 0), "%d / %d" % [int(ceil(G.hp)), int(G.max_hp)], 20, UiKit.PALE, 0)
	# phials
	var py := at.y + h + 14.0
	for i in G.phials_max:
		var full := i < G.phials
		UiKit.icon(self, Icons.misc("phial" if full else "phial_empty"), Vector2(at.x - 2 + i * 34.0, py), 2.0)
	var kx := at.x + G.phials_max * 34.0 + 6.0
	UiKit.key(self, Vector2(kx, py + 4), "heal", 20, 0.55 if G.phials > 0 else 0.25)
	# stat tiers
	var sx2 := maxf(at.x + w - 3 * 58.0 + 10.0, kx + 48.0)
	var n := 0
	for st: String in G.STATS:
		var ix := sx2 + n * 58.0
		UiKit.icon(self, Icons.misc(st), Vector2(ix, py + 2), 2.0)
		UiKit.text(self, Vector2(ix + 34, py), str(int(G.tiers[st])), 30, UiKit.STAT_COL[st])
		n += 1
	var ny := py + 44.0
	if cursed:
		var pa := 0.7 + 0.3 * sin(_t * 6.0)
		UiKit.icon(self, Icons.misc("curse"), Vector2(at.x - 2, ny), 2.0, Color(1, 1, 1, pa))
		UiKit.text(self, Vector2(at.x + 36, ny), "CURSED  %d" % G.curse, 30, Color(UiKit.CURSE.r, UiKit.CURSE.g, UiKit.CURSE.b, pa))
		UiKit.text(self, Vector2(at.x + 36, ny + 30), "any hit is fatal", 20, UiKit.DIM)
		ny += 56.0
	if G.speed_bonus() > 1.0:
		UiKit.text(self, Vector2(at.x, ny), ">> SWIFT", 20, UiKit.SOUL)

# ------------------------------------------------------------------ slots
func _draw_slots(at: Vector2) -> void:
	var hc = world.hero.combat if world.hero else null
	var x := at.x
	for i in 4:
		var is_skill := i >= 2
		var it = G.skills[i - 2] if is_skill else G.weapons[i]
		var act: String = ["attack", "attack2", "skill1", "skill2"][i]
		var r := Rect2(Vector2(x, at.y), Vector2(64, 64))
		var active: bool = hc != null and not is_skill and hc.phase != 0 and hc.slot == i
		UiKit.panel(self, r, UiKit.PANEL if it != null else Color(0.05, 0.055, 0.095, 0.6), UiKit.BRASS if active else UiKit.BRASS_D)
		if it != null:
			var def: Dictionary = Items.def(it["id"])
			var stats: Array = def["stats"]
			for s in stats.size():
				var sw := 60.0 / stats.size()
				draw_rect(Rect2(r.position + Vector2(2 + s * sw, 58), Vector2(sw, 4)), UiKit.STAT_COL[stats[s]])
			var dim := 1.0
			var cd_k := 0.0
			var cd_s := 0.0
			if is_skill and hc != null and hc.skill_cd[i - 2] > 0:
				cd_k = float(hc.skill_cd[i - 2]) / maxf(1.0, hc.skill_cd_max[i - 2])
				cd_s = hc.skill_cd[i - 2] / 60.0
				dim = 0.4
			if def["kind"] == "bow" and int(it["ammo"]) <= 0:
				dim = 0.4
			UiKit.icon(self, Icons.item(it["id"]), r.position + Vector2(12, 9), 2.0, Color(dim, dim, dim))
			if cd_k > 0.0:
				draw_rect(Rect2(r.position + Vector2(2, 2 + 54.0 * (1.0 - cd_k)), Vector2(60, 54.0 * cd_k)), Color(0.02, 0.02, 0.05, 0.62))
				UiKit.text(self, r.position + Vector2(32, 14), "%.0f" % ceilf(cd_s) if cd_s >= 1.0 else "%.1f" % cd_s, 30, UiKit.PALE, 0)
			if def["kind"] == "bow":
				var maxa := int(def["ammo"])
				var pw := minf(6.0, 56.0 / maxa - 2.0)
				for a in maxa:
					var on := a < int(it["ammo"])
					draw_rect(Rect2(r.position + Vector2(4 + a * (pw + 2.0), 49), Vector2(pw, 7)), UiKit.INK)
					draw_rect(Rect2(r.position + Vector2(5 + a * (pw + 2.0), 50), Vector2(pw - 2, 5)), Color(0.95, 0.9, 0.7) if on else Color(0.25, 0.25, 0.32))
			var lv := int(it.get("level", 1))
			UiKit.text(self, r.position + Vector2(6, 0), str(lv), 20, UiKit.DIM)
			var q := int(it.get("quality", 0))
			if q > 0:
				UiKit.text(self, r.position + Vector2(60, 0), "+".repeat(q), 20, UiKit.BRASS, 1)
		var kw := maxf(26.0, UiKit.width(UiKit.key_name(act), 20) + 12.0)
		UiKit.key(self, Vector2(x + 32 - kw * 0.5, at.y + 58), act, 20, 0.9 if it != null else 0.35)
		x += 74.0 if i != 1 else 92.0

# ------------------------------------------------------------------ map + purse
func _draw_map_and_purse() -> void:
	var r := Rect2(1280 - 28 - 208, 24, 208, 124)
	UiKit.panel(self, r, Color(0.04, 0.045, 0.08, 0.78))
	map.draw_mini(self, Rect2(r.position + Vector2(4, 4), Vector2(200, 116)), Vector2(50, 29), _t)
	var y := r.end.y + 10.0
	var title := ""
	if run != null and run.get("area") != null:
		title = String(run.area.get("title", ""))
	UiKit.text(self, Vector2(r.end.x, y), "%s   %s" % [title, UiKit.fmt_time(G.run_ticks)], 20, UiKit.DIM, 1)
	y += 28.0
	var gs := 30
	var gcol := UiKit.PALE.lerp(Color(1.0, 0.9, 0.45), gold_bump)
	var gtxt := UiKit.fmt_num(int(round(gold_shown)))
	var gw := UiKit.width(gtxt, gs)
	UiKit.text(self, Vector2(r.end.x, y - gold_bump * 3.0), gtxt, gs, gcol, 1)
	UiKit.icon(self, Icons.misc("coin"), Vector2(r.end.x - gw - 38, y - 1), 2.0)
	y += 36.0
	var mtxt := str(G.motes)
	var mw := UiKit.width(mtxt, gs)
	UiKit.text(self, Vector2(r.end.x, y - mote_bump * 3.0), mtxt, gs, UiKit.SOUL.lerp(Color.WHITE, mote_bump), 1)
	UiKit.icon(self, Icons.misc("mote"), Vector2(r.end.x - mw - 38, y - 1), 2.0)
	y += 36.0
	if G.keys > 0:
		var ktxt := str(G.keys)
		UiKit.text(self, Vector2(r.end.x, y), ktxt, gs, Color(1.0, 0.9, 0.55), 1)
		UiKit.icon(self, Icons.misc("key"), Vector2(r.end.x - UiKit.width(ktxt, gs) - 38, y - 1), 2.0)

# ------------------------------------------------------------------ boss
func _draw_boss() -> void:
	if boss_a <= 0.01:
		return
	var b := world.boss
	if b == null or not is_instance_valid(b):
		return
	var w := 620.0
	var at := Vector2(640 - w * 0.5, 720 - 56 + (1.0 - boss_a) * 30.0)
	var a := boss_a
	var name_s := String(b.def.get("name", "")).to_upper()
	UiKit.text(self, Vector2(640, at.y - 34), name_s, 30, Color(UiKit.PALE.r, UiKit.PALE.g, UiKit.PALE.b, a), 0)
	var r := Rect2(at, Vector2(w, 16))
	draw_rect(r.grow(4.0), Color(UiKit.BRASS_D.r, UiKit.BRASS_D.g, UiKit.BRASS_D.b, a))
	draw_rect(r.grow(2.0), Color(UiKit.INK.r, UiKit.INK.g, UiKit.INK.b, a))
	draw_rect(r, Color(0.12, 0.05, 0.09, a))
	var k := clampf(b.hp / b.max_hp, 0.0, 1.0)
	var kl := clampf(boss_lag / b.max_hp, 0.0, 1.0)
	draw_rect(Rect2(at + Vector2(w * k, 0), Vector2(w * maxf(0.0, kl - k), 16)), Color(1, 0.95, 0.85, a * 0.9))
	var col := Color("c9363f") if not b.enraged else Color("ff7a2e").lerp(Color("ffd27a"), 0.3 + 0.3 * sin(_t * 12.0))
	draw_rect(Rect2(at, Vector2(w * k, 16)), Color(col.r, col.g, col.b, a))
	draw_rect(Rect2(at, Vector2(w * k, 4)), Color(1, 1, 1, 0.22 * a))
	draw_rect(Rect2(at + Vector2(roundf(w * 0.55), -3), Vector2(2, 22)), Color(UiKit.BRASS.r, UiKit.BRASS.g, UiKit.BRASS.b, a * (0.9 if not b.enraged else 0.3)))
	for sx: float in [-1.0, 1.0]:
		var cx := at.x + (-8.0 if sx < 0.0 else w + 8.0)
		draw_colored_polygon(PackedVector2Array([Vector2(cx, at.y - 8), Vector2(cx + 9 * sx, at.y + 8), Vector2(cx, at.y + 24), Vector2(cx - 7 * sx, at.y + 8)]), Color(UiKit.BRASS.r, UiKit.BRASS.g, UiKit.BRASS.b, a))

# ------------------------------------------------------------------ prompt + item card
func _draw_prompt() -> void:
	if prompt_a <= 0.01 or _focus == null or not is_instance_valid(_focus):
		return
	var f := _focus
	var txt: String = f.prompt()
	if txt == "":
		return
	var sp := to_screen(_focus_px)
	var is_pick := f is Pickup
	var top := sp + Vector2(0, -64 if is_pick else -124)
	if f is Thing and (f as Thing).kind in ["chest", "chest_paid", "chest_cursed", "fountain"]:
		top = sp + Vector2(0, -92)
	var a := prompt_a
	var kw := maxf(26.0, UiKit.width(UiKit.key_name("interact"), 20) + 12.0)
	var tw := UiKit.width(txt, 30)
	var w := kw + 10.0 + tw
	var x := clampf(top.x - w * 0.5, 16.0, 1280.0 - w - 16.0)
	var y := clampf(top.y + (1.0 - a) * 8.0, 150.0, 640.0)
	var bob := roundf(sin(_t * 4.0) * 2.0)
	draw_rect(Rect2(x - 12, y - 6 + bob, w + 24, 40), Color(0.03, 0.035, 0.07, 0.72 * a))
	UiKit.frame(self, Rect2(x - 12, y - 6 + bob, w + 24, 40), Color(UiKit.BRASS_D.r, UiKit.BRASS_D.g, UiKit.BRASS_D.b, a), 2.0)
	UiKit.key(self, Vector2(x, y + 1 + bob), "interact", 20, a)
	var col := UiKit.PALE
	if is_pick and (f as Pickup).price > G.gold:
		col = Color(1.0, 0.5, 0.45)
	UiKit.text(self, Vector2(x + kw + 10, y - 3 + bob), txt, 30, Color(col.r, col.g, col.b, a))
	if is_pick and (f as Pickup).kind == "item" and (f as Pickup).item != null:
		_draw_item_card((f as Pickup).item, Vector2(top.x, y - 16), a)
	elif is_pick and (f as Pickup).kind == "scroll":
		var st: String = (f as Pickup).stat
		_draw_note("Scroll of %s" % st.capitalize(), "+1 %s. Raises your health and the damage of %s gear." % [st.capitalize(), st], UiKit.STAT_COL.get(st, UiKit.PALE), Vector2(top.x, y - 16), a)
	elif is_pick and (f as Pickup).kind == "food":
		_draw_note("Ration", "Restores some health.", UiKit.GOOD, Vector2(top.x, y - 16), a)

func _draw_note(title: String, body: String, col: Color, anchor: Vector2, a: float) -> void:
	var w := 300.0
	var h := 84.0
	var pos := Vector2(clampf(anchor.x - w * 0.5, 16.0, 1280.0 - w - 16.0), maxf(16.0, anchor.y - h))
	UiKit.panel(self, Rect2(pos, Vector2(w, h)), Color(UiKit.PANEL.r, UiKit.PANEL.g, UiKit.PANEL.b, 0.93 * a), Color(UiKit.BRASS_D.r, UiKit.BRASS_D.g, UiKit.BRASS_D.b, a))
	UiKit.text(self, pos + Vector2(14, 6), title, 30, Color(col.r, col.g, col.b, a))
	UiKit.paragraph(self, pos + Vector2(14, 38), body, w - 28.0, 20, Color(UiKit.DIM.r, UiKit.DIM.g, UiKit.DIM.b, a))

func _draw_item_card(it: Dictionary, anchor: Vector2, a: float) -> void:
	var def: Dictionary = Items.def(it["id"])
	var aff: Array = it.get("affixes", [])
	var where := Items.slot_for(it)
	var old = G.skills[where["slot"]] if where["skill"] else G.weapons[where["slot"]]
	var w := 340.0
	var h := 142.0 + aff.size() * 24.0 + (26.0 if old != null else 0.0)
	var pos := Vector2(clampf(anchor.x - w * 0.5, 16.0, 1280.0 - w - 16.0), maxf(16.0, anchor.y - h))
	var tint: Color = (def["tint"] as Color).lightened(0.15)
	UiKit.panel(self, Rect2(pos, Vector2(w, h)), Color(UiKit.PANEL.r, UiKit.PANEL.g, UiKit.PANEL.b, 0.95 * a), Color(UiKit.BRASS_D.r, UiKit.BRASS_D.g, UiKit.BRASS_D.b, a))
	UiKit.icon(self, Icons.item(it["id"]), pos + Vector2(12, 10), 2.0, Color(1, 1, 1, a))
	UiKit.text(self, pos + Vector2(62, 4), Items.name_of(it), 30, Color(tint.r, tint.g, tint.b, a))
	var stats: Array = def["stats"]
	var sx := pos.x + 62.0
	UiKit.text(self, Vector2(sx, pos.y + 34), "%s  Lv %d" % [Items.kind_label(it), int(it["level"])], 20, Color(UiKit.DIM.r, UiKit.DIM.g, UiKit.DIM.b, a))
	var rx := pos.x + w - 14.0
	for s in range(stats.size() - 1, -1, -1):
		UiKit.icon(self, Icons.misc(stats[s]), Vector2(rx - 16, pos.y + 36), 1.0, Color(1, 1, 1, a))
		rx -= 20.0
	var y := pos.y + 62.0
	y += UiKit.paragraph(self, Vector2(pos.x + 14, y), String(def["desc"]), w - 28.0, 20, Color(UiKit.PALE.r, UiKit.PALE.g, UiKit.PALE.b, a * 0.85))
	for af: String in aff:
		UiKit.text(self, Vector2(pos.x + 14, y), "+ " + String(Items.AFFIXES[af]["text"]), 20, Color(UiKit.GOOD.r, UiKit.GOOD.g, UiKit.GOOD.b, a))
		y += 24.0
	var rate := Items.rating(it)
	var label := "Power %d" % int(round(rate)) if def["kind"] != "skill" else "Power %d   every %d s" % [int(round(rate)), int(def["cd"])]
	if def["kind"] == "shield":
		label = "Parry power %d" % int(round(rate))
	UiKit.text(self, Vector2(pos.x + 14, y + 2), label, 20, Color(UiKit.PALE.r, UiKit.PALE.g, UiKit.PALE.b, a))
	if old != null:
		var orate := Items.rating(old)
		if Items.def(old["id"])["kind"] == def["kind"] and orate > 0.0:
			var diff := (rate / orate - 1.0) * 100.0
			var dc := UiKit.GOOD if diff >= 0.5 else (UiKit.BLOOD.lightened(0.2) if diff <= -0.5 else UiKit.DIM)
			UiKit.text(self, Vector2(pos.x + w - 14, y + 2), "%+d%%" % int(round(diff)), 20, Color(dc.r, dc.g, dc.b, a), 1)
		y += 26.0
		UiKit.text(self, Vector2(pos.x + 14, y + 2), "Replaces " + Items.name_of(old), 20, Color(UiKit.FAINT.r, UiKit.FAINT.g, UiKit.FAINT.b, a).lightened(0.2))

# ------------------------------------------------------------------ toasts + card
func _draw_toasts() -> void:
	for t: Dictionary in toasts:
		var k: float = t["t"] / 1.9
		var sp := to_screen(t["px"]) + Vector2(0, -44.0 * (1.0 - pow(1.0 - k, 2.0)))
		var a := clampf((1.0 - k) * 3.0, 0.0, 1.0) * clampf(float(t["t"]) * 10.0, 0.0, 1.0)
		var c: Color = t["col"]
		UiKit.text_outlined(self, sp, String(t["s"]), 30, Color(c.r, c.g, c.b, a), 0)

func _draw_card() -> void:
	if card_t >= card_len or card_title == "":
		return
	var a := clampf(card_t / 0.5, 0.0, 1.0) * clampf((card_len - card_t) / 0.9, 0.0, 1.0)
	var y := 150.0 - (1.0 - clampf(card_t / 0.7, 0.0, 1.0)) * 10.0
	var w := UiKit.width(card_title, 60)
	draw_rect(Rect2(640 - w * 0.5 - 90, y - 6, w + 180, 110), Color(0, 0, 0, 0.26 * a))
	UiKit.text(self, Vector2(640, y), card_title, 60, Color(card_col.r, card_col.g, card_col.b, a), 0)
	var grow := clampf(card_t / 0.9, 0.0, 1.0)
	UiKit.rule(self, Vector2(640, y + 66), (w * 0.5 + 50.0) * grow + 12.0, Color(UiKit.BRASS.r, UiKit.BRASS.g, UiKit.BRASS.b, a))
	if card_sub != "":
		UiKit.text(self, Vector2(640, y + 76), card_sub, 20, Color(UiKit.DIM.r, UiKit.DIM.g, UiKit.DIM.b, a), 0)
