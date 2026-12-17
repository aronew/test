extends RefCounted
## Real input events, not the virtual pad: keyboard and mouse through the menus, then movement, a jump,
## a strike, pause and the map in play. Every other test bypasses this path.

var h

func key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func tap(code: Key, hold: int = 3) -> void:
	key(code, true)
	await h.ticks(hold)
	key(code, false)
	await h.ticks(3)

## Menu rectangles are in the 1280x720 canvas; events arrive in window pixels.
func to_window(pos: Vector2) -> Vector2:
	var ws := Vector2(DisplayServer.window_get_size())
	var k := minf(ws.x / 1280.0, ws.y / 720.0)
	return (ws - Vector2(1280, 720) * k) * 0.5 + pos * k

func mouse_move(pos: Vector2) -> void:
	pos = to_window(pos)
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)

func click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	mouse_move(pos)
	pos = to_window(pos)
	await h.ticks(2)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.global_position = pos
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await h.ticks(2)

func stick(axis: JoyAxis, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = v
	Input.parse_input_event(e)

## Press a pad button; `release` false leaves it held (pass true later with hold 1 to let go).
func pad(button: JoyButton, hold: int = 3, release: bool = true) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	if not (hold == 1 and release and Input.is_joy_button_pressed(0, button)):
		Input.parse_input_event(e)
		await h.ticks(hold)
	if release:
		var u := InputEventJoypadButton.new()
		u.button_index = button
		u.pressed = false
		Input.parse_input_event(u)
		await h.ticks(3)

func run(hh) -> void:
	h = hh
	var rn: Run = h.main.run
	var scr: Screens = h.main.screens
	rn.external = false
	rn.start()
	await h.until(func(): return rn.state == Run.S.TITLE, 1500)
	Inp.virtual = false
	await h.ticks(20)
	# ---- title with the keyboard
	h.expect("title is open", scr.mode == "title" and scr.sel == 0)
	await tap(KEY_DOWN)
	h.expect("down arrow moves the selection", scr.sel == 1)
	await tap(KEY_UP)
	h.expect("up arrow moves it back", scr.sel == 0)
	var want := -1
	for i in scr.items.size():
		if scr.items[i]["id"] == "settings":
			want = i
	for i in want:
		await tap(KEY_S)
	h.expect("S walks down to Settings", scr.sel == want)
	await tap(KEY_ENTER)
	await h.ticks(12)
	h.expect("Enter opens Settings", scr.mode == "settings")
	var vol: float = G.settings["master"]
	await tap(KEY_LEFT)
	h.expect("left arrow lowers a slider", float(G.settings["master"]) < vol)
	await tap(KEY_RIGHT)
	h.expect("right arrow raises it again", is_equal_approx(float(G.settings["master"]), vol))
	await tap(KEY_ESCAPE)
	await h.ticks(12)
	h.expect("Esc returns to the title", scr.mode == "title")
	# ---- mouse
	var r: Rect2 = scr._rects[want]
	mouse_move(r.get_center())
	await h.ticks(4)
	h.expect("hovering selects a row", scr.sel == want)
	await click((scr._rects[0] as Rect2).get_center())
	await h.until(func(): return rn.state == Run.S.PLAY, 600)
	h.expect("clicking Begin starts the run", rn.state == Run.S.PLAY and scr.mode == "")
	await h.ticks(30)
	# ---- play with the keyboard
	var hero: Hero = h.hero
	G.godmode = true
	var x0 := hero.p.x
	key(KEY_D, true)
	await h.ticks(40)
	key(KEY_D, false)
	var moved_r := hero.p.x - x0
	var faced_r := hero.facing == 1
	var x_mid := hero.p.x
	key(KEY_A, true)
	await h.ticks(40)
	key(KEY_A, false)
	await h.ticks(10)
	# the start room is random: one side may be a wall, so ask for the turn and for ground covered either way
	h.expect("D faces and runs right, A left", faced_r and hero.facing == -1 and moved_r >= 0.0 and hero.p.x <= x_mid and maxf(moved_r, x_mid - hero.p.x) > 1.5)
	key(KEY_SPACE, true)
	await h.ticks(6)
	var up := not hero.on_ground and hero.v.y < 0.0
	await h.ticks(12)
	key(KEY_SPACE, false)
	h.expect("Space jumps", up)
	await h.until(func(): return hero.on_ground, 200)
	var seq: int = hero.combat.swing_seq
	await tap(KEY_J)
	await h.ticks(20)
	h.expect("J strikes", hero.combat.swing_seq > seq)
	await h.ticks(50)
	seq = hero.combat.swing_seq
	await click(Vector2(900, 300))
	await h.ticks(20)
	h.expect("left mouse strikes", hero.combat.swing_seq > seq)
	var rolled := [false]
	hero.roll_started.connect(func(): rolled[0] = true)
	await h.shot("input_play")
	await tap(KEY_SHIFT)
	await h.ticks(10)
	h.expect("Shift rolls", rolled[0])
	await h.ticks(60)
	# ---- pause and map
	await tap(KEY_ESCAPE)
	await h.ticks(15)
	h.expect("Esc pauses", scr.mode == "pause" and h.world.paused)
	await h.shot("input_pause")
	var tick0: int = h.world.tick
	await h.ticks(20)
	h.expect("the world stands still while paused", h.world.tick == tick0)
	await tap(KEY_ESCAPE)
	await h.ticks(15)
	h.expect("Esc resumes", scr.mode == "" and not h.world.paused)
	await tap(KEY_TAB)
	await h.ticks(15)
	h.expect("Tab opens the map", scr.mode == "map")
	await h.shot("input_map")
	await tap(KEY_TAB)
	await h.ticks(15)
	h.expect("Tab closes it", scr.mode == "")
	# ---- gamepad
	await h.ticks(30)
	var x1 := hero.p.x
	stick(JOY_AXIS_LEFT_X, 1.0)
	await h.ticks(40)
	stick(JOY_AXIS_LEFT_X, 0.0)
	await h.ticks(10)
	if hero.p.x < x1 + 1.5:            # a wall on that side: try the other way
		x1 = hero.p.x
		stick(JOY_AXIS_LEFT_X, -1.0)
		await h.ticks(40)
		stick(JOY_AXIS_LEFT_X, 0.0)
		await h.ticks(10)
	h.expect("left stick runs", absf(hero.p.x - x1) > 1.5)
	h.expect("prompts switch to gamepad names", Inp.using_pad)
	await pad(JOY_BUTTON_A, 6, false)
	var up2 := not hero.on_ground and hero.v.y < 0.0
	await pad(JOY_BUTTON_A, 1, true)
	h.expect("A jumps", up2)
	await h.until(func(): return hero.on_ground, 200)
	seq = hero.combat.swing_seq
	await pad(JOY_BUTTON_X)
	await h.ticks(20)
	h.expect("X strikes", hero.combat.swing_seq > seq)
	await h.ticks(50)
	await pad(JOY_BUTTON_START)
	await h.ticks(15)
	h.expect("Start pauses", scr.mode == "pause")
	await pad(JOY_BUTTON_DPAD_DOWN)
	h.expect("d-pad moves the selection", scr.sel == 1)
	await pad(JOY_BUTTON_B)
	await h.ticks(15)
	h.expect("B backs out of the menu", scr.mode == "")
	G.godmode = false
	Inp.virtual = true
