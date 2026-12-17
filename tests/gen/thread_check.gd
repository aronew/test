extends SceneTree
## Thread-safety check for the generator: the same levels built one after another on the main thread and
## concurrently on background threads (sharing one prepared pool) must be identical.
##
##   godot --headless --path . -s res://tests/gen/thread_check.gd [-- --group undercroft --levels 12 --threads 4]
##
## Exits 1 on any difference.

const LevelGen = preload("res://src/gen/level_gen.gd")

var _results: Dictionary = {}
var _mutex := Mutex.new()


static func _args() -> Dictionary:
	var out: Dictionary = {}
	var a: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i + 1 < a.size():
		if a[i].begins_with("--"):
			out[a[i].substr(2)] = a[i + 1]
			i += 2
		else:
			i += 1
	return out


static func _job(i: int, group: String) -> Dictionary:
	var recipes: Array = ["start", "standard", "boss", "transition", "standard", "start"]
	return {"group": group, "recipe": recipes[i % recipes.size()], "seed": 1000 + i * 37}


static func _key(level: Dictionary) -> String:
	var l: Dictionary = level.duplicate()
	l.erase("ext")
	return JSON.stringify(l, "", true, true)


func _worker(first: int, step: int, count: int, group: String, pool: Dictionary) -> void:
	var i: int = first
	while i < count:
		var o: Dictionary = _job(i, group)
		o["pool"] = pool
		var k: String = _key(LevelGen.build(o))
		_mutex.lock()
		_results[i] = k
		_mutex.unlock()
		i += step


func _initialize() -> void:
	var args: Dictionary = _args()
	var group: String = args.get("group", "undercroft")
	var count: int = int(args.get("levels", "12"))
	var n_threads: int = int(args.get("threads", "4"))
	var pool: Dictionary = LevelGen.get_pool(group)
	if pool["templates"].is_empty():
		push_error("no templates for group " + group)
		quit(2)
		return
	var t0: int = Time.get_ticks_msec()
	var want: Array = []
	for i: int in count:
		var o: Dictionary = _job(i, group)
		o["pool"] = pool
		want.append(_key(LevelGen.build(o)))
	var t_seq: int = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	var threads: Array = []
	for t: int in n_threads:
		var th := Thread.new()
		th.start(_worker.bind(t, n_threads, count, group, pool))
		threads.append(th)
	# a second pool lookup from the main thread while the workers run
	var again: Dictionary = LevelGen.get_pool(group)
	for th: Thread in threads:
		th.wait_to_finish()
	var t_par: int = Time.get_ticks_msec() - t0
	var bad: int = 0
	for i: int in count:
		if _results.get(i, "") != want[i]:
			bad += 1
			print("DIFFERENT: job %d (%s seed %d)" % [i, _job(i, group)["recipe"], _job(i, group)["seed"]])
	if again != pool:
		bad += 1
		print("DIFFERENT: get_pool returned another pool")
	print("thread check [%s]: %d levels, sequential %d ms, %d threads %d ms, %d different" % [group, count, t_seq, n_threads, t_par, bad])
	print("THREADS OK" if bad == 0 else "THREADS FAILED")
	quit(1 if bad > 0 else 0)
