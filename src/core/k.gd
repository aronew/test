class_name K
## Shared constants. Simulation runs at 60 fixed ticks per second; lengths are in cells (1 cell = 24 px).
## The movement numbers are the level kit's 30 Hz envelope re-derived for 60 Hz and checked by tests/move.gd
## (run 9.86 cells/s, jump apex 1.95 cells, double-jump apex 3.85 cells, terminal fall 19.5 cells/s).

const CELL := 24.0
const TPS := 60
const DT := 1.0 / 60.0
const EPS := 0.001

const VIEW_W := 640
const VIEW_H := 360

# --- body physics, per tick
const FRIC_X := 0.5477225575      # sqrt(0.3)
const DRAG_Y := 0.9486832981      # sqrt(0.9)
const GRAVITY := 0.0166779        # terminal 0.325 cells/tick
const BUMP_FX := 0.9055385        # sqrt(0.82)
const BUMP_FY := 0.9695360        # sqrt(0.94)

# --- hero
const RUN_ACC := 0.0743032        # steady 0.1643 cells/tick
const RUN_RAMP := 0.0780456       # 1 - sqrt(0.85)
const RUN_RAMP_MIN := 0.45        # ramp restarts here on a direction change (punchier start)
const RUN_SPEED := 0.164285       # steady run, cells/tick
const JUMP_V := 0.192
const JUMP_HOLD := 0.025
const JUMP_HOLD_TICKS := 6
const JUMP_MIN_HOLD := 2
const DJUMP_V := 0.3265
const COYOTE := 7                 # 0.12 s
const JUMP_BUFFER := 6            # 0.1 s
const ROLL_ACC := 0.1066
const ROLL_TICKS := 24            # 0.4 s
const ROLL_CD := 22               # 0.37 s
const ROLL_BUFFER := 18           # 0.3 s
const LADDER_V := 0.275           # 16.5 cells/s
const MANTLE_TICKS := 14          # 0.24 s
const MANTLE_REACH := 1.75        # feet may be this far below the ledge top: a ledge caught with raised hands
const HOIST_REACH := 0.8          # a one-way platform overhead: enough for a double jump four cells up, too little to be pulled up by a single hop
const HOIST_SIDE := 0.35          # a platform this far ahead of the body can be caught by its end
const FLOOR_CELLS := 6.0

static func ticks(sec: float) -> int:
	return int(round(sec * TPS))

static func px(cells: Vector2) -> Vector2:
	return cells * CELL
