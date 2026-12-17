class_name Screens extends Control
## Every menu and full-screen overlay: title, pause, settings, controls, reliquary, map and travel,
## death, victory and the loading card. One mode is open at a time; a small stack lets sub-menus return.

const ROMAN := ["0", "I", "II", "III", "IV", "V"]

var run: Node
var world: World
var hud: Hud
var main: Node
var mode := ""
var stack: Array = []
var items: Array = []
var sel := 0
var t := 0.0
var a := 0.0
var loading_title := ""
var loading_sub := ""
var confirm := ""
var ways: Array = []
var _rects: Array = []
var _time := 0.0
var _buy_flash := 0.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	process_mode = Node.PROCESS_MODE_ALWAYS
	UiKit.ensure()

# ------------------------------------------------------------------ opening and closing
func open(m: String, push: bool = false) -> void:
	if push and mode != "":
		stack.append({"mode": mode, "sel": sel})
	mode = m
	sel = 0
	t = 0.0
	confirm = ""
	_build_items()
	if run != null:
		run.on_modal(true)

func back() -> void:
	Sfx.play("ui_back")
	if stack.is_empty():
		if mode in ["pause", "map", "travel", "reliquary", "settings", "controls"] and run.state == Run.S.PLAY:
			close_all()
		elif mode in ["settings", "controls", "reliquary"]:
			close_all()
		return
	var prev: Dictionary = stack.pop_back()
	mode = String(prev["mode"])
	t = 1.0
	confirm = ""
	_build_items()
	sel = clampi(int(prev["sel"]), 0, maxi(0, items.size() - 1))

func close_all() -> void:
	var was := mode
	mode = ""
	stack.clear()
	items = []
	if was != "" and run != null:
		run.on_modal(false)

func _build_items() -> void:
	items = []
	match mode:
		"title":
			items.append({"id": "begin", "label": "Begin the descent"})
			if G.max_difficulty > 0:
				items.append({"id": "gloam", "label": "Gloam", "kind": "choice"})
			items.append({"id": "reliquary", "label": "Reliquary"})
			items.append({"id": "settings", "label": "Settings"})
			items.append({"id": "controls", "label": "How to play"})
			items.append({"id": "quit", "label": "Leave"})
		"pause":
			items = [{"id": "resume", "label": "Resume"}, {"id": "map", "label": "Map"}, {"id": "settings", "label": "Settings"},
				{"id": "controls", "label": "How to play"}, {"id": "entrance", "label": "Return to the entrance"},
				{"id": "abandon", "label": "Abandon the run"}, {"id": "quit", "label": "Quit to desktop"}]
		"settings":
			items = [{"id": "master", "label": "Master volume", "kind": "slider"}, {"id": "music", "label": "Music", "kind": "slider"},
				{"id": "sfx", "label": "Sound effects", "kind": "slider"}, {"id": "shake", "label": "Screen shake", "kind": "slider"},
				{"id": "numbers", "label": "Damage numbers", "kind": "toggle"}, {"id": "fullscreen", "label": "Fullscreen", "kind": "toggle"},
				{"id": "back", "label": "Back"}]
		"controls":
			items = [{"id": "back", "label": "Back"}]
		"reliquary":
			for id: String in G.UNLOCKS:
				items.append({"id": id, "label": String(G.UNLOCKS[id]["name"]), "kind": "unlock"})
			items.append({"id": "back", "label": "Rise"})
		"dead":
			items = [{"id": "again", "label": "Rise again"}, {"id": "reliquary", "label": "Reliquary"}, {"id": "title", "label": "Return to the title"}]
		"victory":
			items = [{"id": "again", "label": "Descend again"}, {"id": "reliquary", "label": "Reliquary"}, {"id": "title", "label": "Return to the title"}]
		"travel":
			ways = []
			for th: Thing in world.things:
				if is_instance_valid(th) and th.kind == "teleporter" and th.used:
					ways.append(th)
			ways.sort_custom(func(p: Thing, q: Thing): return p.p.x < q.p.x)
			sel = 0
			var best := 1.0e9
			for i in ways.size():
				var d: float = (ways[i] as Thing).p.distance_to(world.hero.p)
				if d < best:
					best = d
					sel = i
			if ways.size() > 1:
				sel = (sel + 1) % ways.size()

# ------------------------------------------------------------------ input
func _input(e: InputEvent) -> void:
	if run == null:
		return
	if mode == "":
		if run.state == Run.S.PLAY and not Inp.virtual:
			if e.is_action_pressed("pause"):
				run.pause()
				get_viewport().set_input_as_handled()
			elif e.is_action_pressed("map"):
				run.open_map()
				get_viewport().set_input_as_handled()
		return
	if t < 0.12:
		return
	if e is InputEventMouseMotion:
		for i in _rects.size():
			if (_rects[i] as Rect2).has_point(e.position) and sel != i and mode != "travel":
				sel = i
				Sfx.play("ui_move")
		return
	if e is InputEventMouseButton:
		if e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			for i in _rects.size():
				if (_rects[i] as Rect2).has_point(e.position):
					sel = i
					var it: Dictionary = items[i] if i < items.size() else {}
					if it.get("kind", "") == "slider":
						var r: Rect2 = _rects[i]
						var k := clampf((e.position.x - (r.end.x - 266.0)) / 240.0, 0.0, 1.0)
						G.settings[it["id"]] = snappedf(k, 0.1)
						run.apply_settings()
						Sfx.play("ui_move")
					else:
						activate()
					break
		elif e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
			back()
		get_viewport().set_input_as_handled()
		return
	var handled := true
	if e.is_action_pressed("up", true):
		move(-1)
	elif e.is_action_pressed("down", true):
		move(1)
	elif e.is_action_pressed("left", true):
		adjust(-1)
	elif e.is_action_pressed("right", true):
		adjust(1)
	elif e.is_action_pressed("ui_accept") or e.is_action_pressed("jump") or e.is_action_pressed("interact") or (e is InputEventKey and e.is_action_pressed("attack")):
		activate()
	elif e.is_action_pressed("pause") or e.is_action_pressed("roll") or e.is_action_pressed("ui_cancel"):
		if mode in ["title", "dead", "victory"] and stack.is_empty():
			pass
		else:
			back()
	elif e.is_action_pressed("map") and (mode == "map" or mode == "travel"):
		back()
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()

func move(d: int) -> void:
	if mode == "travel":
		adjust(d)
		return
	if items.is_empty():
		return
	sel = posmod(sel + d, items.size())
	confirm = ""
	Sfx.play("ui_move")

func adjust(d: int) -> void:
	if mode == "travel":
		if ways.size() > 0:
			sel = posmod(sel + d, ways.size())
			Sfx.play("ui_move")
		return
	if items.is_empty():
		return
	var it: Dictionary = items[sel]
	match String(it.get("kind", "")):
		"slider":
			G.settings[it["id"]] = clampf(snappedf(float(G.settings[it["id"]]) + 0.1 * d, 0.1), 0.0, 1.0)
			run.apply_settings()
			Sfx.play("ui_move")
		"toggle":
			activate()
		"choice":
			G.difficulty = clampi(G.difficulty + d, 0, G.max_difficulty)
			Sfx.play("ui_move")

func activate(id: String = "") -> void:
	if mode == "travel":
		if sel < ways.size():
			run.travel_to(ways[sel])
		return
	if id == "":
		if items.is_empty():
			return
		id = String(items[sel]["id"])
	var kind := ""
	for it: Dictionary in items:
		if it["id"] == id:
			kind = String(it.get("kind", ""))
	if kind == "unlock":
		if G.buy_unlock(id):
			Sfx.play("scroll")
			_buy_flash = 1.0
		else:
			Sfx.play("empty")
		return
	if kind == "toggle":
		G.settings[id] = not bool(G.settings.get(id, false))
		run.apply_settings()
		Sfx.play("ui_ok")
		return
	if kind == "slider":
		return
	if kind == "choice":
		G.difficulty = (G.difficulty + 1) % (G.max_difficulty + 1)
		Sfx.play("ui_move")
		return
	Sfx.play("ui_ok")
	match id:
		"begin":
			run.begin()
		"resume":
			close_all()
		"map":
			open("map", true)
		"settings":
			open("settings", true)
		"controls":
			open("controls", true)
		"reliquary":
			open("reliquary", true)
		"back":
			G.save_game()
			back()
		"entrance":
			if confirm == "entrance":
				run.return_to_entrance()
			else:
				confirm = "entrance"
		"abandon":
			if confirm == "abandon":
				run.abandon()
			else:
				confirm = "abandon"
		"quit":
			G.save_game()
			get_tree().quit()
		"again":
			run.restart()
		"title":
			run.to_title()

# ------------------------------------------------------------------ drawing
func _process(d: float) -> void:
	_time += d
	t += d
	_buy_flash = maxf(0.0, _buy_flash - d * 2.0)
	a = move_toward(a, 1.0 if mode != "" else 0.0, d * 5.0)
	queue_redraw()

func _fade(c: Color, k: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * k)

func _draw() -> void:
	_rects = []
	if run != null and (run.state == Run.S.LOADING or (main.fade > 0.02 and mode == "" and run.state != Run.S.DEAD)):
		_draw_loading(main.fade)
	if mode == "":
		return
	var k := clampf(t / 0.25, 0.0, 1.0)
	match mode:
		"title": _draw_title(k)
		"pause": _draw_list("PAUSED", "", k, 420.0)
		"settings": _draw_list("SETTINGS", "", k, 640.0)
		"controls": _draw_controls(k)
		"reliquary": _draw_reliquary(k)
		"dead": _draw_end(k, false)
		"victory": _draw_end(k, true)
		"map", "travel": _draw_map(k)

func _dim(k: float, amount: float = 0.62) -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color(0.02, 0.02, 0.05, amount * k))

func _item_row(i: int, pos: Vector2, w: float, k: float, size: int = 40) -> void:
	var it: Dictionary = items[i]
	var on := i == sel
	var col := UiKit.PALE if on else UiKit.DIM
	var label := String(it["label"])
	if it["id"] == "abandon" and confirm == "abandon":
		label = "Abandon? Press again"
		col = UiKit.BLOOD.lightened(0.25)
	elif it["id"] == "entrance" and confirm == "entrance":
		label = "Go back? Press again"
		col = UiKit.BRASS.lightened(0.2)
	var row := Rect2(pos + Vector2(-16, -2), Vector2(w + 32, size + 8.0))
	_rects.append(row)
	var slide := (6.0 + 2.0 * sin(_time * 5.0)) if on else 0.0
	if on:
		draw_rect(row, Color(1.0, 0.85, 0.5, 0.07 * k))
		draw_rect(Rect2(row.position, Vector2(4, row.size.y)), _fade(UiKit.BRASS, k))
	UiKit.text(self, pos + Vector2(slide, 0), label, size, _fade(col, k))
	match String(it.get("kind", "")):
		"slider":
			var v := float(G.settings[it["id"]])
			var bx := pos.x + w - 250.0
			var by := pos.y + size * 0.5 - 4.0
			draw_rect(Rect2(bx - 2, by - 2, 244, 16), _fade(UiKit.BRASS_D, k))
			draw_rect(Rect2(bx, by, 240, 12), _fade(UiKit.INK, k))
			draw_rect(Rect2(bx, by, 240.0 * v, 12), _fade(UiKit.BRASS if on else UiKit.BRASS_D.lightened(0.2), k))
			for n in range(1, 10):
				draw_rect(Rect2(bx + n * 24.0, by, 2, 12), Color(0, 0, 0, 0.3 * k))
			draw_rect(Rect2(bx + 240.0 * v - 4, by - 6, 8, 24), _fade(UiKit.PALE, k))
		"toggle":
			var onv := bool(G.settings.get(it["id"], false))
			UiKit.text(self, pos + Vector2(w, 0), "On" if onv else "Off", size, _fade(UiKit.GOOD if onv else UiKit.FAINT, k), 1)
		"choice":
			UiKit.text(self, pos + Vector2(w, 0), "<  %s  >" % ROMAN[G.difficulty], size, _fade(UiKit.BRASS, k), 1)

func _draw_list(title: String, sub: String, k: float, w: float) -> void:
	_dim(k)
	var lh := 52.0
	var h := 120.0 + items.size() * lh + (30.0 if sub != "" else 0.0)
	var r := Rect2(640 - w * 0.5, 360 - h * 0.5 - (1.0 - k) * -12.0, w, h)
	UiKit.panel(self, r, _fade(UiKit.PANEL, k), _fade(UiKit.BRASS_D, k))
	UiKit.text(self, Vector2(640, r.position.y + 18), title, 60, _fade(UiKit.BRASS, k), 0)
	UiKit.rule(self, Vector2(640, r.position.y + 86), w * 0.5 - 40.0, _fade(UiKit.BRASS_D, k))
	var y := r.position.y + 104.0
	for i in items.size():
		_item_row(i, Vector2(r.position.x + 48, y), w - 96.0, k)
		y += lh
	_hints(k)

func _hints(k: float, extra: String = "") -> void:
	var y := 720.0 - 44.0
	var x := 640.0 - 190.0
	x += UiKit.key(self, Vector2(x, y), "jump", 20, k) + 8.0
	x += UiKit.text(self, Vector2(x, y - 1), "Select", 20, _fade(UiKit.DIM, k)) + 28.0
	x += UiKit.key(self, Vector2(x, y), "pause", 20, k) + 8.0
	x += UiKit.text(self, Vector2(x, y - 1), "Back", 20, _fade(UiKit.DIM, k)) + 28.0
	if extra != "":
		UiKit.text(self, Vector2(x, y - 1), extra, 20, _fade(UiKit.DIM, k))

func _draw_title(k: float) -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(880, 0), Vector2(880, 720), Vector2(0, 720)])
	var cols := PackedColorArray([Color(0.02, 0.02, 0.05, 0.92 * k), Color(0.02, 0.02, 0.05, 0.0), Color(0.02, 0.02, 0.05, 0.0), Color(0.02, 0.02, 0.05, 0.92 * k)])
	draw_polygon(pts, cols)
	draw_rect(Rect2(0, 0, 1280, 720), Color(0.02, 0.02, 0.05, 0.18 * k))
	var x := 96.0
	var y := 96.0 - (1.0 - k) * 10.0
	var glow := 0.5 + 0.5 * sin(_time * 1.3)
	UiKit.text(self, Vector2(x + 2, y + 6), "GLOAMFALL", 120, Color(0.0, 0.0, 0.0, 0.5 * k), -1, false)
	UiKit.text(self, Vector2(x, y), "GLOAMFALL", 120, _fade(UiKit.BRASS.lerp(Color("ffe6a8"), 0.25 + 0.2 * glow), k), -1, true)
	var lw := UiKit.width("GLOAMFALL", 120)
	UiKit.rule(self, Vector2(x + lw * 0.5, y + 122), lw * 0.5, _fade(UiKit.BRASS_D, k))
	UiKit.text(self, Vector2(x + 4, y + 136), "a roguevania of dusk and iron", 30, _fade(UiKit.DIM, k))
	var my := 316.0
	for i in items.size():
		_item_row(i, Vector2(x + 16, my), 400.0, k)
		if items[i]["id"] == "reliquary":
			UiKit.icon(self, Icons.misc("mote"), Vector2(x + 16 + 356, my + 6), 2.0, Color(1, 1, 1, k))
			UiKit.text(self, Vector2(x + 16 + 350, my + 6), str(G.bank), 30, _fade(UiKit.SOUL, k), 1)
		my += 52.0
	var line := "Runs %d    Victories %d    Deepest area %d" % [G.runs, G.wins, G.best_depth]
	UiKit.text(self, Vector2(x + 4, 720 - 58), line, 20, _fade(UiKit.FAINT.lightened(0.25), k))
	if G.max_difficulty > 0:
		UiKit.text(self, Vector2(x + 4, 720 - 84), "Gloam %s: foes are stronger, rewards are richer." % ROMAN[G.difficulty], 20, _fade(UiKit.DIM, k))

func _draw_controls(k: float) -> void:
	_dim(k)
	var r := Rect2(190, 70, 900, 580)
	UiKit.panel(self, r, _fade(UiKit.PANEL, k), _fade(UiKit.BRASS_D, k))
	UiKit.text(self, Vector2(640, r.position.y + 14), "HOW TO PLAY", 60, _fade(UiKit.BRASS, k), 0)
	UiKit.rule(self, Vector2(640, r.position.y + 82), 380.0, _fade(UiKit.BRASS_D, k))
	var acts := ["left", "right", "up", "down", "jump", "roll", "attack", "attack2", "skill1", "skill2", "heal", "interact", "map", "pause"]
	var y := r.position.y + 102.0
	for i in acts.size():
		var col := i % 2
		var row := i / 2
		var x := r.position.x + 56.0 + col * 420.0
		var yy := y + row * 38.0
		var kw := UiKit.key(self, Vector2(x, yy + 2), acts[i], 20, k)
		if not Inp.using_pad and (Inp.ACTIONS[acts[i]] as Array).size() > 1:
			var k2: int = Inp.ACTIONS[acts[i]][1]
			var nm: String = UiKit.KEY_NAMES.get(k2, OS.get_keycode_string(k2))
			UiKit.text(self, Vector2(x + kw + 8, yy + 1), "/ " + nm, 20, _fade(UiKit.FAINT.lightened(0.2), k))
		UiKit.text(self, Vector2(x + 150, yy - 3), String(UiKit.ACTION_LABELS[acts[i]]), 30, _fade(UiKit.PALE, k))
	var ty := y + 7 * 38.0 + 14.0
	UiKit.rule(self, Vector2(640, ty), 380.0, _fade(UiKit.BRASS_D, k))
	ty += 18.0
	for line: String in ["Roll through attacks: you cannot be hurt while rolling.", "Hit back fast after taking damage to regain the orange health.",
			"In the air, hold down and press the main weapon to slam the ground.", "Bank your motes at an altar in each rest stop. They are lost if you fall."]:
		UiKit.text(self, Vector2(640, ty), line, 20, _fade(UiKit.DIM, k), 0)
		ty += 25.0
	_item_row(0, Vector2(640 - 60, r.end.y - 58), 120.0, k)

func _draw_reliquary(k: float) -> void:
	_dim(k, 0.72)
	var r := Rect2(140, 60, 1000, 600)
	UiKit.panel(self, r, _fade(UiKit.PANEL, k), _fade(UiKit.BRASS_D, k))
	UiKit.text(self, r.position + Vector2(36, 14), "RELIQUARY", 60, _fade(UiKit.BRASS, k))
	UiKit.text(self, r.position + Vector2(40, 76), "Motes banked here outlast death.", 20, _fade(UiKit.DIM, k))
	var bank := str(G.bank)
	UiKit.text(self, Vector2(r.end.x - 40, r.position.y + 24), bank, 40, _fade(UiKit.SOUL.lerp(Color.WHITE, _buy_flash), k), 1)
	UiKit.icon(self, Icons.misc("mote"), Vector2(r.end.x - 40 - UiKit.width(bank, 40) - 42, r.position.y + 28), 2.0, Color(1, 1, 1, k))
	UiKit.rule(self, Vector2(640, r.position.y + 108), 460.0, _fade(UiKit.BRASS_D, k))
	var y := r.position.y + 126.0
	var lw := 470.0
	for i in items.size():
		var it: Dictionary = items[i]
		var on := i == sel
		var row := Rect2(r.position.x + 28, y - 2, lw + 16, 44)
		_rects.append(row)
		if on:
			draw_rect(row, Color(1.0, 0.85, 0.5, 0.07 * k))
			draw_rect(Rect2(row.position, Vector2(4, row.size.y)), _fade(UiKit.BRASS, k))
		if it.get("kind", "") == "unlock":
			var u: Dictionary = G.UNLOCKS[it["id"]]
			var owned := G.has_unlock(String(it["id"]))
			var locked := u.has("needs") and not G.has_unlock(String(u["needs"]))
			var col := UiKit.GOOD if owned else (UiKit.FAINT if locked else (UiKit.PALE if on else UiKit.DIM))
			UiKit.text(self, Vector2(r.position.x + 44, y + 2), String(u["name"]), 30, _fade(col, k))
			if owned:
				UiKit.text(self, Vector2(r.position.x + 28 + lw, y + 2), "Owned", 30, _fade(UiKit.GOOD.darkened(0.2), k), 1)
			else:
				var can := G.bank >= int(u["cost"]) and not locked
				UiKit.text(self, Vector2(r.position.x + 28 + lw, y + 2), str(int(u["cost"])), 30, _fade(UiKit.SOUL if can else UiKit.BLOOD.lightened(0.15), k), 1)
		else:
			UiKit.text(self, Vector2(r.position.x + 44, y + 2), String(it["label"]), 30, _fade(UiKit.PALE if on else UiKit.DIM, k))
		y += 48.0
	# detail
	var dx := r.position.x + 560.0
	var dr := Rect2(dx, r.position.y + 126, 400, 300)
	UiKit.panel(self, dr, _fade(UiKit.PANEL_LITE, k), _fade(UiKit.BRASS_D, k))
	if sel < items.size() and items[sel].get("kind", "") == "unlock":
		var u: Dictionary = G.UNLOCKS[items[sel]["id"]]
		var owned := G.has_unlock(String(items[sel]["id"]))
		UiKit.text(self, dr.position + Vector2(20, 14), String(u["name"]), 40, _fade(UiKit.PALE, k))
		var hh := UiKit.paragraph(self, dr.position + Vector2(20, 66), String(u["text"]), 360.0, 30, _fade(UiKit.DIM.lightened(0.2), k))
		var sy := dr.position.y + 80.0 + hh
		if owned:
			UiKit.text(self, Vector2(dr.position.x + 20, sy), "Yours for every run.", 20, _fade(UiKit.GOOD, k))
		elif u.has("needs") and not G.has_unlock(String(u["needs"])):
			UiKit.text(self, Vector2(dr.position.x + 20, sy), "Requires %s." % String(G.UNLOCKS[u["needs"]]["name"]), 20, _fade(UiKit.BLOOD.lightened(0.2), k))
		elif G.bank < int(u["cost"]):
			UiKit.text(self, Vector2(dr.position.x + 20, sy), "%d more motes needed." % (int(u["cost"]) - G.bank), 20, _fade(UiKit.BLOOD.lightened(0.2), k))
		else:
			var kw := UiKit.key(self, Vector2(dr.position.x + 20, sy + 2), "jump", 20, k)
			UiKit.text(self, Vector2(dr.position.x + 28 + kw, sy), "Offer %d motes" % int(u["cost"]), 20, _fade(UiKit.SOUL, k))
	else:
		UiKit.paragraph(self, dr.position + Vector2(20, 20), "Step back into the dark.", 360.0, 30, _fade(UiKit.DIM, k))
	_hints(k)

func _stat_rows(victory: bool) -> Array:
	var rows := [["Time", UiKit.fmt_time(G.run_ticks)], ["Areas cleared", str(G.areas_cleared)], ["Foes slain", str(G.kills)],
		["Brass gathered", UiKit.fmt_num(G.gold_earned)], ["Motes banked", str(G.motes_banked)]]
	if not victory and run.lost_motes > 0:
		rows.append(["Motes lost", str(run.lost_motes)])
	if G.difficulty > 0:
		rows.append(["Gloam", ROMAN[G.difficulty]])
	return rows

func _draw_end(k: float, victory: bool) -> void:
	_dim(k, 0.55)
	var title := "THE BELL IS SILENT" if victory else "YOU HAVE FALLEN"
	var col := UiKit.BRASS.lerp(Color("ffe6a8"), 0.3) if victory else Color("e0525a")
	var y := 78.0 - (1.0 - k) * 14.0
	UiKit.text(self, Vector2(640, y), title, 100, _fade(col, k), 0)
	UiKit.rule(self, Vector2(640, y + 106), 300.0 * k + 20.0, _fade(UiKit.BRASS_D, k))
	var sub := "Dawn finds the ramparts quiet." if victory else "The gloam keeps what you carried."
	UiKit.text(self, Vector2(640, y + 120), sub, 30, _fade(UiKit.DIM, k), 0)
	var rows := _stat_rows(victory)
	var ph := 28.0 + rows.size() * 34.0
	var pr := Rect2(640 - 230, y + 172, 460, ph)
	UiKit.panel(self, pr, _fade(UiKit.PANEL, k), _fade(UiKit.BRASS_D, k))
	var ry := pr.position.y + 12.0
	for i in rows.size():
		var show := clampf((t - 0.3 - i * 0.12) / 0.25, 0.0, 1.0) * k
		UiKit.text(self, Vector2(pr.position.x + 28, ry), String(rows[i][0]), 30, _fade(UiKit.DIM, show))
		var vc := UiKit.PALE
		if rows[i][0] == "Motes lost":
			vc = UiKit.BLOOD.lightened(0.2)
		elif rows[i][0] == "Motes banked":
			vc = UiKit.SOUL
		UiKit.text(self, Vector2(pr.end.x - 28, ry), String(rows[i][1]), 30, _fade(vc, show), 1)
		ry += 34.0
	var my := pr.end.y + 22.0
	if victory and run.new_gloam:
		UiKit.text(self, Vector2(640, my), "Gloam %s unlocked: a harder descent awaits." % ROMAN[G.max_difficulty], 30, _fade(UiKit.CURSE.lightened(0.2), k), 0)
		my += 40.0
	for i in items.size():
		_item_row(i, Vector2(640 - 170, my), 340.0, k)
		my += 50.0

func _draw_map(k: float) -> void:
	_dim(k, 0.8)
	var travel := mode == "travel"
	var title := String(run.area.get("title", "Map")).to_upper()
	UiKit.text(self, Vector2(640, 26), title, 60, _fade(UiKit.BRASS, k), 0)
	UiKit.rule(self, Vector2(640, 94), 320.0, _fade(UiKit.BRASS_D, k))
	var area := Rect2(70, 122, 1140, 500)
	var chosen: Thing = ways[sel] if travel and sel < ways.size() else null
	hud.map.update()
	hud.map.draw_full(self, area, _time, chosen)
	var y := 720.0 - 44.0
	if travel:
		var x := 640.0 - 260.0
		x += UiKit.key(self, Vector2(x, y), "left", 20, k) + 4.0
		x += UiKit.key(self, Vector2(x, y), "right", 20, k) + 8.0
		x += UiKit.text(self, Vector2(x, y - 1), "Choose a waystone", 20, _fade(UiKit.DIM, k)) + 28.0
		x += UiKit.key(self, Vector2(x, y), "jump", 20, k) + 8.0
		x += UiKit.text(self, Vector2(x, y - 1), "Travel", 20, _fade(UiKit.DIM, k)) + 28.0
		x += UiKit.key(self, Vector2(x, y), "pause", 20, k) + 8.0
		UiKit.text(self, Vector2(x, y - 1), "Stay", 20, _fade(UiKit.DIM, k))
	else:
		var x := 640.0 - 330.0
		for lg: Array in [["Waystone", UiKit.SOUL], ["Gate", Color(0.85, 0.9, 1.0)], ["Chest", Color(1.0, 0.85, 0.35)], ["Fountain", UiKit.GOOD], ["Merchant", Color(1.0, 0.6, 0.75)]]:
			draw_rect(Rect2(x, y + 6, 12, 12), _fade(lg[1], k))
			x += 20.0
			x += UiKit.text(self, Vector2(x, y - 1), String(lg[0]), 20, _fade(UiKit.DIM, k)) + 24.0
		x += UiKit.key(self, Vector2(x, y), "pause", 20, k) + 8.0
		UiKit.text(self, Vector2(x, y - 1), "Close", 20, _fade(UiKit.DIM, k))

func _draw_loading(k: float) -> void:
	if loading_title == "":
		return
	var kk := clampf((k - 0.5) * 2.0, 0.0, 1.0)
	UiKit.text(self, Vector2(640, 268), loading_title, 80, _fade(UiKit.PALE, kk), 0)
	UiKit.rule(self, Vector2(640, 356), 260.0, _fade(UiKit.BRASS_D, kk))
	UiKit.text(self, Vector2(640, 370), loading_sub, 30, _fade(UiKit.DIM, kk), 0)
	if run.state == Run.S.LOADING:
		UiKit.text(self, Vector2(640, 600), run.tip, 20, _fade(UiKit.DIM, kk), 0)
		var c := Vector2(640, 520)
		var ang := _time * 2.4
		for i in 4:
			var d := Vector2(cos(ang + i * PI * 0.5), sin(ang + i * PI * 0.5)) * 14.0
			draw_rect(Rect2(c + d - Vector2(3, 3), Vector2(6, 6)), _fade(UiKit.BRASS, kk * (0.4 + 0.6 * float(i == int(_time * 6.0) % 4))))
