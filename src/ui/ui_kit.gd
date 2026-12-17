class_name UiKit
## Shared look for every screen: colours, the pixel font and a few drawing helpers.
## All UI is drawn at 1280x720 on integer pixels; text sizes are multiples of 10 so the font stays crisp.

const INK := Color("0a0b14")
const PANEL := Color(0.050, 0.055, 0.095, 0.93)
const PANEL_LITE := Color(0.10, 0.11, 0.17, 0.95)
const BRASS := Color("d2ab5f")
const BRASS_D := Color("75603a")
const PALE := Color("ece7da")
const DIM := Color("9390a3")
const FAINT := Color("5d5b6e")
const SOUL := Color("7fe0ff")
const BLOOD := Color("d8433f")
const BLOOD_D := Color("7a1f26")
const RALLY := Color("f0a13a")
const GOOD := Color("86e08f")
const CURSE := Color("c478ff")
const STAT_COL := {"fury": Color("ff6a55"), "finesse": Color("b58cff"), "fortitude": Color("6fe08f")}

const KEY_NAMES := {KEY_SPACE: "SPACE", KEY_SHIFT: "SHIFT", KEY_ENTER: "ENTER", KEY_ESCAPE: "ESC", KEY_TAB: "TAB",
	KEY_LEFT: "<", KEY_RIGHT: ">", KEY_UP: "^", KEY_DOWN: "v"}
const PAD_NAMES := {"jump": "A", "roll": "B", "attack": "X", "attack2": "Y", "heal": "LB", "interact": "RB", "map": "BACK",
	"pause": "START", "skill1": "LT", "skill2": "RT", "left": "<", "right": ">", "up": "^", "down": "v"}
const ACTION_LABELS := {"left": "Move left", "right": "Move right", "up": "Climb / aim up", "down": "Drop / aim down", "jump": "Jump (twice in the air)",
	"roll": "Dodge roll", "attack": "Main weapon", "attack2": "Second weapon", "skill1": "Skill 1", "skill2": "Skill 2",
	"heal": "Drink a phial", "interact": "Use / pick up", "map": "Map", "pause": "Pause"}

static var font: FontFile

static func ensure() -> void:
	if font != null:
		return
	font = load("res://assets/fonts/jersey10.woff").duplicate()
	font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	font.hinting = TextServer.HINTING_NONE

static func width(s: String, size: int = 30) -> float:
	ensure()
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

## Draws text with a soft drop shadow. `pos` is the top-left (align -1), top-centre (0) or top-right (1) of the line.
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int = 30, col: Color = PALE, align: int = -1, shadow: bool = true) -> float:
	ensure()
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x
	if align == 0:
		x -= w * 0.5
	elif align == 1:
		x -= w
	var at := Vector2(roundf(x), roundf(pos.y + font.get_ascent(size)))
	if shadow:
		var sh := maxf(2.0, size / 15.0)
		ci.draw_string(font, at + Vector2(0, sh), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(INK.r, INK.g, INK.b, col.a * 0.85))
	ci.draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return w

## Text with a full dark outline, for words floating over the world.
static func text_outlined(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align: int = 0) -> void:
	ensure()
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x - (w * 0.5 if align == 0 else (w if align == 1 else 0.0))
	var at := Vector2(roundf(x), roundf(pos.y + font.get_ascent(size)))
	var o := 2.0
	var oc := Color(INK.r, INK.g, INK.b, col.a)
	for d: Vector2 in [Vector2(-o, 0), Vector2(o, 0), Vector2(0, -o), Vector2(0, o), Vector2(-o, -o), Vector2(o, -o), Vector2(-o, o), Vector2(o, o)]:
		ci.draw_string(font, at + d, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, oc)
	ci.draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

## Word-wraps `s` to `max_w` and draws it; returns the height used.
static func paragraph(ci: CanvasItem, pos: Vector2, s: String, max_w: float, size: int = 20, col: Color = DIM, align: int = -1) -> float:
	ensure()
	var words := s.split(" ")
	var line := ""
	var y := pos.y
	var lh := size + 4.0
	for wd in words:
		var trial := wd if line == "" else line + " " + wd
		if width(trial, size) > max_w and line != "":
			text(ci, Vector2(pos.x, y), line, size, col, align)
			y += lh
			line = wd
		else:
			line = trial
	if line != "":
		text(ci, Vector2(pos.x, y), line, size, col, align)
		y += lh
	return y - pos.y

## A dark plate with a two-tone brass frame and notched corners.
static func panel(ci: CanvasItem, r: Rect2, fill: Color = PANEL, edge: Color = BRASS_D, glow: Color = Color(0, 0, 0, 0)) -> void:
	r = Rect2(r.position.round(), r.size.round())
	ci.draw_rect(Rect2(r.position + Vector2(0, 4), r.size), Color(0, 0, 0, 0.35 * fill.a))
	ci.draw_rect(r, fill)
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x, 2)), Color(1, 1, 1, 0.04 * fill.a))
	_frame(ci, r, edge, 2.0)
	var c := edge.lightened(0.25)
	for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
		var p := r.position + corner * r.size
		var sx := 1.0 if corner.x == 0.0 else -1.0
		var sy := 1.0 if corner.y == 0.0 else -1.0
		ci.draw_rect(Rect2(p + Vector2(-2 if sx > 0 else -4, -2 if sy > 0 else -4), Vector2(6, 6)), c)
		ci.draw_rect(Rect2(p + Vector2(0 if sx > 0 else -2, 0 if sy > 0 else -2), Vector2(2, 2)), INK)
	if glow.a > 0.0:
		_frame(ci, r.grow(2.0), glow, 2.0)

static func _frame(ci: CanvasItem, r: Rect2, col: Color, t: float) -> void:
	ci.draw_rect(Rect2(r.position, Vector2(r.size.x, t)), col)
	ci.draw_rect(Rect2(r.position + Vector2(0, r.size.y - t), Vector2(r.size.x, t)), col)
	ci.draw_rect(Rect2(r.position, Vector2(t, r.size.y)), col)
	ci.draw_rect(Rect2(r.position + Vector2(r.size.x - t, 0), Vector2(t, r.size.y)), col)

static func frame(ci: CanvasItem, r: Rect2, col: Color, t: float = 2.0) -> void:
	_frame(ci, Rect2(r.position.round(), r.size.round()), col, t)

## Thin ornamental rule with a diamond in the middle.
static func rule(ci: CanvasItem, centre: Vector2, half_w: float, col: Color = BRASS_D) -> void:
	centre = centre.round()
	ci.draw_rect(Rect2(centre.x - half_w, centre.y, half_w - 10.0, 2), col)
	ci.draw_rect(Rect2(centre.x + 10.0, centre.y, half_w - 10.0, 2), col)
	ci.draw_colored_polygon(PackedVector2Array([centre + Vector2(0, -5), centre + Vector2(6, 1), centre + Vector2(0, 7), centre + Vector2(-6, 1)]), col.lightened(0.2))

static func icon(ci: CanvasItem, tex: Texture2D, pos: Vector2, scale: float = 2.0, mod: Color = Color.WHITE) -> void:
	ci.draw_texture_rect(tex, Rect2(pos.round(), tex.get_size() * scale), false, mod)

static func key_name(action: String) -> String:
	if Inp.using_pad:
		return PAD_NAMES.get(action, "?")
	var k: int = Inp.ACTIONS[action][0]
	if KEY_NAMES.has(k):
		return KEY_NAMES[k]
	return OS.get_keycode_string(k)

## A key cap with the bound key's name. `pos` is its top-left; returns the width drawn.
static func key(ci: CanvasItem, pos: Vector2, action: String, size: int = 20, alpha: float = 1.0) -> float:
	var s := key_name(action)
	var w := maxf(size + 6.0, width(s, size) + 12.0)
	var h := size + 6.0
	pos = pos.round()
	ci.draw_rect(Rect2(pos + Vector2(0, 2), Vector2(w, h)), Color(0.0, 0.0, 0.0, 0.5 * alpha))
	ci.draw_rect(Rect2(pos, Vector2(w, h)), Color(0.84, 0.82, 0.76, alpha))
	ci.draw_rect(Rect2(pos + Vector2(2, 2), Vector2(w - 4, h - 6)), Color(0.96, 0.95, 0.90, alpha))
	text(ci, pos + Vector2(w * 0.5, 0.0), s, size, Color(0.10, 0.10, 0.16, alpha), 0, false)
	return w

static func fmt_time(ticks: int) -> String:
	var s := ticks / 60
	return "%d:%02d" % [s / 60, s % 60]

static func fmt_num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
