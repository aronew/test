class_name MapView extends RefCounted
## The explored-map picture: one pixel per cell, filled in room by room as the hero discovers them.
## Draws a mini-map window around the hero and the full map with waystones for travel.

const C_AIR := Color(0.33, 0.40, 0.62, 0.92)
const C_EDGE := Color(0.62, 0.70, 0.92, 1.0)
const C_ONEWAY := Color(0.78, 0.70, 0.52, 1.0)
const C_LADDER := Color(0.66, 0.50, 0.34, 1.0)
const C_DOOR := Color(0.95, 0.75, 0.35, 1.0)

var world: World
var img: Image
var tex: ImageTexture
var _level: Level = null
var _drawn := {}
var _version := -1

func update() -> void:
	var L := world.level
	if L == null:
		return
	if L != _level:
		_level = L
		_drawn = {}
		_version = L.version
		img = Image.create(maxi(1, L.w), maxi(1, L.h), false, Image.FORMAT_RGBA8)
		tex = ImageTexture.create_from_image(img)
		world.map_dirty = true
	if not world.map_dirty and L.version == _version:
		return
	var redo := L.version != _version
	_version = L.version
	world.map_dirty = false
	var changed := false
	for ri: int in world.seen_rooms:
		if _drawn.has(ri) and not redo:
			continue
		_drawn[ri] = true
		_paint_room(L, L.rooms[ri])
		changed = true
	if changed:
		tex.update(img)

func _paint_room(L: Level, r: Dictionary) -> void:
	var x0 := int(r["x"])
	var y0 := int(r["y"])
	for y in range(y0, y0 + int(r["h"])):
		for x in range(x0, x0 + int(r["w"])):
			if x < 0 or y < 0 or x >= L.w or y >= L.h:
				continue
			var t := L.t(x, y)
			var c := Color(0, 0, 0, 0)
			match t:
				Level.AIR, Level.ROLLGAP:
					c = C_AIR
					if L.solid(x, y + 1) or L.solid(x, y - 1) or L.solid(x - 1, y) or L.solid(x + 1, y):
						c = C_EDGE
				Level.ONEWAY:
					c = C_ONEWAY
				Level.LADDER:
					c = C_LADDER
				Level.DOOR:
					c = C_DOOR
			img.set_pixel(x, y, c)

func seen_at(cell: Vector2) -> bool:
	if _level == null:
		return false
	var ri := _level.room_index(int(cell.x), int(cell.y - 0.5))
	return ri >= 0 and world.seen_rooms.has(ri)

## Things worth a mark: {p (cells), kind, col, thing}
func marks() -> Array:
	var out: Array = []
	for t: Thing in world.things:
		if not is_instance_valid(t) or t.dead or not seen_at(t.p):
			continue
		match t.kind:
			"teleporter":
				out.append({"p": t.p, "kind": "way", "col": UiKit.SOUL if t.used else Color(0.45, 0.5, 0.65), "thing": t})
			"exit":
				out.append({"p": t.p, "kind": "exit", "col": (t.data.get("tint", Color.WHITE) as Color).lightened(0.3), "thing": t})
			"chest", "chest_paid", "chest_cursed":
				if not t.used:
					out.append({"p": t.p, "kind": "dot", "col": UiKit.CURSE if t.kind == "chest_cursed" else Color(1.0, 0.85, 0.35), "thing": t})
			"fountain":
				if not t.used:
					out.append({"p": t.p, "kind": "dot", "col": UiKit.GOOD, "thing": t})
			"stall":
				out.append({"p": t.p, "kind": "dot", "col": Color(1.0, 0.6, 0.75), "thing": t})
			"altar":
				out.append({"p": t.p, "kind": "dot", "col": Color(0.6, 0.95, 1.0), "thing": t})
			"lock_key", "lock_rune":
				out.append({"p": t.p, "kind": "lock", "col": Color(1.0, 0.8, 0.4) if t.kind == "lock_key" else Color(0.5, 0.9, 1.0), "thing": t})
	return out

func _mark(ci: CanvasItem, at: Vector2, m: Dictionary, s: float, t: float) -> void:
	var col: Color = m["col"]
	match String(m["kind"]):
		"way":
			var r := maxf(4.0, s * 1.2)
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r - 1), at + Vector2(r + 1, 0), at + Vector2(0, r + 1), at + Vector2(-r - 1, 0)]), UiKit.INK)
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r + 1), at + Vector2(r - 1, 0), at + Vector2(0, r - 1), at + Vector2(-r + 1, 0)]), col)
		"exit":
			var w := maxf(4.0, s * 1.2)
			ci.draw_rect(Rect2(at + Vector2(-w - 1, -w * 2.0 - 1), Vector2(w * 2 + 2, w * 2 + 2)), UiKit.INK)
			ci.draw_rect(Rect2(at + Vector2(-w, -w * 2.0), Vector2(w * 2, w * 2)), col)
			ci.draw_rect(Rect2(at + Vector2(-w + 2, -w * 2.0 + 2), Vector2(w * 2 - 4, w * 2 - 2)), UiKit.INK.lerp(col, 0.3 + 0.2 * sin(t * 3.0)))
		"lock":
			ci.draw_rect(Rect2(at + Vector2(-2, -s * 2.0), Vector2(4, s * 2.0)), col)
		_:
			var r := maxf(3.0, s * 0.8)
			ci.draw_rect(Rect2(at - Vector2(r + 1, r + 1), Vector2(r * 2 + 2, r * 2 + 2)), UiKit.INK)
			ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r * 2, r * 2)), col)

## Mini-map: a `cells`-sized window around the hero drawn into `rect`.
func draw_mini(ci: CanvasItem, rect: Rect2, cells: Vector2, t: float) -> void:
	if tex == null or world.hero == null:
		return
	var s := rect.size.x / cells.x
	var hp := world.hero.p + Vector2(0, -0.8)
	var origin := (hp - cells * 0.5).floor()
	origin.x = clampf(origin.x, -4.0, maxf(-4.0, _level.w + 4.0 - cells.x))
	origin.y = clampf(origin.y, -4.0, maxf(-4.0, _level.h + 4.0 - cells.y))
	var src := Rect2(origin, cells).intersection(Rect2(0, 0, _level.w, _level.h))
	if src.size.x > 0 and src.size.y > 0:
		var dst := Rect2(rect.position + (src.position - origin) * s, src.size * s)
		ci.draw_texture_rect_region(tex, dst, src)
	for m: Dictionary in marks():
		var at := rect.position + ((m["p"] as Vector2) - origin) * s
		if rect.grow(-4.0).has_point(at):
			_mark(ci, at.round(), m, s * 0.75, t)
	var ha := (rect.position + (hp - origin) * s).round()
	var pulse := 0.6 + 0.4 * sin(t * 6.0)
	ci.draw_rect(Rect2(ha - Vector2(4, 4), Vector2(8, 8)), UiKit.INK)
	ci.draw_rect(Rect2(ha - Vector2(3, 3), Vector2(6, 6)), Color(1, 1, 1, pulse).lerp(Color(1.0, 0.85, 0.5), 0.3))

## Scale and origin that fit the whole level inside `area`.
func full_layout(area: Rect2) -> Dictionary:
	var s := floorf(minf(area.size.x / maxf(1.0, _level.w), area.size.y / maxf(1.0, _level.h)))
	s = clampf(s, 2.0, 6.0)
	var size := Vector2(_level.w, _level.h) * s
	return {"s": s, "pos": (area.position + (area.size - size) * 0.5).round(), "size": size}

func draw_full(ci: CanvasItem, area: Rect2, t: float, selected: Thing = null) -> void:
	if tex == null:
		return
	var lay := full_layout(area)
	var s: float = lay["s"]
	var pos: Vector2 = lay["pos"]
	ci.draw_texture_rect(tex, Rect2(pos, lay["size"]), false)
	for m: Dictionary in marks():
		var at := (pos + (m["p"] as Vector2) * s + Vector2(0, -s * 0.5)).round()
		_mark(ci, at, m, s, t)
		if selected != null and m["thing"] == selected:
			var r := 12.0 + 3.0 * sin(t * 6.0)
			UiKit.frame(ci, Rect2(at - Vector2(r, r), Vector2(r * 2, r * 2)), UiKit.PALE, 2.0)
	if world.hero:
		var ha := (pos + (world.hero.p + Vector2(0, -0.8)) * s).round()
		var pulse := 0.6 + 0.4 * sin(t * 6.0)
		ci.draw_rect(Rect2(ha - Vector2(5, 5), Vector2(10, 10)), UiKit.INK)
		ci.draw_rect(Rect2(ha - Vector2(4, 4), Vector2(8, 8)), Color(1.0, 0.92, 0.7, pulse))
