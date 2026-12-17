extends Node
## Developer harness. `godot --path . -- --test=<name>` runs res://tests/<name>.gd with a virtual pad:
## the script gets this node as `h` and can press keys, wait for ticks, read state and save screenshots.

var main: Node
var args := {}
var failed := 0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var kv := s.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("biome"):
		main.world.biome_id = String(args["biome"])
	if args.has("test"):
		main.run.external = true
		_run_test.call_deferred(String(args["test"]))
	else:
		main.run.start.call_deferred()

func _run_test(name: String) -> void:
	Inp.virtual = true
	var t = load("res://tests/%s.gd" % name).new()
	if args.has("json"):
		load_json(String(args["json"]))
	elif t.has_method("level"):
		main.world.load_level(Level.from_rows(t.level()), main.world.biome_id)
		main.world.spawn_hero(t.start())
	await t.run(self)
	print("TEST %s: %s" % [name, "FAILED (%d)" % failed if failed > 0 else "ok"])
	get_tree().quit(1 if failed > 0 else 0)

func load_json(path: String) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var L := Level.from_gen(d)
	main.world.load_level(L, main.world.biome_id)
	var at := Vector2(L.w * 0.5, L.h * 0.5)
	for m in L.markers:
		if m["type"] == "Start":
			at = Vector2(float(m["x"]) + 0.5, float(L.ground_y(int(m["x"]), int(m["y"]))))
	main.world.spawn_hero(at)

# ---- helpers for test scripts
var world: World:
	get: return main.world
var hero: Hero:
	get: return main.world.hero

func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func secs(s: float) -> void:
	await ticks(int(round(s * 60.0)))

func press(a: String) -> void:
	Inp.v_press(a)

func release(a: String) -> void:
	Inp.v_release(a)

func tap(a: String, hold: int = 2) -> void:
	Inp.v_press(a)
	await ticks(hold)
	Inp.v_release(a)

func release_all() -> void:
	for a in Inp.ACTIONS:
		Inp.v_release(a)

## Waits for a condition. Headless runs thousands of ticks a second, so the limit is also held to its
## wall-clock length: anything done on a worker thread (stage building) gets real time to finish.
func until(cond: Callable, max_ticks: int = 600) -> int:
	var n := 0
	var t0 := Time.get_ticks_msec()
	while not cond.call() and (n < max_ticks or Time.get_ticks_msec() - t0 < max_ticks * 1000 / 60):
		await get_tree().physics_frame
		n += 1
	return n

func shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://out"))
	img.save_png("res://out/%s.png" % name)

## Screenshot plus a log line with the hero's screen position, so a script can crop around it.
func snap(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var o: Vector2 = main.world.get_viewport().canvas_transform.origin
	var sp: Vector2 = (hero.position + o - Vector2(1, 1) - main.world.cam_frac) * 2.0
	print("SNAP %s %d %d" % [name, int(sp.x), int(sp.y)])
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://out"))
	img.save_png("res://out/%s.png" % name)

func check(label: String, got: float, want: float, tol: float) -> void:
	var ok := absf(got - want) <= tol
	if not ok:
		failed += 1
	print("  %-34s %8.3f  (want %.3f ±%.3f)  %s" % [label, got, want, tol, "ok" if ok else "FAIL"])

func expect(label: String, cond: bool) -> void:
	if not cond:
		failed += 1
	print("  %-34s %s" % [label, "ok" if cond else "FAIL"])
