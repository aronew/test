class_name Level extends RefCounted
## Collision grid of one generated level plus its rooms and markers.

const AIR := 0
const SOLID := 1
const ONEWAY := 2
const LADDER := 3
const INVIS := 4      # blocks, never drawn
const ROLLGAP := 5    # passable only while dodge-rolling
const BREAK := 6      # breakable floor (solid until broken)
const DOOR := 7       # dynamic blocker (gates, arena barriers)

const CHARS := {".": AIR, "#": SOLID, "=": ONEWAY, "H": LADDER, "i": INVIS, "r": ROLLGAP, "B": BREAK, "D": DOOR}

var w := 0
var h := 0
var cells := PackedByteArray()
var rooms: Array = []        # dictionaries from the generator
var markers: Array = []      # {type, x, y, room}
var mobs: Array = []         # {kind, x, y, room, tier, elite}
var room_at := PackedInt32Array()   # room index per cell, -1 outside rooms
var seed := 0
var recipe := ""
var group := ""
var version := 0             # bumped whenever cells change, so renderers can refresh

static func from_rows(rows: Array) -> Level:
	var L := Level.new()
	L.h = rows.size()
	L.w = String(rows[0]).length()
	L.cells.resize(L.w * L.h)
	for y in L.h:
		var r: String = rows[y]
		for x in L.w:
			L.cells[y * L.w + x] = CHARS.get(r[x] if x < r.length() else "#", AIR)
	L.room_at.resize(L.w * L.h)
	L.room_at.fill(-1)
	return L

static func from_gen(d: Dictionary) -> Level:
	var L := from_rows(d["grid"])
	L.rooms = d.get("rooms", [])
	L.markers = d.get("loot", [])
	L.mobs = d.get("mobs", [])
	L.seed = int(d.get("seed", 0))
	L.recipe = String(d.get("recipe", ""))
	L.group = String(d.get("group", ""))
	for i in L.rooms.size():
		var r: Dictionary = L.rooms[i]
		for y in range(int(r["y"]), int(r["y"]) + int(r["h"])):
			for x in range(int(r["x"]), int(r["x"]) + int(r["w"])):
				L.room_at[y * L.w + x] = i
	return L

func t(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= w or y >= h:
		return SOLID
	return cells[y * w + x]

func set_t(x: int, y: int, v: int) -> void:
	if x < 0 or y < 0 or x >= w or y >= h:
		return
	cells[y * w + x] = v
	version += 1

## Blocks bodies from every side.
func solid(x: int, y: int) -> bool:
	var c := t(x, y)
	return c == SOLID or c == INVIS or c == BREAK or c == DOOR or c == ROLLGAP

func solid_roll(x: int, y: int) -> bool:
	var c := t(x, y)
	return c == SOLID or c == INVIS or c == BREAK or c == DOOR

## Drawn wall (not invisible).
func wall(x: int, y: int) -> bool:
	var c := t(x, y)
	return c == SOLID or c == BREAK

func oneway(x: int, y: int) -> bool:
	var c := t(x, y)
	if c == ONEWAY:
		return true
	return c == LADDER and t(x, y - 1) != LADDER and not solid(x, y - 1)

func ladder(x: int, y: int) -> bool:
	return t(x, y) == LADDER

## Something to stand on at the top of cell (x, y).
func floor_at(x: int, y: int) -> bool:
	return solid(x, y) or oneway(x, y)

func room_index(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= w or y >= h:
		return -1
	return room_at[y * w + x]

## First solid row at or below cell (x, y); h if none.
func ground_y(x: int, y: int) -> int:
	var yy := y
	while yy < h and not floor_at(x, yy):
		yy += 1
	return yy

## Clear line of sight between two cell-space points (solid cells block).
func los(a: Vector2, b: Vector2) -> bool:
	var d := b - a
	var n := int(ceil(maxf(absf(d.x), absf(d.y)) * 2.0))
	if n <= 0:
		return true
	for i in range(1, n):
		var q := a + d * (float(i) / n)
		if solid(int(floor(q.x)), int(floor(q.y))):
			return false
	return true
