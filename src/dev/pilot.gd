class_name Pilot extends RefCounted
## Plays the hero through one traversal move at a time on the virtual pad: exactly the moves the reach model
## (src/gen/reach.gd) promises. Tests use it to hold that model to the real controller; nothing in the game
## itself depends on it. The world is paused while it runs: `step()` advances the hero by one tick.

enum { RUN, DONE, FAIL }

var hero: Hero
var lvl: Level
# a person's timing, not a machine's
var dj_late := 0          # ticks between the top of the first jump and the second press (negative: early)
var go_late := 0          # ticks before the stick moves on a jump

var kind := 0
var fx := 0
var fy := 0
var tx := 0
var ty := 0
var t := 0
var phase := 0
var apex_t := -1
var dj_done := false
var why := ""
var ticks_total := 0
var trace := false

func _init(hero_: Hero) -> void:
	hero = hero_
	lvl = hero_.lvl

## Puts the hero at rest on a cell (feet on top of floor cell (cx, cy)).
func place(cx: int, cy: int) -> void:
	lvl = hero.lvl
	hero.teleport(Vector2(cx + 0.5, float(cy)))
	hero.st = Hero.St.NORMAL
	hero.st_t = 0
	hero.v = Vector2.ZERO
	hero.bump = Vector2.ZERO
	hero.hh = Hero.STAND_H
	hero.roll_pass = false
	hero.collide_oneway = true
	hero.gravity_mul = 1.0
	hero.drop_y = -1.0e9
	hero.lock = 0
	hero.ladder_lock = 0
	hero.roll_cd = 0
	hero.jump_hold = 0
	hero.coyote = 0
	hero.move_dir = 0
	hero.on_ground = true
	hero.invuln = 0
	if hero.combat:
		hero.combat.cancel()
	Inp.clear()
	for i in 3:
		tick()

## Puts the hero on a ladder, body in cell (cx, cy).
func place_ladder(cx: int, cy: int) -> void:
	place(cx, cy + 1)
	hero.teleport(Vector2(cx + 0.5, float(cy + 1)))
	hero._enter_ladder(cx)
	Inp.clear()
	for i in 2:
		tick()

func tick() -> void:
	Inp.tick += 1
	hero.invuln = maxi(hero.invuln, 2)
	hero.tick()
	ticks_total += 1

func _hold(a: String, on: bool) -> void:
	if Inp.down(a) != on:
		if on:
			Inp.v_press(a)
		else:
			Inp.v_release(a)

func _dir(d: int) -> void:
	_hold("left", d < 0)
	_hold("right", d > 0)

func _dir_y(d: int) -> void:
	_hold("up", d < 0)
	_hold("down", d > 0)

func idle() -> void:
	for a: String in ["left", "right", "up", "down", "jump", "roll"]:
		_hold(a, false)

## Stick direction that brings the hero to rest at x.
func _toward(x: float, tol: float = 0.06) -> int:
	var d := x - hero.p.x
	var stop := absf(hero.v.x) * 1.25 + 0.02
	if absf(d) <= tol:
		return 0
	if hero.v.x != 0.0 and signf(d) == signf(hero.v.x) and absf(d) <= stop:
		return 0
	return 1 if d > 0.0 else -1

func cell() -> Vector2i:
	return Vector2i(int(floor(hero.p.x)), int(round(hero.p.y)))

func standing() -> bool:
	return hero.on_ground and hero.st == Hero.St.NORMAL and absf(hero.v.x) < 0.02

func begin(kind_: int, from: Vector2i, to: Vector2i) -> void:
	kind = kind_
	fx = from.x
	fy = from.y
	tx = to.x
	ty = to.y
	t = 0
	phase = 0
	apex_t = -1
	dj_done = false
	why = ""
	idle()

## Runs one move to its end. Returns DONE or FAIL (`why` says what happened).
func play(kind_: int, from: Vector2i, to: Vector2i, limit: int = 420) -> int:
	begin(kind_, from, to)
	while t < limit:
		var r := step()
		if r != RUN:
			idle()
			return r
	idle()
	why = "timeout at %s st %d" % [hero.p, hero.st]
	return FAIL

func step() -> int:
	var r := RUN
	match kind:
		Reach.WALK: r = _walk()
		Reach.FALL: r = _fall()
		Reach.DROP: r = _drop()
		Reach.JUMP: r = _jump()
		Reach.ROLL: r = _roll()
		Reach.GRAB: r = _grab()
		Reach.CLIMB: r = _climb()
		Reach.TOP: r = _top()
		Reach.DOWN: r = _down_ladder()
		Reach.FOOT: r = _foot()
		Reach.SIDE: r = _side()
		Reach.LFALL: r = _lfall()
		Reach.LEAP: r = _leap()
	tick()
	t += 1
	if trace:
		print("    t%3d p %s v %s st %d ground %s jumps %d  keys %s%s%s%s%s" % [t, hero.p, hero.v, hero.st, hero.on_ground, hero.air_jumps,
			"L" if Inp.down("left") else "", "R" if Inp.down("right") else "", "U" if Inp.down("up") else "",
			"D" if Inp.down("down") else "", "J" if Inp.down("jump") else ""])
	return r

func _at_target(tol: float = 0.2) -> bool:
	return hero.on_ground and hero.st == Hero.St.NORMAL and int(round(hero.p.y)) == ty and absf(hero.p.x - (tx + 0.5)) <= tol

## On the ground somewhere that is not the target's floor. (Down on the right floor short of the cell aimed at
## is no failure: the hero walks the rest.)
func _landed_elsewhere() -> bool:
	if t <= 12 or not hero.on_ground or hero.st != Hero.St.NORMAL:
		return false
	if int(round(hero.p.y)) != ty:
		return true
	# (the foot nearest the target is the one that counts: the hero may stand on the very end of a floor)
	var x0 := clampi(tx, int(floor(hero.p.x - hero.hw + K.EPS)), int(floor(hero.p.x + hero.hw - K.EPS)))
	for x in range(mini(x0, tx), maxi(x0, tx) + 1):
		if not lvl.floor_at(x, ty) or lvl.solid(x, ty - 1) or lvl.solid(x, ty - 2):
			return true
	return false

# ------------------------------------------------------------------ ground
func _walk() -> int:
	if hero.st == Hero.St.MANTLE:
		return RUN
	if _at_target(0.1) and absf(hero.v.x) < 0.02:
		return DONE
	if hero.on_ground and int(round(hero.p.y)) != fy and int(round(hero.p.y)) != ty:
		why = "walk left its floor at %s" % hero.p
		return FAIL
	_dir(_toward(tx + 0.5))
	return RUN

func _fall() -> int:
	if _at_target(0.45):
		return DONE
	if _landed_elsewhere():
		why = "fall ended at %s" % hero.p
		return FAIL
	# step off, then keep to the middle of the landing column
	_dir(_toward(tx + 0.5, 0.08))
	return RUN

func _drop() -> int:
	if t == 0:
		_dir_y(1)
	elif t == 1:
		_hold("jump", true)
	elif t == 4:
		_hold("jump", false)
		_dir_y(0)
	if t > 4:
		if _at_target(0.45):
			return DONE
		if _landed_elsewhere() and int(round(hero.p.y)) != fy:
			why = "drop ended at %s" % hero.p
			return FAIL
		if t > 30 and hero.on_ground and int(round(hero.p.y)) == fy:
			why = "did not drop"
			return FAIL
	return RUN

func _roll() -> int:
	var d := 1 if tx > fx else -1
	if t == 0:
		_dir(d)
	elif t == 1:
		_hold("roll", true)
	elif t == 3:
		_hold("roll", false)
	if t > 3 and hero.st == Hero.St.NORMAL:
		if _at_target(0.1) and absf(hero.v.x) < 0.02:
			return DONE
		if hero.on_ground and int(round(hero.p.y)) != ty and (ty == fy or int(round(hero.p.y)) != fy):
			why = "roll ended at %s" % hero.p
			return FAIL
		if t > 8 and hero.on_ground and (hero.p.x - (tx + 0.5)) * d < -0.6 and hero.roll_cd <= 0 and not Inp.down("roll") and absf(hero.v.x) < 0.02:
			# stopped short of the far side: it never got into the gap
			why = "roll stopped short at %s" % hero.p
			return FAIL
		_dir(_toward(tx + 0.5))
	return RUN

# ------------------------------------------------------------------ jumps
## Jumps the way a person would: no higher than the move needs. Level, lower or one cell up is a tap of the
## button (with a second tap late in the fall when the hop would come down short); two cells up and more is the
## full jump, held, with the second jump at its top.
func _jump() -> int:
	var d := signi(tx - fx)
	var target_x := tx + 0.5
	var solid_target := lvl.solid(tx, ty)
	var hop := fy - ty <= 1
	if hero.st == Hero.St.MANTLE:
		_dir(0)
		return RUN
	if t > 2 and _at_target(0.45):
		return DONE
	if _landed_elsewhere() and not (hero.on_ground and int(round(hero.p.y)) == fy and t < 20):
		why = "jump ended at %s" % hero.p
		return FAIL
	if t == 0:
		_hold("jump", true)
	elif hop and t == 2:
		_hold("jump", false)
	elif hop and dj_done and t == phase:
		_hold("jump", false)
	# a solid ledge is taken from beside it: wait there until the feet are within reach of its top
	var aim := target_x
	if solid_target and d != 0:
		var backed := true
		for yy in range(ty + 1, fy):
			if not lvl.solid(tx, yy):
				backed = false
				break
		if not backed and hero.p.y > float(ty) + K.MANTLE_REACH - 0.15:
			aim = (float(tx) - hero.hw - 0.06) if d > 0 else (float(tx + 1) + hero.hw + 0.06)
	if t >= go_late:
		var dd := _toward(aim, 0.05)
		if solid_target and d != 0 and aim == target_x and hero.p.y > float(ty) + 0.02:
			dd = d          # lean on the ledge so the mantle catches
		_dir(dd)
	if dj_done or t <= 3 or hero.on_ground:
		return RUN
	if hop:
		# on the way down, back near the height the hop began at: is more needed?
		if apex_t < 0 and hero.v.y > 0.0 and hero.p.y >= float(fy) - 0.6:
			apex_t = t
		if apex_t >= 0 and t - apex_t >= maxi(0, dj_late):
			if _falls_short(target_x) and hero.air_jumps > 0:
				_hold("jump", true)
				phase = t + 2
			dj_done = true
	else:
		# second jump at the top of the first, when it is still needed
		if apex_t < 0 and hero.v.y >= (-0.05 if dj_late < 0 else -0.01):
			apex_t = t
		if apex_t >= 0 and t - apex_t >= maxi(0, dj_late):
			var need := hero.p.y > float(ty) - 0.3 or absf(target_x - hero.p.x) > 1.0
			if need and hero.air_jumps > 0:
				_hold("jump", false)
				_hold("jump", true)
			dj_done = true
	return RUN

## Will the fall from here come down before the target is under the hero?
func _falls_short(target_x: float) -> bool:
	var y := hero.p.y
	var vy := hero.v.y
	var n := 0
	while y < float(ty) and n < 240:
		vy += K.GRAVITY
		y += vy
		vy *= K.DRAG_Y
		n += 1
	return absf(target_x - hero.p.x) - 0.3 > float(n) * K.RUN_SPEED * 0.85

# ------------------------------------------------------------------ ladders
## Floor to the ladder that stands on it (or hangs within reach): press up, jumping first when it hangs higher.
func _grab() -> int:
	if hero.st == Hero.St.LADDER:
		_hold("jump", false)
		if absf(hero.p.y - float(ty + 1)) < 0.3 or hero.p.y < float(ty + 1):
			_dir_y(0)
			return DONE
		_dir_y(-1)
		return RUN
	_dir_y(-1)
	if t == 2 and hero.st != Hero.St.LADDER:
		_hold("jump", true)
	if not dj_done and t > 6 and not hero.on_ground and hero.v.y >= -0.01:
		_hold("jump", false)
		_hold("jump", true)
		dj_done = true
	if t > 12 and hero.on_ground:
		why = "no ladder caught at %s" % hero.p
		return FAIL
	return RUN

func _climb() -> int:
	if hero.st != Hero.St.LADDER:
		why = "fell off the ladder at %s" % hero.p
		return FAIL
	var want := float(ty + 1)
	if absf(hero.p.y - want) < 0.2:
		_dir_y(0)
		return DONE
	_dir_y(-1 if want < hero.p.y else 1)
	return RUN

func _top() -> int:
	if _at_target(0.3):
		_dir_y(0)
		return DONE
	if hero.st != Hero.St.LADDER:
		why = "left the ladder at %s" % hero.p
		return FAIL
	_dir_y(-1)
	return RUN

func _down_ladder() -> int:
	if hero.st == Hero.St.LADDER and hero.p.y >= float(ty + 1) - 0.25:
		_dir_y(0)
		return DONE
	if t > 20 and hero.st != Hero.St.LADDER:
		why = "did not get onto the ladder at %s" % hero.p
		return FAIL
	_dir_y(1)
	return RUN

func _foot() -> int:
	if _at_target(0.45):
		_dir_y(0)
		return DONE
	if hero.st != Hero.St.LADDER and hero.on_ground:
		why = "ladder foot ended at %s" % hero.p
		return FAIL
	_dir_y(1)
	return RUN

func _side() -> int:
	var d := 1 if tx > fx else -1
	if hero.st == Hero.St.LADDER:
		_dir_y(0)
		_dir(d)
		if t >= 1:
			_hold("jump", t % 6 < 3)
		return RUN
	_hold("jump", false)
	if _at_target(0.45):
		return DONE
	if _landed_elsewhere():
		why = "ladder step ended at %s" % hero.p
		return FAIL
	_dir(_toward(tx + 0.5, 0.08))
	return RUN

## Off the side (or the bottom) of a ladder and straight down to the floor below.
func _lfall() -> int:
	if hero.st == Hero.St.LADDER:
		if tx == fx:
			_dir_y(1)
			_dir(0)
			if t > 4 and t % 6 == 1:
				_hold("jump", true)          # down + jump lets go
			else:
				_hold("jump", false)
		else:
			_dir_y(0)
			_dir(1 if tx > fx else -1)
			if t >= 1:
				_hold("jump", t % 6 < 3)
		return RUN
	_hold("jump", false)
	_dir_y(0)
	if _at_target(0.45):
		return DONE
	if _landed_elsewhere():
		why = "ladder fall ended at %s" % hero.p
		return FAIL
	_dir(_toward(tx + 0.5, 0.08))
	return RUN

## Off a ladder with a jump to the side, onto a floor a few cells away at the height of the feet. The second
## jump is there for when the first will not carry.
func _leap() -> int:
	var d := 1 if tx > fx else -1
	if hero.st == Hero.St.LADDER:
		_dir_y(0)
		_dir(d)
		if t >= 1:
			_hold("jump", t % 6 < 3)
		return RUN
	if phase == 0:
		_hold("jump", false)
	elif t >= phase:
		_hold("jump", false)
	if _at_target(0.45):
		return DONE
	if _landed_elsewhere():
		why = "leap ended at %s" % hero.p
		return FAIL
	if t >= go_late or hero.v.y > 0.0:
		_dir(_toward(tx + 0.5, 0.08))
	if not dj_done and not hero.on_ground and hero.v.y > 0.0:
		if apex_t < 0:
			apex_t = t
		if t - apex_t >= maxi(0, dj_late):
			if _falls_short(tx + 0.5) and hero.air_jumps > 0:
				_hold("jump", true)
				phase = t + 2
			dj_done = true
	return RUN
