class_name Hero extends Entity
## The player character: movement state machine on the kit's envelope. Combat lives in HeroCombat.

enum St { NORMAL, ROLL, LADDER, MANTLE, POUND, DEAD }

signal jumped(air: bool)
signal landed(height: float)
signal roll_started
signal mantled
signal pounded(height: float)

const HURT_NONE := 0
const HURT_DODGED := 1
const HURT_PARRIED := 2
const HURT_BLOCKED := 3
const HURT_TAKEN := 4

const STAND_H := 1.6
const ROLL_H := 0.8

var st := St.NORMAL
var st_t := 0
var ramp := K.RUN_RAMP_MIN
var move_dir := 0
var coyote := 0
var air_jumps_max := 1
var air_jumps := 1
var jump_hold := 0
var jump_held := 0
var roll_cd := 0
var roll_dir := 1
var roll_extra := 0
var roll_low := false         # this roll went under something too low to stand beneath
var lock := 0                 # control lock, ticks
var invuln := 0
var speed_mul := 1.0
var move_scale := 1.0         # combat scales run acceleration while a strike is active
var face_lock := false
var mantle_from := Vector2.ZERO
var mantle_to := Vector2.ZERO
var mantle_len := K.MANTLE_TICKS
var hoist_base := 0.0           # feet height where the last jump began (or the floor last stood on)
var ladder_x := 0
var ladder_lock := 0
var pound_from := 0.0
var combat = null             # HeroCombat, set by the world
# values the rig reads
var run_phase := 0.0
var squash := Vector2.ONE
var land_t := 999
var air_t := 0
var input_dir := 0
var hurt_t := 999
var dodge_fx_cd := 0
var rig: Node2D = null
var vis_off := Vector2.ZERO    # visual-only offset that eases out (one-way pop-up, snaps)

func _ready() -> void:
	hw = 0.3
	hh = STAND_H

func tick() -> void:
	st_t += 1
	land_t += 1
	if roll_cd > 0: roll_cd -= 1
	if lock > 0: lock -= 1
	if invuln > 0: invuln -= 1
	if ladder_lock > 0: ladder_lock -= 1
	squash = squash.lerp(Vector2.ONE, 0.18)
	vis_off *= 0.6
	hurt_t += 1
	if dodge_fx_cd > 0: dodge_fx_cd -= 1
	speed_mul = G.speed_bonus()
	match st:
		St.NORMAL: _t_normal()
		St.ROLL: _t_roll()
		St.LADDER: _t_ladder()
		St.MANTLE: _t_mantle()
		St.POUND: _t_pound()
		St.DEAD: _t_dead()
	air_t = 0 if on_ground else air_t + 1

## Puts the hero at rest somewhere else (waystone travel, the way back to the entrance), whatever he was doing.
func stand_at(at: Vector2) -> void:
	if st == St.DEAD:
		return
	teleport(at)
	st = St.NORMAL
	st_t = 0
	v = Vector2.ZERO
	bump = Vector2.ZERO
	hh = STAND_H
	roll_pass = false
	collide_oneway = true
	gravity_mul = 1.0
	jump_hold = 0
	hoist_base = at.y
	if combat:
		combat.cancel()

func controllable() -> bool:
	return lock <= 0 and st != St.DEAD

# ------------------------------------------------------------------ normal
func _t_normal() -> void:
	var free := lock <= 0
	var dir := Inp.dir_x() if free else 0
	var ay := Inp.dir_y() if free else 0
	input_dir = dir
	if free:
		if roll_cd <= 0 and Inp.pressed("roll", K.ROLL_BUFFER):
			Inp.consume("roll")
			_start_roll(dir)
			_t_roll()
			return
		if not on_ground and ay > 0 and Inp.pressed("attack", 3) and _height_above_ground() >= 1.5:
			Inp.consume("attack")
			_start_pound()
			return
		if Inp.pressed("jump", K.JUMP_BUFFER) and _try_jump(ay):
			Inp.consume("jump")
	if combat:
		combat.pre_tick(free)
	phys()
	if dir != move_dir:
		ramp = K.RUN_RAMP_MIN
		move_dir = dir
	if dir != 0:
		ramp += (1.0 - ramp) * K.RUN_RAMP
		v.x += K.RUN_ACC * ramp * dir * speed_mul * move_scale
		if not face_lock:
			facing = dir
	if on_ground:
		coyote = K.COYOTE
		air_jumps = air_jumps_max
		hoist_base = p.y
		run_phase += absf(p.x - pp.x)
	elif coyote > 0:
		coyote -= 1
	if just_landed:
		_on_land()
	if free and ladder_lock <= 0 and _try_ladder(ay):
		return
	if free and _try_mantle(dir):
		return
	if _try_hoist(dir, ay, free):
		return
	if jump_hold > 0:
		jump_held += 1
		if Inp.down("jump") or jump_held <= K.JUMP_MIN_HOLD:
			v.y -= K.JUMP_HOLD
			jump_hold -= 1
		else:
			jump_hold = 0
	if combat:
		combat.post_tick()

func _try_jump(ay: int) -> bool:
	if on_ground or coyote > 0:
		if ay > 0 and on_ground and _on_oneway_only():
			drop_y = p.y + 2.0
			p.y += 0.02
			on_ground = false
			coyote = 0
			return true
		v.y = -K.JUMP_V
		skip_gravity = true
		jump_hold = K.JUMP_HOLD_TICKS
		jump_held = 0
		coyote = 0
		on_ground = false
		squash = Vector2(0.78, 1.25)
		jumped.emit(false)
		return true
	if air_jumps > 0:
		air_jumps -= 1
		hoist_base = p.y
		v.y = -K.DJUMP_V
		jump_hold = 0
		squash = Vector2(0.8, 1.22)
		jumped.emit(true)
		return true
	return false

func _on_oneway_only() -> bool:
	var r := int(round(p.y))
	var c0 := int(floor(p.x - hw + K.EPS))
	var c1 := int(floor(p.x + hw - K.EPS))
	for cx in range(c0, c1 + 1):
		if lvl.solid(cx, r):
			return false
	return true

func _height_above_ground() -> float:
	var cx := int(floor(p.x))
	var gy := lvl.ground_y(cx, int(floor(p.y)))
	return float(gy) - p.y

func _on_land() -> void:
	var h := land_height
	land_t = 0
	squash = Vector2(1.0 + clampf(h * 0.06, 0.08, 0.35), 1.0 - clampf(h * 0.06, 0.08, 0.35))
	landed.emit(h)
	if Inp.pressed("roll", K.ROLL_BUFFER):
		return        # rolling out of a landing cancels the recovery
	if h > 18.0:
		lock = maxi(lock, 44)
	elif h > 12.0:
		lock = maxi(lock, 24)
	elif h > 7.8:
		lock = maxi(lock, 6)

## A one-way platform just overhead is climbed like a ledge. Near the top of a jump, feet that stop short of
## it (by up to HOIST_REACH) are pulled up: a small gap pops straight on, a larger one is a short climb. The
## platform may also be the one just ahead while a direction is held, which makes its end a ledge to catch.
## Only a platform above where the last jump began counts: one the hero has just walked off stays left.
## Holding down, dropping through or striking leaves the hero alone.
func _try_hoist(dir: int, ay: int, free: bool) -> bool:
	if on_ground or v.y < -0.05 or v.y > 0.22 or p.y < drop_y:
		return false
	if not free or ay > 0 or (combat and combat.busy()):
		return false
	var c0 := int(floor(p.x - hw + K.EPS))
	var c1 := int(floor(p.x + hw - K.EPS))
	var cols: Array[int] = [int(floor(p.x))]
	for cx in range(c0, c1 + 1):
		if not cols.has(cx):
			cols.append(cx)
	if dir != 0:
		var ahead := int(floor(p.x + dir * (hw + K.HOIST_SIDE)))
		if not cols.has(ahead):
			cols.append(ahead)
	var r_hi := int(floor(p.y - K.EPS))
	var r_lo := int(ceil(p.y - K.HOIST_REACH - K.EPS))
	for r in range(r_hi, r_lo - 1, -1):
		var d := p.y - float(r)
		if d <= 0.0 or float(r) > hoist_base - 0.05:
			continue
		for cx: int in cols:
			if lvl.t(cx, r) != Level.ONEWAY or lvl.solid(cx, r - 1) or lvl.solid(cx, r - 2):
				continue
			var to := Vector2(clampf(p.x, float(cx) + hw + 0.02, float(cx + 1) - hw - 0.02), float(r))
			if cx >= c0 and cx <= c1:
				to.x = p.x
			if not free_at(to, STAND_H) or not free_at(Vector2(p.x, float(r)), STAND_H):
				continue
			if d <= 0.4 and to.x == p.x:
				# close enough to simply land
				vis_off.y += d * K.CELL
				p.y = float(r)
				v.y = 0.0
				on_ground = true
				just_landed = true
				land_height = 0.0
				air_top = p.y
				coyote = K.COYOTE
				air_jumps = air_jumps_max
				land_t = 0
				landed.emit(0.0)
				return false
			st = St.MANTLE
			st_t = 0
			mantle_from = p
			mantle_to = to
			mantle_len = 8 + int(round(d * 5.0))
			v = Vector2.ZERO
			bump = Vector2.ZERO
			jump_hold = 0
			if dir != 0:
				facing = dir
			mantled.emit()
			return true
	return false

# ------------------------------------------------------------------ damage
func hurt(dmg: float, from_x: float, kb: float = 0.25, src: Node = null) -> int:
	if st == St.DEAD:
		return HURT_NONE
	if invuln > 0:
		if st == St.ROLL and dodge_fx_cd <= 0:
			dodge_fx_cd = 30
			world.fx.perfect_dodge(self)
			Sfx.play("dodge")
		return HURT_DODGED
	var mul: float = combat.incoming(from_x, src) if combat else 1.0
	if mul <= 0.0:
		invuln = 14
		return HURT_PARRIED
	var amount := dmg * mul
	if G.has_perk("guard") and G.hp >= G.max_hp:
		amount *= 0.5
	G.damage_hero(amount, world.tick)
	invuln = 42
	hurt_t = 0
	var dir := signf(p.x - from_x)
	if dir == 0.0:
		dir = -float(facing)
	bump.x = dir * kb * 0.45
	if mul >= 1.0:
		if on_ground and st == St.NORMAL:
			v.y = -0.07
			skip_gravity = true
		lock = maxi(lock, 10)
		if st == St.LADDER:
			_leave_ladder(20)
		if st == St.POUND:
			end_pound_state()
			st = St.NORMAL
		if st == St.MANTLE:
			st = St.NORMAL
		if combat:
			combat.cancel()
	world.fx.hero_hurt(self, amount)
	world.hitstop(6)
	world.add_shake(0.5, Vector2(dir, 0.0))
	Sfx.play("hurt")
	Inp.rumble(0.9, 0.2)
	if G.hp <= 0.0:
		die()
	return HURT_BLOCKED if mul < 1.0 else HURT_TAKEN

# ------------------------------------------------------------------ roll
func _start_roll(dir: int) -> void:
	st = St.ROLL
	st_t = 0
	roll_dir = dir if dir != 0 else facing
	facing = roll_dir
	roll_extra = 0
	roll_low = false
	hh = ROLL_H
	roll_pass = true
	invuln = maxi(invuln, K.ROLL_TICKS)
	jump_hold = 0
	move_dir = 0
	if combat:
		combat.cancel()
	roll_started.emit()

func _can_stand() -> bool:
	var rp := roll_pass
	roll_pass = false
	var ok := free_at(p, STAND_H)
	roll_pass = rp
	return ok

func _t_roll() -> void:
	v.x += K.ROLL_ACC * roll_dir * (1.0 if on_ground else 0.7)
	phys()
	if on_ground:
		coyote = K.COYOTE
		air_jumps = air_jumps_max
		run_phase += absf(p.x - pp.x)
	elif coyote > 0:
		coyote -= 1
	if just_landed:
		land_t = 0
		landed.emit(land_height * 0.65)
	var stand := _can_stand()
	if not stand:
		roll_low = true
		invuln = maxi(invuln, 3)
		if wall != 0:
			roll_dir = -roll_dir
			facing = roll_dir
	elif roll_low and st_t >= 6:
		# out from under a low gap: the hero gets up at once, so a roll through a gap always ends just past it
		_end_roll(true)
		return
	if stand and st_t >= 9 and Inp.pressed("jump", K.JUMP_BUFFER):
		_end_roll(false)
		if _try_jump(0):
			Inp.consume("jump")
		return
	if stand and st_t >= K.ROLL_TICKS + roll_extra:
		_end_roll(true)

func _end_roll(slow: bool) -> void:
	hh = STAND_H
	roll_pass = false
	st = St.NORMAL
	st_t = 0
	if combat:
		combat.last_roll_end = world.tick
	roll_cd = K.ROLL_CD
	if slow:
		v.x *= 0.75
	ramp = 0.85
	move_dir = roll_dir

# ------------------------------------------------------------------ ladder
func _try_ladder(ay: int) -> bool:
	if ay == 0:
		return false
	var cx := int(floor(p.x))
	if ay < 0:
		for off in [0.3, 1.0]:
			var cy := int(floor(p.y - off))
			if lvl.ladder(cx, cy):
				_enter_ladder(cx)
				return true
	elif on_ground and lvl.ladder(cx, int(round(p.y))):
		_enter_ladder(cx)
		p.y += 0.3
		return true
	return false

func _enter_ladder(cx: int) -> void:
	st = St.LADDER
	st_t = 0
	ladder_x = cx
	v = Vector2.ZERO
	bump = Vector2.ZERO
	jump_hold = 0
	on_ground = false
	air_jumps = air_jumps_max
	if combat:
		combat.cancel()

func _t_ladder() -> void:
	var ay := Inp.dir_y() if lock <= 0 else 0
	var dir := Inp.dir_x() if lock <= 0 else 0
	pp = p
	p.x = lerpf(p.x, ladder_x + 0.5, 0.4)
	if dir != 0:
		facing = dir
	if roll_cd <= 0 and Inp.take("roll", K.ROLL_BUFFER):
		_leave_ladder(12)
		_start_roll(dir)
		return
	if Inp.take("jump", K.JUMP_BUFFER):
		if ay > 0:
			_leave_ladder(21)
		elif dir != 0:
			_leave_ladder(24)
			v = Vector2(dir * 0.15, -K.JUMP_V * 0.85)
			skip_gravity = true
			jumped.emit(false)
		else:
			_leave_ladder(15)
			v.y = -K.JUMP_V
			skip_gravity = true
			jump_hold = K.JUMP_HOLD_TICKS
			jump_held = 0
			jumped.emit(false)
		return
	var spd := K.LADDER_V * (1.5 if st_t < 18 else 1.0)
	var ny := p.y + ay * spd
	if ay < 0:
		if lvl.ladder(ladder_x, int(floor(ny - 1.0))) and not lvl.ladder(ladder_x, int(floor(ny - 0.45))):
			# hanging from the lowest rung of a ladder that ends in the air: pull up onto it
			if not free_at(Vector2(p.x, ny), hh):
				ny = p.y
		elif not lvl.ladder(ladder_x, int(floor(ny - 0.45))):
			# top of the ladder: step onto it
			var top := int(floor(p.y - 0.45))
			while lvl.ladder(ladder_x, top - 1):
				top -= 1
			if free_at(Vector2(ladder_x + 0.5, float(top)), STAND_H):
				p = Vector2(ladder_x + 0.5, float(top))
				_leave_ladder(4)
				on_ground = true
				air_top = p.y
				return
			ny = p.y
		elif not free_at(Vector2(p.x, ny), hh):
			ny = p.y
	elif ay > 0:
		var below := int(floor(ny - K.EPS))
		# the foot of the ladder: solid ground, or a platform the ladder stands on
		if lvl.solid(ladder_x, below) or (lvl.t(ladder_x, below) == Level.ONEWAY and p.y <= float(below) + K.EPS):
			p.y = float(below)
			_leave_ladder(4)
			on_ground = true
			air_top = p.y
			return
		if not lvl.ladder(ladder_x, below) and not lvl.ladder(ladder_x, int(floor(ny - 0.9))):
			_leave_ladder(10)
			return
	p.y = ny
	run_phase += absf(p.y - pp.y)

func _leave_ladder(relock: int) -> void:
	st = St.NORMAL
	st_t = 0
	ladder_lock = relock
	air_top = p.y

# ------------------------------------------------------------------ mantle
func _try_mantle(dir: int) -> bool:
	if dir == 0 or wall != dir:
		return false
	if not on_ground and (v.y < -0.07 or v.y > 0.3):
		return false
	var cx := int(floor(p.x + dir * (hw + 0.25)))
	var lo := int(ceil(p.y - K.MANTLE_REACH - K.EPS))
	var hi := int(floor(p.y - 0.15))
	if on_ground:
		lo = int(round(p.y)) - 1
		hi = lo
	for ry in range(hi, lo - 1, -1):
		if not lvl.solid(cx, ry) or lvl.solid(cx, ry - 1) or lvl.solid(cx, ry - 2):
			continue
		var to := Vector2((float(cx) + hw + 0.08) if dir > 0 else (float(cx + 1) - hw - 0.08), float(ry))
		if not free_at(to, STAND_H) or not free_at(Vector2(p.x, float(ry)), STAND_H):
			continue
		st = St.MANTLE
		st_t = 0
		mantle_from = p
		mantle_to = to
		mantle_len = 8 if on_ground else K.MANTLE_TICKS + maxi(0, int(round((p.y - float(ry) - 1.2) * 6.0)))
		v = Vector2.ZERO
		bump = Vector2.ZERO
		jump_hold = 0
		facing = dir
		if combat:
			combat.cancel()
		mantled.emit()
		return true
	return false

func _t_mantle() -> void:
	pp = p
	var t := clampf(float(st_t) / mantle_len, 0.0, 1.0)
	var ty := 1.0 - pow(1.0 - minf(1.0, t * 1.7), 2.0)
	var tx := smoothstep(0.35, 1.0, t)
	p = Vector2(lerpf(mantle_from.x, mantle_to.x, tx), lerpf(mantle_from.y, mantle_to.y, ty))
	if st_t >= mantle_len:
		p = mantle_to
		st = St.NORMAL
		st_t = 0
		on_ground = true
		air_top = p.y
		coyote = K.COYOTE
		air_jumps = air_jumps_max
		lock = maxi(lock, 3)
		v.x = facing * K.RUN_SPEED * 0.6
		ramp = 0.8
		move_dir = facing

# ------------------------------------------------------------------ ground pound
func _start_pound() -> void:
	st = St.POUND
	st_t = 0
	pound_from = p.y
	v = Vector2.ZERO
	jump_hold = 0
	if combat:
		combat.cancel()

func _t_pound() -> void:
	if st_t <= 7:
		pp = p
		v = Vector2.ZERO
		return
	gravity_mul = 1.5
	collide_oneway = false
	v.y = maxf(v.y, 0.34)
	v.x = 0.0
	phys()
	if on_ground:
		gravity_mul = 1.0
		collide_oneway = true
		st = St.NORMAL
		st_t = 0
		lock = maxi(lock, 9)
		land_t = 0
		squash = Vector2(1.4, 0.6)
		pounded.emit(p.y - pound_from)

func end_pound_state() -> void:
	gravity_mul = 1.0
	collide_oneway = true

# ------------------------------------------------------------------ death
func die() -> void:
	if st == St.DEAD:
		return
	if st == St.ROLL:
		hh = STAND_H
		roll_pass = false
	end_pound_state()
	st = St.DEAD
	st_t = 0
	bump = Vector2(-facing * 0.12, -0.12)
	if combat:
		combat.cancel()

func _t_dead() -> void:
	phys()
