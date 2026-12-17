extends Node
## Input layer (autoload "Inp"). Presses are time-stamped as they arrive so the fixed-step simulation can
## buffer them, and a virtual pad lets tests and demos drive the hero deterministically.

const ACTIONS := {
	"left": [KEY_A, KEY_LEFT], "right": [KEY_D, KEY_RIGHT], "up": [KEY_W, KEY_UP], "down": [KEY_S, KEY_DOWN],
	"jump": [KEY_SPACE, KEY_Z], "roll": [KEY_SHIFT, KEY_C], "attack": [KEY_J, KEY_X], "attack2": [KEY_K, KEY_V],
	"skill1": [KEY_U, KEY_Q], "skill2": [KEY_I, KEY_E], "heal": [KEY_H, KEY_F], "interact": [KEY_R, KEY_ENTER],
	"map": [KEY_TAB, KEY_M], "pause": [KEY_ESCAPE, KEY_P],
}
const PAD := {
	"jump": [JOY_BUTTON_A], "roll": [JOY_BUTTON_B], "attack": [JOY_BUTTON_X], "attack2": [JOY_BUTTON_Y],
	"heal": [JOY_BUTTON_LEFT_SHOULDER], "interact": [JOY_BUTTON_RIGHT_SHOULDER],
	"map": [JOY_BUTTON_BACK], "pause": [JOY_BUTTON_START],
	"left": [JOY_BUTTON_DPAD_LEFT], "right": [JOY_BUTTON_DPAD_RIGHT], "up": [JOY_BUTTON_DPAD_UP], "down": [JOY_BUTTON_DPAD_DOWN],
}
const MOUSE := {"attack": MOUSE_BUTTON_LEFT, "attack2": MOUSE_BUTTON_RIGHT}
const TRIGGERS := {"skill1": JOY_AXIS_TRIGGER_LEFT, "skill2": JOY_AXIS_TRIGGER_RIGHT}

var tick := 0
var virtual := false
var enabled := true
var using_pad := false
var _down := {}
var _stamp := {}          # action -> tick of the last unconsumed press
var _v_axis := Vector2.ZERO

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in ACTIONS:
		if not InputMap.has_action(a):
			InputMap.add_action(a, 0.35)
		for k in ACTIONS[a]:
			var e := InputEventKey.new(); e.physical_keycode = k; InputMap.action_add_event(a, e)
		for b in PAD.get(a, []):
			var j := InputEventJoypadButton.new(); j.button_index = b; InputMap.action_add_event(a, j)
		if MOUSE.has(a):
			var m := InputEventMouseButton.new(); m.button_index = MOUSE[a]; InputMap.action_add_event(a, m)
		if TRIGGERS.has(a):
			var t := InputEventJoypadMotion.new(); t.axis = TRIGGERS[a]; t.axis_value = 1.0; InputMap.action_add_event(a, t)
		_down[a] = false
		_stamp[a] = -9999
	var axes := {"left": [JOY_AXIS_LEFT_X, -1.0], "right": [JOY_AXIS_LEFT_X, 1.0], "up": [JOY_AXIS_LEFT_Y, -1.0], "down": [JOY_AXIS_LEFT_Y, 1.0]}
	for a in axes:
		var m2 := InputEventJoypadMotion.new(); m2.axis = axes[a][0]; m2.axis_value = axes[a][1]; InputMap.action_add_event(a, m2)

func _physics_process(_d: float) -> void:
	tick += 1

func _input(e: InputEvent) -> void:
	if virtual:
		return
	if e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf(e.axis_value) > 0.5):
		using_pad = true
	elif e is InputEventKey or e is InputEventMouseButton:
		using_pad = false
	for a in ACTIONS:
		if e.is_action_pressed(a):
			_down[a] = true
			_stamp[a] = tick
		elif e.is_action_released(a):
			_down[a] = false

# ---- queries used by the simulation
func axis() -> Vector2:
	if not enabled:
		return Vector2.ZERO
	if virtual:
		return _v_axis
	var v := Vector2(Input.get_axis("left", "right"), Input.get_axis("up", "down"))
	return v

func dir_x() -> int:
	var a := axis().x
	return 0 if absf(a) < 0.3 else (1 if a > 0.0 else -1)

func dir_y() -> int:
	var a := axis().y
	return 0 if absf(a) < 0.5 else (1 if a > 0.0 else -1)

func down(a: String) -> bool:
	return enabled and _down.get(a, false)

## True when the action was pressed within the last `buffer` ticks and not consumed yet.
func pressed(a: String, buffer: int = 0) -> bool:
	return enabled and tick - int(_stamp.get(a, -9999)) <= buffer

func consume(a: String) -> void:
	_stamp[a] = -9999

func take(a: String, buffer: int = 0) -> bool:
	if pressed(a, buffer):
		consume(a)
		return true
	return false

func clear() -> void:
	for a in _stamp:
		_stamp[a] = -9999
	if virtual:
		for a in _down:
			_down[a] = false
		_v_axis = Vector2.ZERO

func rumble(strength: float, secs: float) -> void:
	if using_pad and not virtual:
		Input.start_joy_vibration(0, strength * 0.6, strength, secs)

# ---- virtual pad
func v_press(a: String) -> void:
	_down[a] = true
	_stamp[a] = tick
	_sync_axis()

func v_release(a: String) -> void:
	_down[a] = false
	_sync_axis()

func v_tap(a: String) -> void:
	_stamp[a] = tick

func _sync_axis() -> void:
	_v_axis = Vector2(float(_down["right"]) - float(_down["left"]), float(_down["down"]) - float(_down["up"]))
