class_name Reach extends RefCounted
## Whole-level traversal model: where the hero can stand, and which moves lead from one place to the next.
##
## The level kit proves each room template on its own; nothing proved the stitched level, so joined rooms could
## hold ledges nobody can climb and pits nobody can leave. This model is deliberately cautious: it only knows
## moves a person lands with loose timing from a standing start (tests/envelope.gd measures them on the real
## controller and fails if this table promises more). What it says is reachable, is; Mend then adds ladders and
## platforms until every place the hero can fall into has a way back and everything placed can be reached.
##
## Pure data, safe on a worker thread.

# moves
const WALK := 1       # to the next cell of the same floor
const FALL := 2       # step off an edge, straight down the next column
const DROP := 3       # down + jump through a one-way platform
const JUMP := 4       # jump (and second jump) to a platform or ledge, pulled up when just short
const ROLL := 5       # roll through a low gap
const GRAB := 6       # floor -> ladder (jumping to it when it hangs)
const CLIMB := 7      # ladder -> ladder, one cell
const TOP := 8        # ladder -> standing on its top
const DOWN := 9       # standing on a ladder top -> ladder
const FOOT := 10      # ladder -> the floor it ends on
const SIDE := 11      # ladder -> floor beside it
const LFALL := 12     # ladder -> let go, straight down (own column or the next)
const LEAP := 13      # ladder -> jump off sideways onto a floor two or three cells away, level with the feet
const KIND_NAMES := ["", "walk", "fall", "drop", "jump", "roll", "grab", "climb", "top", "down", "foot", "side", "let go", "leap"]

const SEAL := 8       # cell type, input only: a door that takes an ability the player may never have
const BREAKS := 1     # lock kinds a state can have open
const KEYS := 2
const SEALS := 4
const OPEN_ALL := 7

const DY_MIN := -5
const DY_MAX := 8
const DX_MAX := 9
## Spare rows of headroom a jump needs above the standing room of its higher end, by rise (row) and distance
## (column); -1 = not a move to rely on. PLATFORM: onto a one-way platform hanging in the air. LEDGE: onto solid
## ground. WALL: onto solid ground that tops a wall reaching down to the jumper's own floor (leaning on the wall
## all the way up makes the catch surer). Written by `tools/t.sh envelope --measure` + tools/jumptable.py.
const JUMP_PLATFORM := [
	[-1, -1, -1, -1, -1, -1, -1, -1, -1, -1],   # -5
	[0, 0, 0, 0, 0, -1, -1, -1, -1, -1],   # -4
	[0, 0, 0, 0, 0, 1, 1, -1, -1, -1],   # -3
	[0, 0, 0, 0, 1, 1, 2, -1, -1, -1],   # -2
	[0, 0, 0, 0, 0, 1, 1, 2, -1, -1],   # -1
	[-1, 0, 1, 1, 1, 2, 2, 3, -1, -1],   # +0
	[-1, 0, 0, 1, 1, 1, 2, 2, 3, -1],   # +1
	[-1, 0, 0, 0, 1, 1, 1, 2, 2, -1],   # +2
	[-1, 0, 0, 0, 0, 1, 1, 1, 2, 3],   # +3
	[-1, 0, 0, 0, 0, 1, 1, 1, 2, 2],   # +4
	[-1, 0, 0, 0, 0, 0, 1, 1, 1, 2],   # +5
	[-1, 0, 0, 0, 0, 0, 0, 1, 1, 2],   # +6
	[-1, 0, 0, 0, 0, 0, 0, 1, 1, 1],   # +7
	[-1, 0, 0, 0, 0, 0, 0, 0, 1, 1],   # +8
]
const JUMP_LEDGE := [
	[-1, -1, -1, -1, -1, -1, -1, -1, -1, -1],   # -5
	[-1, 0, 0, 0, 0, 0, -1, -1, -1, -1],   # -4
	[-1, 0, 0, 0, 0, 1, 1, -1, -1, -1],   # -3
	[-1, 0, 0, 0, 0, 1, 2, 2, -1, -1],   # -2
	[-1, 0, 0, 0, 0, 0, 1, 1, -1, -1],   # -1
	[-1, 0, 0, 0, 1, 1, 1, 2, 3, -1],   # +0
	[-1, 0, 0, 0, 1, 1, 1, 2, 2, 3],   # +1
	[-1, 0, 0, 0, 0, 1, 1, 1, 2, 2],   # +2
	[-1, 0, 0, 0, 0, 0, 1, 1, 1, 2],   # +3
	[-1, 0, 0, 0, 0, 0, 1, 1, 1, 2],   # +4
	[-1, 0, 0, 0, 0, 0, 0, 1, 1, 1],   # +5
	[-1, 0, 0, 0, 0, 0, 0, 1, 1, 1],   # +6
	[-1, 0, 0, 0, 0, 0, 0, 0, 1, 1],   # +7
	[-1, 0, 0, 0, 0, 0, 0, 0, 0, 1],   # +8
]
const JUMP_WALL := [
	[-1, 0, 0, 0, 0, -1, -1, -1, -1, -1],   # -5
	[-1, 0, 0, 0, 0, 0, -1, -1, -1, -1],   # -4
	[-1, 0, 0, 0, 0, 1, 1, -1, -1, -1],   # -3
	[-1, 0, 0, 0, 0, 1, 2, 2, -1, -1],   # -2
	[-1, 0, 0, 0, 0, 0, 1, 1, -1, -1],   # -1
	[-1, 0, 0, 0, 1, 1, 1, 2, 3, -1],   # +0
	[-1, 0, 0, 0, 1, 1, 1, 2, 2, 3],   # +1
	[-1, 0, 0, 0, 0, 1, 1, 1, 2, 2],   # +2
	[-1, 0, 0, 0, 0, 0, 1, 1, 1, 2],   # +3
	[-1, 0, 0, 0, 0, 0, 1, 1, 1, 2],   # +4
	[-1, 0, 0, 0, 0, 0, 0, 1, 1, 1],   # +5
	[-1, 0, 0, 0, 0, 0, 0, 1, 1, 1],   # +6
	[-1, 0, 0, 0, 0, 0, 0, 0, 1, 1],   # +7
	[-1, 0, 0, 0, 0, 0, 0, 0, 0, 1],   # +8
]
const LONG_JUMP := 4          # from this distance on, the landing must be two cells wide
const STONE_ROWS := 2         # floors this many rows down from the lower end of a hop can catch it on the way
const LEAP_MAX := 3           # a jump off a ladder reaches a floor this many cells to the side
const HOP_TWICE := 3          # from this distance on, a hop may need its second tap (a late start does that)
const HANG_MAX := 4           # a hanging ladder's lowest rung may be this many cells above the floor's body row
const ROLL_MAX := 14          # longest low passage

var w := 0
var h := 0
var n := 0                     # cells; a ladder node is n + cell
var open_state := false       # every lock open
var state := 0                # which kinds of lock are open: BREAKS | KEYS | SEALS
var typ := PackedByteArray()   # Level cell types, with doors and breakables taken out in the open state
var blk := PackedByteArray()   # blocks a standing body
var rblk := PackedByteArray()  # blocks a rolling body
var plat := PackedByteArray()  # one-way surface: platform or ladder top
var lad := PackedByteArray()
var st := PackedByteArray()    # 0 no footing, 1 stands on solid, 2 stands on a one-way surface
var shut := PackedInt32Array() # cells of this column, from the top down to here, that a jump may not pass
var run := PackedInt32Array()  # floor run of a standable cell (-1 otherwise): cells one can walk between
var nxt := PackedInt32Array()  # next standable column at or after this one in the row (w when none)
var prv := PackedInt32Array()  # last standable column at or before this one in the row (-1 when none)
var runs := 0
var e_from := PackedInt32Array()
var e_to := PackedInt32Array()
var e_kind := PackedByteArray()
var _fi := PackedInt32Array()  # forward CSR
var _fe := PackedInt32Array()
var _ri := PackedInt32Array()  # reverse CSR
var _re := PackedInt32Array()
var _sealed := false
var _linked := {}              # run pairs already joined by a jump
var _jp := PackedInt32Array()  # flattened jump tables
var _jl := PackedInt32Array()
var _jw := PackedInt32Array()
var ms := 0

## `cells` are Level cell types. open: locks, hidden walls and breakable floors are gone; otherwise they stand.
static func of(cells: PackedByteArray, w_: int, h_: int, open: bool) -> Reach:
	return of_state(cells, w_, h_, OPEN_ALL if open else 0)

## The same for one state of the locks: `mask` says which kinds are open (BREAKS: breakable floors and hidden
## walls, KEYS: key doors, SEALS: doors that take an ability, given as SEAL cells).
static func of_state(cells: PackedByteArray, w_: int, h_: int, mask: int) -> Reach:
	var r := Reach.new()
	var t0 := Time.get_ticks_msec()
	r.w = w_
	r.h = h_
	r.n = w_ * h_
	r.state = mask
	r.open_state = mask == OPEN_ALL
	r._tables()
	r._classify(cells)
	r._edges(0, 0, w_, h_)
	r.ms = Time.get_ticks_msec() - t0
	return r

static func of_level(L: Level, open: bool) -> Reach:
	return of(L.cells, L.w, L.h, open)

func _tables() -> void:
	var cols := DX_MAX + 1
	_jp.resize((DY_MAX - DY_MIN + 1) * cols)
	_jl.resize(_jp.size())
	_jw.resize(_jp.size())
	for i in DY_MAX - DY_MIN + 1:
		for j in cols:
			_jp[i * cols + j] = int(JUMP_PLATFORM[i][j])
			_jl[i * cols + j] = int(JUMP_LEDGE[i][j])
			_jw[i * cols + j] = int(JUMP_WALL[i][j])

# ------------------------------------------------------------------ cells
func _classify(cells: PackedByteArray) -> void:
	typ = cells.duplicate()
	blk.resize(n)
	rblk.resize(n)
	plat.resize(n)
	lad.resize(n)
	st.resize(n)
	shut.resize(n)
	run.resize(n)
	nxt.resize(n)
	prv.resize(n)
	for i in n:
		var c := typ[i]
		if c >= Level.BREAK:
			if (c == Level.BREAK and state & BREAKS != 0) or (c == Level.DOOR and state & KEYS != 0) or (c == SEAL and state & SEALS != 0):
				c = Level.AIR
			elif c == SEAL:
				c = Level.DOOR        # (from here on a seal is a door like any other)
			typ[i] = c
		var hard := c == Level.SOLID or c == Level.INVIS or c == Level.BREAK or c == Level.DOOR
		rblk[i] = 1 if hard else 0
		blk[i] = 1 if (hard or c == Level.ROLLGAP) else 0
		lad[i] = 1 if c == Level.LADDER else 0
	_surfaces(0, 0, w, h)

## Everything derived from the cell types, for the cells of a rectangle (whole columns are redone for `shut`).
func _surfaces(x0: int, y0: int, x1: int, y1: int) -> void:
	x0 = maxi(x0, 0)
	y0 = maxi(y0, 0)
	x1 = mini(x1, w)
	y1 = mini(y1, h)
	for y in range(y0, y1):
		for x in range(x0, x1):
			var i := y * w + x
			var c := typ[i]
			var p := 0
			if c == Level.ONEWAY:
				p = 1
			elif c == Level.LADDER and y > 0 and typ[i - w] != Level.LADDER and blk[i - w] == 0:
				p = 1
			plat[i] = p
	for y in range(y0, y1):
		for x in range(x0, x1):
			var i := y * w + x
			var s := 0
			if y >= 2 and (blk[i] == 1 or plat[i] == 1) and blk[i - w] == 0 and blk[i - 2 * w] == 0:
				s = 1 if blk[i] == 1 else 2
			st[i] = s
	for x in range(x0, x1):
		var acc := 0
		for y in h:
			var i := y * w + x
			if blk[i] == 1 or plat[i] == 1:
				acc += 1
			shut[i] = acc
	for y in range(y0, y1):
		var next := w
		var rid := -1
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			if st[i] != 0:
				next = x
			nxt[i] = next
		var last := -1
		for x in w:
			var i := y * w + x
			if st[i] == 0:
				run[i] = -1
				rid = -1
			else:
				if rid < 0:
					rid = runs
					runs += 1
				run[i] = rid
				last = x
			prv[i] = last

func stand(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h and st[y * w + x] != 0

func node(x: int, y: int) -> int:
	return y * w + x

func ladder_node(x: int, y: int) -> int:
	return n + y * w + x

func node_xy(id: int) -> Vector2i:
	var c := id % n
	return Vector2i(c % w, c / w)

func is_ladder_node(id: int) -> bool:
	return id >= n

## The standing node under a marker cell (the object stands in (x, y), its floor is at or below).
func node_below(x: int, y: int) -> int:
	var yy := y
	while yy < h - 1:
		yy += 1
		var i := yy * w + x
		if blk[i] == 1 or plat[i] == 1:
			return i if st[i] != 0 else -1
	return -1

# ------------------------------------------------------------------ moves
func _add(a: int, b: int, kind: int) -> void:
	e_from.append(a)
	e_to.append(b)
	e_kind.append(kind)
	_sealed = false

## First floor at or below row y in column x: the cell index, or -1 when the column is blocked first or runs out.
func _land(x: int, y: int) -> int:
	var i := y * w + x
	while y < h:
		if blk[i] == 1 or plat[i] == 1:
			return i if st[i] != 0 else -1
		y += 1
		i += w
	return -1

## Column x is clear for a jump from row top to row bottom (inclusive).
func _clear(x: int, top: int, bottom: int) -> bool:
	if top > bottom:
		return true
	if top < 0:
		return false
	var a := shut[bottom * w + x]
	var b := 0 if top == 0 else shut[(top - 1) * w + x]
	return a == b

func jump_ok(ax: int, ay: int, bx: int, by: int) -> bool:
	var dx := bx - ax
	var dy := by - ay
	var adx := absi(dx)
	if adx > DX_MAX or dy < DY_MIN or dy > DY_MAX:
		return false
	var bi := by * w + bx
	var sb := st[bi]
	if sb == 0:
		return false
	var e := -1
	var ti := (dy - DY_MIN) * (DX_MAX + 1) + adx
	if sb == 2:
		# a platform, hanging in the air (one lying on solid ground is reached as that ground)
		if typ[bi] != Level.ONEWAY or blk[bi + w] == 1:
			return false
		e = _jp[ti]
	else:
		e = _jl[ti]
		if dy < 0 and dx != 0 and _jw[ti] >= 0 and (e < 0 or _jw[ti] < e):
			# better odds when the ledge tops a wall that stands on the jumper's floor level
			var backed := true
			for yy in range(by + 1, ay):
				if blk[yy * w + bx] == 0:
					backed = false
					break
			if backed:
				e = _jw[ti]
	if e < 0:
		return false
	if adx >= LONG_JUMP and st[bi - 1] == 0 and st[bi + 1] == 0:
		# a one-cell landing after a long flight is only fair with a wall behind it to stop against
		var beyond := bi + (1 if dx > 0 else -1)
		if blk[beyond - w] == 0:
			return false
	var top := mini(ay, by) - 2 - e
	if top < 0:
		return false
	if dx == 0:
		return _clear(ax, top, by - 1) and _clear(ax, by + 1, ay - 1)
	if dy >= -1 and st[ay * w + ax + (1 if dx > 0 else -1)] != 0:
		# a hop is taken from the brink: with floor still ahead one walks on first
		return false
	var between := maxi(ay, by) - 1
	if not _clear(ax, top, ay - 1) or not _clear(bx, top, by - 1):
		return false
	var d := 1 if dx > 0 else -1
	var x := ax + d
	while x != bx:
		if not _clear(x, top, between):
			return false
		x += d
	if dy >= -1 and adx >= 2 and not _stones_lead_on(ax, bx, by, maxi(ay, by)):
		return false
	return _nothing_to_catch(ax, ay, bx, by, top)

## A hop that comes down early lands on whatever stands in between, at the height of the lower floor or one
## cell under it (the feet dip up to 1.67 cells on the way: tests/envelope.gd --dip). That is fair when the way
## goes on from there: from the end of every such stepping stone, the landing has to be a promised jump as well.
func _stones_lead_on(ax: int, bx: int, by: int, low: int) -> bool:
	var d := 1 if bx > ax else -1
	var rb := run[by * w + bx]
	for r in range(low, mini(low + STONE_ROWS, h - 1)):
		var row := r * w
		var x := bx - d
		while x != ax:
			if st[row + x] != 0 and run[row + x] != rb:
				if st[row + x + d] == 0:
					if not jump_ok(x, r, bx, by):
						return false
				elif x == bx - d and not jump_ok(bx, r, bx, by) and not jump_ok(x, r, bx, by):
					return false        # (its floor runs on under the landing: up from below, then)
			x -= d
	return true

## With air above the room a jump is promised, the hero rises past it: nothing may be there to land on or to
## catch hold of on the way. (How high depends on the jump: a hop that needs a second tap, or the full jump
## and the second one for a ledge two cells up. Higher ledges take both jumps, and those end inside the room.)
func _nothing_to_catch(ax: int, ay: int, bx: int, by: int, top: int) -> bool:
	var dy := by - ay
	var adx := absi(bx - ax)
	var zone := top
	if dy >= -1:
		if adx >= HOP_TWICE:
			zone = ay - 4
	elif dy == -2:
		if adx >= 2:
			zone = ay - 5
	for x in range(mini(ax, bx), maxi(ax, bx) + 1):
		for r in range(maxi(zone, 2), top):
			if st[r * w + x] != 0:
				return false
	# nor may stone hang into the way up there: risen beside it, the hero is held back by its side until the
	# fall takes him under it again. (A ceiling that only gets higher toward the landing is no trouble.)
	var head := ay - (6 if dy <= -2 else (5 if adx >= HOP_TWICE else 3))
	var d := 1 if bx > ax else -1
	for r in range(maxi(head, 1), top):
		var open_seen := false
		var x := ax
		while true:
			if blk[r * w + x] == 0:
				open_seen = true
			elif open_seen:
				return false
			if x == bx:
				break
			x += d
	# a platform just past the landing, above it: its end would be caught on the way in
	var past := bx + (1 if bx > ax else -1)
	var reach := 4 if dy <= -2 else (3 if adx >= HOP_TWICE else 2)
	for r in range(maxi(ay - reach, 2), by):
		if st[r * w + past] == 2:
			return false
	return true

## The cells that stand in the way of a jump from a to b (both standable), or [-1] when the jump is not one
## the tables know at all. An empty list means the jump is already possible.
func jump_blockers(ax: int, ay: int, bx: int, by: int, force := false) -> PackedInt32Array:
	var none := PackedInt32Array([-1])
	var out := PackedInt32Array()
	var dx := bx - ax
	var dy := by - ay
	var adx := absi(dx)
	if adx > DX_MAX or dy < DY_MIN or dy > DY_MAX or (dx == 0 and dy >= 0):
		return none
	var bi := by * w + bx
	var sb := st[bi]
	if sb == 0 and force and blk[bi] == 1:
		sb = 1        # a floor with too little room over it: what would have to go to stand there
	if sb == 0:
		return none
	var ti := (dy - DY_MIN) * (DX_MAX + 1) + adx
	var e := -1
	if sb == 2:
		if typ[bi] != Level.ONEWAY or blk[bi + w] == 1:
			return none
		e = _jp[ti]
	else:
		e = _jl[ti]
		if dy < 0 and dx != 0 and _jw[ti] >= 0 and (e < 0 or _jw[ti] < e):
			var backed := true
			for yy in range(by + 1, ay):
				if blk[yy * w + bx] == 0:
					backed = false
					break
			if backed:
				e = _jw[ti]
	if e < 0:
		return none
	if adx >= LONG_JUMP and st[bi - 1] == 0 and st[bi + 1] == 0:
		var beyond := bi + (1 if dx > 0 else -1)
		if blk[beyond - w] == 0:
			return none
	var top := mini(ay, by) - 2 - e
	if top < 2 or not _nothing_to_catch(ax, ay, bx, by, top):
		return none
	if dx != 0 and dy >= -1 and st[ay * w + ax + (1 if dx > 0 else -1)] != 0 and not (force and adx == 1):
		return none
	if dy >= -1 and adx >= 2 and not _stones_lead_on(ax, bx, by, maxi(ay, by)):
		return none
	var between := maxi(ay, by) - 1
	var d := 1 if dx > 0 else -1
	var x := ax
	while true:
		var bottom := between
		if x == ax:
			bottom = ay - 1
		if x == bx:
			bottom = mini(bottom, by - 1) if x == ax else by - 1
		for yy in range(top, bottom + 1):
			var j := yy * w + x
			if (dx == 0 and yy == by):
				continue
			if blk[j] == 1 or plat[j] == 1:
				out.append(j)
		if dx == 0:
			# straight up through a platform: the stretch between it and the feet as well
			for yy in range(by + 1, ay):
				var j2 := yy * w + x
				if blk[j2] == 1 or plat[j2] == 1:
					out.append(j2)
			break
		if x == bx:
			break
		x += d
	return out

## Labels every connected body of air (roll-only gaps included) with its own number; solid cells get 0.
func air_labels() -> PackedInt32Array:
	var lab := PackedInt32Array()
	lab.resize(n)
	var next := 0
	var queue := PackedInt32Array()
	for s0 in n:
		if rblk[s0] == 1 or lab[s0] != 0:
			continue
		next += 1
		lab[s0] = next
		queue.clear()
		queue.append(s0)
		var head := 0
		while head < queue.size():
			var i := queue[head]
			head += 1
			var cx := i % w
			if cx > 0 and lab[i - 1] == 0 and rblk[i - 1] == 0:
				lab[i - 1] = next
				queue.append(i - 1)
			if cx < w - 1 and lab[i + 1] == 0 and rblk[i + 1] == 0:
				lab[i + 1] = next
				queue.append(i + 1)
			if i >= w and lab[i - w] == 0 and rblk[i - w] == 0:
				lab[i - w] = next
				queue.append(i - w)
			if i + w < n and lab[i + w] == 0 and rblk[i + w] == 0:
				lab[i + w] = next
				queue.append(i + w)
	return lab

## Builds the moves that start in the given rectangle of cells.
func _edges(x0: int, y0: int, x1: int, y1: int) -> void:
	x0 = maxi(x0, 1)
	y0 = maxi(y0, 2)
	x1 = mini(x1, w - 1)
	y1 = mini(y1, h - 1)
	for y in range(y0, y1):
		for x in range(x0, x1):
			var i := y * w + x
			if lad[i] == 1 and blk[i - w] == 0:
				_ladder_moves(x, y, i)
			if st[i] == 0:
				continue
			# walk
			if st[i + 1] != 0:
				_add(i, i + 1, WALK)
			if st[i - 1] != 0:
				_add(i, i - 1, WALK)
			for d: int in [-1, 1]:
				var c := x + d
				var ci := i + d
				# step off the edge
				if blk[ci] == 0 and plat[ci] == 0 and blk[ci - w] == 0 and blk[ci - 2 * w] == 0:
					var l := _land(c, y + 1)
					if l >= 0:
						_add(i, l, FALL)
				# roll through a low passage
				elif st[ci] == 0 and rblk[ci - w] == 0 and (blk[ci] == 1 or plat[ci] == 1):
					_roll_move(x, y, d)
			# drop through
			if st[i] == 2:
				var yy := y + 1
				while yy < h:
					var j := yy * w + x
					if blk[j] == 1 or (plat[j] == 1 and yy >= y + 3):
						if st[j] != 0:
							_add(i, j, DROP)
						break
					yy += 1
			# ladders within reach
			if lad[i - w] == 1:
				_add(i, n + i - w, GRAB)
			else:
				for k in range(2, HANG_MAX + 2):
					var j := i - k * w
					if j < 0 or blk[j] == 1 or plat[j] == 1:
						break
					if lad[j] == 1:
						if blk[j - w] == 0:
							_add(i, n + j, GRAB)
						break
			if lad[i] == 1 and st[i] == 2:
				_add(i, n + i, DOWN)
			_jump_moves(x, y, i)

func _roll_move(x: int, y: int, d: int) -> void:
	var c := x + d
	var len := 0
	while c > 0 and c < w - 1:
		var ci := y * w + c
		var low := st[ci] == 0 and rblk[ci - w] == 0 and (blk[ci] == 1 or plat[ci] == 1)
		if not low:
			break
		len += 1
		if len > ROLL_MAX:
			return
		c += d
	var ei := y * w + c
	if len == 0:
		return
	# (the hero stands up as soon as the passage is behind, so the roll ends on the first cell past it)
	if st[ei] != 0:
		_add(y * w + x, ei, ROLL)
	elif blk[ei] == 0 and plat[ei] == 0 and blk[ei - w] == 0 and blk[ei - 2 * w] == 0:
		# the passage opens over a drop: out, up on the feet, and straight down
		var l := _land(c, y + 1)
		if l >= 0:
			_add(y * w + x, l, ROLL)

func _ladder_moves(x: int, y: int, i: int) -> void:
	var me := n + i
	if lad[i + w] == 1 and blk[i] == 0:
		_add(me, me + w, CLIMB)
		_add(me + w, me, CLIMB)
	if plat[i] == 1 and st[i] != 0:
		_add(me, i, TOP)
	var below := i + w
	if lad[below] == 0:
		if blk[below] == 1 or plat[below] == 1:
			if st[below] != 0:
				_add(me, below, FOOT)
		else:
			var l := _land(x, y + 1)
			if l >= 0:
				_add(me, l, LFALL)
	for d: int in [-1, 1]:
		var si := below + d
		# (the hero leaves a ladder sideways with a small jump: a platform beside the rung, or the end of one a
		# step further, would take him instead)
		if plat[i + d] == 1 or plat[i + d - w] == 1:
			continue
		var far := x + 2 * d
		if far > 0 and far < w - 1 and (plat[i + 2 * d] == 1 or plat[i + 2 * d - w] == 1):
			continue
		if st[si] != 0:
			_add(me, si, SIDE)
		elif blk[below] == 1 or plat[below] == 1:
			# (off the rung at the ladder's foot one steps onto that floor, and off its edge from there)
			continue
		else:
			if blk[si] == 0 and plat[si] == 0 and blk[i + d] == 0 and blk[i + d - w] == 0 and plat[below + 2 * d] == 0:
				var l2 := _land(x + d, y + 1)
				if l2 >= 0:
					_add(me, l2, LFALL)
			_leap_move(me, x, y, d)

## The jump off a ladder carries two or three cells sideways before the feet are back at the height they left
## from: onto the first floor at that height, when the way there and three rows of air above it are free.
func _leap_move(me: int, x: int, y: int, d: int) -> void:
	if y < 6 or blk[(y - 2) * w + x] == 1:
		return
	var floor_row := (y + 1) * w
	for k in range(2, LEAP_MAX + 1):
		var bx := x + k * d
		if bx < 2 or bx > w - 3:
			return
		var bi := floor_row + bx
		if st[bi] == 0:
			if blk[bi] == 1 or plat[bi] == 1:
				return
			continue
		# the cells flown through, the landing's own, and the one past it (a platform end there would catch).
		# Five rows: with the second jump the head gets that high, and stone beside it there holds the hero
		# back or gives him a ledge to climb.
		for cx in range(mini(x + d, bx + d), maxi(x + d, bx + d) + 1):
			for r in range(y - 4, y + 1):
				var c := r * w + cx
				if plat[c] == 1 or (blk[c] == 1 and cx != bx + d):
					return
		_add(me, bi, LEAP)
		return

func _jump_moves(x: int, y: int, i: int) -> void:
	var ra := run[i]
	var first := maxi(1, x - DX_MAX)
	var last := mini(w - 2, x + DX_MAX)
	for dy in range(DY_MIN, DY_MAX + 1):
		var by := y + dy
		if by < 2 or by >= h - 1:
			continue
		var row := by * w
		# the nearest landing of every floor first, to either side
		var bx := nxt[row + x]
		while bx <= last:
			_jump_to(x, y, i, ra, bx, by)
			bx = nxt[row + bx + 1]
		bx = prv[row + x - 1]
		while bx >= first:
			_jump_to(x, y, i, ra, bx, by)
			bx = prv[row + bx - 1]

func _jump_to(x: int, y: int, i: int, ra: int, bx: int, by: int) -> void:
	var bi := by * w + bx
	var rb := run[bi]
	if rb == ra:
		return
	var key := ra * 131072 + rb
	if not _linked.has(key) and jump_ok(x, y, bx, by):
		_linked[key] = true
		_add(i, bi, JUMP)

# ------------------------------------------------------------------ graph
func seal() -> void:
	if _sealed:
		return
	var m := e_from.size()
	var total := 2 * n + 1
	_fi.resize(total)
	_fi.fill(0)
	_ri.resize(total)
	_ri.fill(0)
	for k in m:
		_fi[e_from[k] + 1] += 1
		_ri[e_to[k] + 1] += 1
	for k in range(1, total):
		_fi[k] += _fi[k - 1]
		_ri[k] += _ri[k - 1]
	_fe.resize(m)
	_re.resize(m)
	var fpos := _fi.duplicate()
	var rpos := _ri.duplicate()
	for k in m:
		var a := e_from[k]
		var b := e_to[k]
		_fe[fpos[a]] = k
		fpos[a] += 1
		_re[rpos[b]] = k
		rpos[b] += 1
	_sealed = true

## Marks every node reachable from the seeds (reverse: every node that can reach one of them).
func flood(seeds: PackedInt32Array, reverse: bool = false) -> PackedByteArray:
	seal()
	var seen := PackedByteArray()
	seen.resize(2 * n)
	var queue := PackedInt32Array()
	for s in seeds:
		if s >= 0 and seen[s] == 0:
			seen[s] = 1
			queue.append(s)
	var idx := _ri if reverse else _fi
	var lst := _re if reverse else _fe
	var other := e_from if reverse else e_to
	var head := 0
	while head < queue.size():
		var a := queue[head]
		head += 1
		for k in range(idx[a], idx[a + 1]):
			var b := other[lst[k]]
			if seen[b] == 0:
				seen[b] = 1
				queue.append(b)
	return seen

## Continues a flood in place: everything reachable from the seeds is added to `seen`. Returns the nodes that were new.
func flood_into(seen: PackedByteArray, seeds: PackedInt32Array, reverse: bool = false) -> PackedInt32Array:
	seal()
	var queue := PackedInt32Array()
	for s in seeds:
		if s >= 0 and seen[s] == 0:
			seen[s] = 1
			queue.append(s)
	var idx := _ri if reverse else _fi
	var lst := _re if reverse else _fe
	var other := e_from if reverse else e_to
	var head := 0
	while head < queue.size():
		var a := queue[head]
		head += 1
		for k in range(idx[a], idx[a + 1]):
			var b := other[lst[k]]
			if seen[b] == 0:
				seen[b] = 1
				queue.append(b)
	return queue

## Shortest chain of moves between two nodes: [[kind, from, to], ...], empty when there is none (or a == b).
func path(a: int, b: int) -> Array:
	seal()
	var prev := PackedInt32Array()
	prev.resize(2 * n)
	prev.fill(-2)
	prev[a] = -1
	var queue := PackedInt32Array([a])
	var head := 0
	while head < queue.size() and prev[b] == -2:
		var c := queue[head]
		head += 1
		for k in range(_fi[c], _fi[c + 1]):
			var e := _fe[k]
			var d := e_to[e]
			if prev[d] == -2:
				prev[d] = e
				queue.append(d)
	var out: Array = []
	if prev[b] == -2:
		return out
	var c2 := b
	while prev[c2] >= 0:
		var e2 := prev[c2]
		out.append([int(e_kind[e2]), e_from[e2], e_to[e2]])
		c2 = e_from[e2]
	out.reverse()
	return out

## Standable cells whose air is connected to the given cell's (roll-only gaps count as air): everywhere a body
## could conceivably end up.
func air_nodes(x: int, y: int) -> PackedInt32Array:
	var seen := PackedByteArray()
	seen.resize(n)
	var out := PackedInt32Array()
	var start := y * w + x
	if rblk[start] == 1:
		return out
	var queue := PackedInt32Array([start])
	seen[start] = 1
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var below := i + w
		if below < n and st[below] != 0:
			out.append(below)
		var cx := i % w
		if cx > 0 and seen[i - 1] == 0 and rblk[i - 1] == 0:
			seen[i - 1] = 1
			queue.append(i - 1)
		if cx < w - 1 and seen[i + 1] == 0 and rblk[i + 1] == 0:
			seen[i + 1] = 1
			queue.append(i + 1)
		if i >= w and seen[i - w] == 0 and rblk[i - w] == 0:
			seen[i - w] = 1
			queue.append(i - w)
		if below < n and seen[below] == 0 and rblk[below] == 0:
			seen[below] = 1
			queue.append(below)
	return out

func describe(id: int) -> String:
	var c := node_xy(id)
	return "%s(%d,%d)" % ["ladder" if id >= n else "", c.x, c.y]
