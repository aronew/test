class_name Run extends Node
## Game flow: the title, the chain of areas with a rest stop between each, loading on a worker thread,
## death, victory, and the modal screens (pause, map, travel, reliquary).

enum S { BOOT, TITLE, LOADING, PLAY, DEAD, VICTORY }

## Area graph. Every exit leads through a rest stop to the named area.
const AREAS := {
	"ramparts": {"biome": "undercroft", "group": "undercroft", "recipe": "start", "tint": Color(0.72, 0.8, 1.0),
		"exits": {"next-a": "cisterns", "next-b": "foundry"}},
	"cisterns": {"biome": "cistern", "group": "cistern", "recipe": "standard", "tint": Color(0.45, 1.0, 0.82),
		"exits": {"next-a": "belfry", "next-b": "foundry"}},
	"foundry": {"biome": "foundry", "group": "foundry", "recipe": "standard", "tint": Color(1.0, 0.62, 0.32),
		"exits": {"next-a": "belfry", "next-b": "cisterns"}},
	"belfry": {"biome": "belfry", "group": "undercroft", "recipe": "boss", "tint": Color(0.85, 0.7, 1.0),
		"exits": {"next": "victory"}},
}
const REST := {"title": "Wayfarer's Rest", "sub": "a breath between the dark and the dark"}
const TIPS := [
	"Rolling passes through blows. Roll late, not early.",
	"Strike back quickly after being hit to win back the orange part of your health.",
	"A flash on an enemy means the blow lands in a third of a second.",
	"Hold down and attack in the air to slam the ground.",
	"Motes are lost when you fall. Bank them at an altar in every rest stop.",
	"Scrolls raise your health as well as the damage of matching gear.",
	"Raise a shield just before a blow lands to parry it.",
	"Elite foes guard a scroll. They hit hard and do not flinch.",
	"Waystones you have touched let you travel between them.",
	"Gear shows its colour: red for Fury, violet for Finesse, green for Fortitude.",
	"A cursed chest pays double, but one hit ends you until ten foes fall.",
	"The longer road gives more scrolls before the Belfry.",
]

var main: Node
var world: World
var hud: Hud
var screens: Screens
var state := S.BOOT
var area_id := ""
var area: Dictionary = {}
var resting := false
var depth := 0                # areas entered this run (rest stops do not count)
var visited: Array = []
var run_seed := 0
var lost_motes := 0
var new_gloam := false
var tip := ""
var boss_started := false
var _thread: Thread
var _dead_t := 0.0
var _step_phase := 0.0
var external := false         # a dev test drives the world directly
var _load_busy := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.exit_requested.connect(_on_exit)
	world.travel_requested.connect(_on_travel)
	world.altar_requested.connect(_on_altar)
	world.boss_slain.connect(_on_boss_slain)
	world.ticked.connect(_on_tick)
	G.hero_died.connect(_on_hero_died)
	G.load_game()
	apply_settings()

func start() -> void:
	to_title()

# ------------------------------------------------------------------ settings
func apply_settings() -> void:
	var s: Dictionary = G.settings
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, float(s["master"]))))
	AudioServer.set_bus_mute(0, float(s["master"]) <= 0.001)
	Sfx.sfx_volume = float(s["sfx"])
	Sfx.set_music_volume(float(s["music"]))
	world.shake_scale = float(s["shake"])
	world.fx.show_numbers = bool(s.get("numbers", true))
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if bool(s["fullscreen"]) else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)

# ------------------------------------------------------------------ stage specs
func tier_for(d: int) -> int:
	return 1 + 3 * d + 2 * G.difficulty

func _spec(id: String, rest_to: String = "") -> Dictionary:
	var seed := run_seed + depth * 7919 + (131 if rest_to != "" else 0) + id.hash() % 1000
	if rest_to != "":
		var from: Dictionary = AREAS[id]
		var to: Dictionary = AREAS[rest_to]
		return {"biome": from["biome"], "group": from["group"], "recipe": "transition", "seed": seed, "tier": tier_for(depth),
			"loot_level": G.loot_level, "gold": 0, "rest": true,
			"exits": {"next": {"to": rest_to, "label": Biomes.def(to["biome"])["title"], "tint": to["tint"]}}}
	var a: Dictionary = AREAS[id]
	var exits := {}
	for k: String in a["exits"]:
		var dest := String(a["exits"][k])
		if dest == "victory":
			exits[k] = {"to": "victory", "label": "Daylight", "tint": Color(1.0, 0.95, 0.8)}
			continue
		if visited.has(dest):
			dest = "belfry"
		var da: Dictionary = AREAS[dest]
		exits[k] = {"to": "rest:" + dest, "label": Biomes.def(da["biome"])["title"], "tint": da["tint"]}
	var d := depth
	return {"biome": a["biome"], "group": a["group"], "recipe": a["recipe"], "seed": seed, "tier": tier_for(d),
		"density": 1.0 + 0.08 * G.difficulty, "extra_tiers": 1 + mini(2, d), "elite_chance": 0.3 + 0.15 * d,
		"loot_level": G.loot_level, "gold": 2200 + 900 * d, "scrolls": 3, "exits": exits}

# ------------------------------------------------------------------ loading
## Fades out, builds the stage on a worker thread, populates it and fades back in.
func load_stage(id: String, rest_to: String = "", after: Callable = Callable()) -> void:
	while _load_busy:                 # never two builds at once: the second waits its turn
		await get_tree().process_frame
	_load_busy = true
	state = S.LOADING
	Inp.enabled = false
	hud.want = 0.0
	tip = TIPS[randi() % TIPS.size()]
	var is_rest := rest_to != ""
	if not is_rest:
		area_id = id
		area = (AREAS[id] as Dictionary).duplicate()
		area.merge(Biomes.def(area["biome"]))
	else:
		area = REST.duplicate()
		area["biome"] = AREAS[id]["biome"]
	resting = is_rest
	screens.loading_title = String(area["title"])
	screens.loading_sub = String(area.get("sub", ""))
	main.fade_to = 1.0
	var t0 := Time.get_ticks_msec()
	while main.fade < 0.999:
		await get_tree().process_frame
	world.paused = true
	var built: Dictionary = {}
	var spec := _spec(id, rest_to)
	for attempt in 4:
		spec["seed"] = int(spec["seed"]) + attempt * 7
		_thread = Thread.new()
		_thread.start(Stage.generate.bind(spec))
		while _thread.is_alive():
			await get_tree().process_frame
		built = _thread.wait_to_finish()
		_thread = null
		if built.get("ok", false):
			break
	if not built.get("ok", false):
		push_error("Could not build stage %s" % id)
		spec = {"biome": "undercroft", "group": "undercroft", "recipe": "start", "seed": 11, "tier": 1, "exits": {}}
		built = Stage.generate(spec)
	Stage.populate(world, built)
	boss_started = false
	_dead_t = 0.0
	if not is_rest:
		G.depth = depth
		G.best_depth = maxi(G.best_depth, depth + 1)
	Sfx.music(String(area.get("music", "")) if not is_rest else "rest")
	if area_id == "belfry" and not is_rest:
		Sfx.music("", 1.0)
	hud.snap()
	world.paused = false
	for i in 3:
		await get_tree().process_frame
	if after.is_valid():
		_load_busy = false
		after.call()
		return
	while Time.get_ticks_msec() - t0 < 1500 and not Inp.virtual:
		await get_tree().process_frame
	_load_busy = false
	Sfx.play("title_card", -2.0)
	_enter_play(false)

func _enter_play(show_card: bool) -> void:
	state = S.PLAY
	main.fade_to = 0.0
	Inp.clear()
	Inp.enabled = true
	world.paused = false
	hud.want = 1.0
	if show_card:
		hud.card(String(area["title"]), String(area.get("sub", "")))
		Sfx.play("title_card", -2.0)
	else:
		hud.card_t = 99.0

# ------------------------------------------------------------------ title / new run
func to_title() -> void:
	run_seed = int(Time.get_unix_time_from_system()) % 1000000 + randi() % 1000
	depth = 0
	visited = ["ramparts"]
	screens.close_all()
	G.new_run(run_seed)
	G.runs -= 1
	load_stage("ramparts", "", _show_title)

func _show_title() -> void:
	state = S.TITLE
	main.fade_to = 0.0
	world.paused = false
	Inp.enabled = false
	hud.want = 0.0
	Sfx.music("title")
	screens.open("title")

## From the title: the first area is already loaded, so play simply begins.
func begin() -> void:
	if state != S.TITLE:
		return
	screens.close_all()
	G.new_run(run_seed)
	lost_motes = 0
	new_gloam = false
	G.save_game()
	Sfx.music(String(area.get("music", "")))
	_enter_play(true)

## A fresh run straight away (from the death or victory screen).
func restart() -> void:
	if state == S.LOADING:
		return
	run_seed = int(Time.get_unix_time_from_system()) % 1000000 + randi() % 1000
	depth = 0
	visited = ["ramparts"]
	screens.close_all()
	G.new_run(run_seed)
	lost_motes = 0
	new_gloam = false
	G.save_game()
	load_stage("ramparts")

# ------------------------------------------------------------------ world events
func _on_exit(t: Thing) -> void:
	if state != S.PLAY:
		return
	var to := String(t.data.get("to", ""))
	if to == "":
		return
	Sfx.play("door")
	if to == "victory":
		_victory()
		return
	if to.begins_with("rest:"):
		G.areas_cleared += 1
		load_stage(area_id, to.substr(5))
	else:
		depth += 1
		visited.append(to)
		G.loot_level = 1 + depth
		load_stage(to)

func _on_travel(_t: Thing) -> void:
	if state == S.PLAY:
		screens.open("travel")

func travel_to(t: Thing) -> void:
	screens.close_all()
	var h := world.hero
	if h == null or t == null or not is_instance_valid(t):
		return
	world.fx.ring(h.position + Vector2(0, -18), 40.0, Color(0.5, 0.85, 1.0, 0.9), 14.0)
	h.stand_at(t.p + Vector2(0.9, 0.0))
	world.cam = h.p * K.CELL + Vector2(0, -34)
	world.fx.ring(t.position + Vector2(0, -18), 46.0, Color(0.5, 0.85, 1.0, 0.9), 18.0)
	world.fx.screen_flash(0.35, Color(0.6, 0.85, 1.0))
	Sfx.play("travel")

## The way out of anywhere, from the pause menu: back to where the area began. Every generated area is checked
## so that nothing traps the hero (Stage.mend), with all its locks shut and with all of them open; this is for
## whatever that check does not see.
func return_to_entrance() -> void:
	screens.close_all()
	var h := world.hero
	if h == null or state != S.PLAY or h.st == Hero.St.DEAD:
		return
	world.fx.ring(h.position + Vector2(0, -18), 40.0, Color(1.0, 0.85, 0.55, 0.9), 14.0)
	h.stand_at(world.start_cell)
	world.cam = h.p * K.CELL + Vector2(0, -34)
	world.fx.ring(h.position + Vector2(0, -18), 46.0, Color(1.0, 0.85, 0.55, 0.9), 18.0)
	world.fx.screen_flash(0.35, Color(1.0, 0.9, 0.7))
	Sfx.play("travel")

func _on_altar(_t: Thing) -> void:
	if state != S.PLAY:
		return
	var n := G.bank_motes()
	if n > 0 and world.hero:
		world.toast(world.hero.position + Vector2(0, -50), "%d motes banked" % n, UiKit.SOUL)
		Sfx.play("mote")
	screens.open("reliquary")

func _on_boss_slain(m: Mob) -> void:
	world.slowmo(0.22, 70)
	world.fx.screen_flash(0.7, Color(1.0, 0.92, 0.8))
	world.add_shake(1.0)
	Sfx.play("boss_die")
	Sfx.music("", 2.5)
	var at := m.center()
	for i in 14:
		world.drop("mote", at + Vector2(G.rng.randf_range(-1.5, 1.5), -G.rng.randf_range(0.2, 1.6)), 1)
	world.drop_gold(at, 600 + 250 * depth)
	world.drop_item(at, Items.random_item(G.rng, ["melee", "bow", "shield", "skill"], G.loot_level + 2, 0.6))
	hud.card("THE BELL IS SILENT", "the way out stands open", UiKit.BRASS, 6.0)

func _on_tick() -> void:
	if state != S.PLAY:
		return
	var h := world.hero
	# boss intro
	var b := world.boss
	if b != null and is_instance_valid(b) and not boss_started and b.target != null:
		boss_started = true
		Sfx.play("bell")
		Sfx.music("belfry", 0.6)
		world.add_shake(0.5)
		hud.card(String(b.def["name"]).to_upper(), "keeper of the last hour", Color(0.9, 0.78, 1.0), 3.6)
	# footsteps
	if h and h.st == Hero.St.NORMAL and h.on_ground and absf(h.v.x) > 0.05:
		_step_phase += absf(h.p.x - h.pp.x)
		if _step_phase >= 1.3:
			_step_phase = 0.0
			Sfx.play("step%d" % (1 + randi() % 3), 0.0, randf_range(0.94, 1.06))
	elif h and h.st == Hero.St.LADDER and absf(h.v.y) > 0.05:
		_step_phase += absf(h.p.y - h.pp.y)
		if _step_phase >= 0.9:
			_step_phase = 0.0
			Sfx.play("ladder", 0.0, randf_range(0.94, 1.06))
	else:
		_step_phase = 1.0

func _on_hero_died() -> void:
	if state != S.PLAY or external:
		return
	state = S.DEAD
	_dead_t = 0.0
	lost_motes = G.motes
	G.motes = 0
	G.kept_gold = int(G.gold * 0.2) if G.has_unlock("keeper") else 0
	G.save_game()
	world.slowmo(0.25, 60)
	Sfx.music("", 1.2)
	Sfx.play("death")
	hud.want = 0.0

func _victory() -> void:
	state = S.VICTORY
	Inp.enabled = false
	G.areas_cleared += 1
	G.bank_motes()
	G.wins += 1
	new_gloam = false
	if G.difficulty >= G.max_difficulty and G.max_difficulty < 5:
		G.max_difficulty += 1
		new_gloam = true
	G.save_game()
	hud.want = 0.0
	Sfx.music("title", 2.0)
	Sfx.play("victory")
	main.fade_to = 0.55
	screens.open("victory")

# ------------------------------------------------------------------ modal helpers
func pause() -> void:
	if state == S.PLAY and screens.mode == "":
		Sfx.play("ui_open")
		screens.open("pause")

func open_map() -> void:
	if state == S.PLAY and screens.mode == "":
		Sfx.play("ui_open")
		screens.open("map")

## Called by the screens when the last modal closes.
func on_modal(open: bool) -> void:
	if state == S.PLAY:
		world.paused = open
		Inp.enabled = not open
		hud.want = 0.0 if open and screens.mode != "map" and screens.mode != "travel" else (0.25 if open else 1.0)
		if not open:
			Inp.clear()

func abandon() -> void:
	G.motes = 0
	G.save_game()
	to_title()

func _process(d: float) -> void:
	if state == S.DEAD:
		_dead_t += d
		if _dead_t > 1.7 and screens.mode == "":
			main.fade_to = 0.5
			screens.open("dead")

func _exit_tree() -> void:
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
