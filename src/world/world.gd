class_name World extends Node2D
## The running level: owns the grid, the hero, every entity and the camera, and advances the fixed-step simulation.

signal ticked
signal mob_killed(m: Mob)
signal exit_requested(t: Thing)
signal travel_requested(t: Thing)
signal altar_requested(t: Thing)
signal boss_slain(m: Mob)
signal toast_added(px: Vector2, text: String, col: Color)
signal item_taken(item: Dictionary)

var level: Level
var hero: Hero
var ents: Array = []            # everything with tick(): mobs, shots, pickups, props
var mobs: Array = []
var traps: Array = []           # hero snares: {p, r, t, dmg, item, hit}
var fx: Fx
var tick := 0
var freeze := 0                 # hit-stop ticks left
var time_scale := 1.0
var slow_t := 0                 # ticks of slow motion left
var _acc := 0.0
var cam := Vector2.ZERO         # camera centre in px
var cam_frac := Vector2.ZERO
var look := 0.0
var shake := 0.0                # trauma 0..1
var shake_dir := Vector2.ZERO
var _shake_off := Vector2.ZERO
var _noise := FastNoiseLite.new()
var lview: LevelView
var biome_id := "undercroft"
var hero_light: PointLight2D
var hero_fill: PointLight2D
var layer_back: Node2D
var layer_ents: Node2D
var layer_fx: Node2D
var paused := false
var things: Array = []
var focus: Node = null          # the usable object or pickup the interact key would act on
var tier := 1
var spec: Dictionary = {}
var boss: Mob = null
var start_cell := Vector2.ZERO
var map_dirty := true
var seen_rooms := {}
var hidden_found := false
var shake_scale := 1.0

func _ready() -> void:
	_noise.frequency = 0.9
	layer_back = Node2D.new(); layer_back.z_index = -20; add_child(layer_back)
	layer_ents = Node2D.new(); layer_ents.z_index = 0; add_child(layer_ents)
	lview = LevelView.new(); add_child(lview)
	layer_fx = Node2D.new(); layer_fx.z_index = 20; add_child(layer_fx)
	fx = Fx.new(); fx.world = self; add_child(fx)

func load_level(L: Level, biome: String = "undercroft") -> void:
	biome_id = biome
	for e in ents:
		if is_instance_valid(e):
			e.queue_free()
	ents.clear()
	mobs.clear()
	traps.clear()
	for t in things:
		if is_instance_valid(t):
			t.queue_free()
	things.clear()
	focus = null
	boss = null
	seen_rooms = {}
	hidden_found = false
	map_dirty = true
	fx.clear()
	level = L
	lview.build(L, biome)
	hero_light = null
	hero_fill = null

func spawn_hero(at: Vector2) -> Hero:
	if hero and is_instance_valid(hero):
		hero.queue_free()
	hero = Hero.new()
	hero.world = self
	hero.lvl = level
	hero.combat = HeroCombat.new()
	hero.combat.hero = hero
	hero.combat.world = self
	hero.z_index = 5
	layer_ents.add_child(hero)
	hero.teleport(at)
	var rig := HeroRig.new()
	rig.hero = hero
	hero.add_child(rig)
	hero.rig = rig
	rig.light_mask = 2                # lit by the world's lamps, never by the glow the hero carries
	hero.jumped.connect(func(air): fx.jump_dust(hero, air); Sfx.play("jump2" if air else "jump", 0.0, randf_range(0.95, 1.06)))
	hero.landed.connect(func(h): fx.land_dust(hero, h); Sfx.play("land", -4.0 + minf(7.0, h * 0.9), randf_range(0.93, 1.07)))
	hero.roll_started.connect(func(): fx.dust(hero.p, 5, Vector2(-hero.facing * 0.6, 0)); Sfx.play("roll"))
	hero.pounded.connect(_on_pound)
	hero.mantled.connect(func(): Sfx.play("mantle"))
	cam = hero.p * K.CELL + Vector2(0, -24)
	if hero_light == null:
		hero_light = lview.add_light(hero.position, 190.0, 0.7, lview.biome["hero_light"], true)
		hero_light.range_item_cull_mask = 1
		hero_fill = lview.add_light(hero.position, 70.0, 0.8, (lview.biome["hero_light"] as Color).lerp(Color.WHITE, 0.5), false)
		hero_fill.range_item_cull_mask = 2      # a soft fill only the hero receives: readable in the dark, never clipped
	return hero

func add_ent(e: Node, layer: Node2D = null) -> void:
	ents.append(e)
	(layer if layer else layer_ents).add_child(e)

func spawn_mob(id: String, at: Vector2, tier: int = 1, elite: bool = false) -> Mob:
	var m := Mob.new()
	m.setup(self, id, at, tier, elite)
	mobs.append(m)
	add_ent(m)
	var rig := MobRig.new()
	m.add_child(rig)
	rig.setup(m)
	m.rig = rig
	return m

func add_shot(s: Shot) -> void:
	s.z_index = 6
	add_ent(s)

func add_trap(at: Vector2, radius: float, life: int, dmg: float, item) -> void:
	traps.append({"p": at, "r": radius, "t": life, "dmg": dmg, "item": item, "cd": {}})
	fx.ring(at * K.CELL, radius * K.CELL, Color(0.5, 1.0, 0.5, 0.8), 14.0)

func add_thing(t: Thing) -> Thing:
	things.append(t)
	layer_ents.add_child(t)
	return t

func on_screen(px: Vector2, margin: float = 40.0) -> bool:
	return absf(px.x - cam.x) < K.VIEW_W * 0.5 + margin and absf(px.y - cam.y) < K.VIEW_H * 0.5 + margin

func toast(px: Vector2, text: String, col: Color = Color.WHITE) -> void:
	toast_added.emit(px, text, col)

func request_exit(t: Thing) -> void:
	exit_requested.emit(t)

func request_travel(t: Thing) -> void:
	travel_requested.emit(t)

func request_altar(t: Thing) -> void:
	altar_requested.emit(t)

func reveal_hidden() -> void:
	hidden_found = true
	map_dirty = true

func drop_item(at: Vector2, item: Dictionary, burst: bool = true) -> Pickup:
	var pk := drop("item", at, 1, burst)
	pk.item = item
	return pk

func drop_scroll(at: Vector2, stat: String) -> Pickup:
	var pk := drop("scroll", at, 1, true)
	pk.stat = stat if stat != "" and stat != "any" else G.STATS[G.rng.randi_range(0, 2)]
	return pk

func drop(kind: String, at: Vector2, value: int = 1, burst: bool = true) -> Pickup:
	var pk := Pickup.new()
	pk.setup(self, kind, at, value)
	if burst:
		pk.v = Vector2(G.rng.randf_range(-0.12, 0.12), -G.rng.randf_range(0.12, 0.28))
		pk.skip_gravity = true
	add_ent(pk)
	return pk

func drop_gold(at: Vector2, amount: int, burst: bool = true) -> void:
	var n := clampi(int(ceil(amount / 12.0)), 1, 6)
	var left := amount
	for i in n:
		var val := int(ceil(left / float(n - i)))
		left -= val
		drop("gold", at + (Vector2.ZERO if burst else Vector2((i - n * 0.5) * 0.35, 0)), val, burst)

## Breakables and hidden walls struck by a melee swing or a blast.
func hit_props(r: Rect2, dir: int, power: float) -> void:
	for t: Thing in things:
		if is_instance_valid(t) and not t.dead and (t.kind == "breakable" or t.kind == "hidden") and r.intersects(t.hit_rect()):
			t.hit(dir, power)

func on_mob_died(m: Mob, dir: int, crit: bool, item) -> void:
	G.on_kill()
	fx.death(m, dir, crit)
	Sfx.play("kill", 0.0, G.rng.randf_range(0.92, 1.08))
	add_shake(0.25, Vector2(dir, 0))
	var at := m.center()
	if m.loot_gold > 0:
		var g := float(m.loot_gold)
		if item != null:
			g *= 1.0 + Items.affix_sum(item, "gold")
		drop_gold(at, int(round(g)))
	for i in m.loot_motes:
		drop("mote", at, 1)
	if item != null and Items.affix_sum(item, "leech") > 0.0:
		G.heal(G.max_hp * Items.affix_sum(item, "leech"))
	if G.has_perk("feast"):
		G.heal(G.max_hp * 0.015)
	if m.loot_scroll != "":
		drop_scroll(at, m.loot_scroll)
	if m.loot_key:
		drop("key", at, 1)
	if m.loot_item != null:
		drop_item(at, m.loot_item)
	if G.curse > 0:
		G.curse -= 1
		G.hp_changed.emit()
		if G.curse == 0:
			toast(hero.position + Vector2(0, -44), "The curse lifts", Color(0.85, 0.6, 1.0))
	mob_killed.emit(m)
	if m.boss:
		boss_slain.emit(m)

func _on_pound(height: float) -> void:
	var big := height >= K.FLOOR_CELLS
	var radius := 2.0 if big else 1.2
	var pw := 90.0 if big else 35.0
	if height >= K.FLOOR_CELLS * 2.5:
		pw *= 1.5
	fx.quake(hero.p)
	add_shake(0.6 if big else 0.35, Vector2(0, 1))
	Sfx.play("pound")
	var it = G.weapons[0]
	var any := false
	for m: Mob in mobs:
		if m.targetable() and absf(m.p.x - hero.p.x) <= radius + m.hw and absf(m.p.y - hero.p.y) < 1.5:
			var dmg: float = hero.combat.damage_for(it, pw, m, false, 1.0) if it != null else pw
			var dealt: float = m.take_hit({"dmg": dmg, "crit": false, "dir": (1 if m.p.x >= hero.p.x else -1), "kb": 0.4, "breach": 2.0, "src": "aoe", "item": it})
			G.rally_heal(dealt)
			any = true
	if any:
		hitstop(6)
	# break floors under the landing
	var cy := int(round(hero.p.y))
	for cx in range(int(floor(hero.p.x - 1.0)), int(floor(hero.p.x + 1.0)) + 1):
		if level.t(cx, cy) == Level.BREAK:
			break_floor(cx, cy)

func break_floor(cx: int, cy: int) -> void:
	var x0 := cx
	while level.t(x0 - 1, cy) == Level.BREAK:
		x0 -= 1
	var x := x0
	while level.t(x, cy) == Level.BREAK:
		var yy := cy
		while level.t(x, yy) == Level.BREAK:
			level.set_t(x, yy, Level.AIR)
			fx.chips(Vector2(x + 0.5, yy + 0.5) * K.CELL, 5, Vector2(0, 1), Color(0.35, 0.33, 0.38), 2.0)
			yy += 1
		x += 1
	Sfx.play("break")
	add_shake(0.4)

func _tick_traps() -> void:
	var i := traps.size() - 1
	while i >= 0:
		var t: Dictionary = traps[i]
		t["t"] -= 1
		if int(t["t"]) % 30 == 0:
			for m: Mob in mobs:
				if m.targetable() and absf(m.p.x - t["p"].x) <= float(t["r"]) and absf(m.p.y - t["p"].y) < 1.5:
					var dealt: float = m.take_hit({"dmg": t["dmg"], "crit": false, "dir": 0, "kb": 0.0, "src": "aoe", "bleed": 2.0, "item": t["item"]})
					G.rally_heal(dealt)
			fx.embers(t["p"] * K.CELL, 4, Color(0.5, 1.0, 0.5), float(t["r"]) * K.CELL)
		if t["t"] <= 0:
			traps.remove_at(i)
		i -= 1

func _tick_things() -> void:
	if hero == null:
		return
	var best: Node = null
	var best_d := 99.0
	var k := things.size() - 1
	while k >= 0:
		var t: Thing = things[k]
		if not is_instance_valid(t) or t.dead:
			things.remove_at(k)
			k -= 1
			continue
		var dx := absf(t.p.x - hero.p.x)
		var dy := absf(t.p.y - hero.p.y)
		var near := dx < 34.0 and dy < 22.0
		t.visible = near
		if t.light:
			t.light.visible = dx < 22.0 and dy < 14.0
		if near:
			t.tick()
			if t.radius > 0.0 and dx <= t.radius and dy < 2.2 and t.can_interact():
				var d := dx + dy * 0.5
				if d < best_d:
					best_d = d
					best = t
		k -= 1
	for e in ents:
		if e is Pickup and is_instance_valid(e) and not e.dead and e.can_interact():
			var d: float = absf(e.p.x - hero.p.x) + absf(e.p.y - hero.p.y) * 0.5
			if absf(e.p.x - hero.p.x) < 1.1 and absf(e.p.y - hero.p.y) < 1.8 and d < best_d + 0.3:
				best_d = d - 0.3
				best = e
	focus = best if hero.st != Hero.St.DEAD else null
	if focus != null and hero.controllable() and Inp.pressed("interact", 6):
		Inp.consume("interact")
		focus.interact(hero)
	# rooms seen, for the map
	var ri := level.room_index(int(hero.p.x), int(hero.p.y - 0.5))
	if ri >= 0 and not seen_rooms.has(ri):
		seen_rooms[ri] = true
		map_dirty = true

# ------------------------------------------------------------------ simulation
func _physics_process(_d: float) -> void:
	if paused or level == null:
		return
	if freeze > 0:
		freeze -= 1
		return
	if slow_t > 0:
		slow_t -= 1
		if slow_t == 0:
			time_scale = 1.0
	_acc += time_scale
	while _acc >= 1.0:
		_acc -= 1.0
		_step()

func _step() -> void:
	tick += 1
	G.tick_run()
	if hero:
		hero.tick()
	var k := mobs.size() - 1
	while k >= 0:
		if not is_instance_valid(mobs[k]) or mobs[k].dead:
			mobs.remove_at(k)
		k -= 1
	_tick_traps()
	fx.tick()
	_tick_things()
	var i := 0
	while i < ents.size():
		var e = ents[i]
		if not is_instance_valid(e) or e.dead:
			if is_instance_valid(e):
				e.queue_free()
			ents.remove_at(i)
			continue
		# far-away creatures with no quarry and far-away loot stand still: nobody can see them
		if hero and (absf(e.p.x - hero.p.x) > 38.0 or absf(e.p.y - hero.p.y) > 24.0):
			if (e is Mob and e.target == null and e.st == Mob.St.IDLE and not e.boss) or e is Pickup:
				e.pp = e.p
				i += 1
				continue
		e.tick()
		i += 1
	lview.refresh()
	ticked.emit()

func hitstop(ticks: int) -> void:
	freeze = maxi(freeze, ticks)

func slowmo(scale: float, ticks: int) -> void:
	time_scale = scale
	slow_t = ticks

func add_shake(amount: float, dir: Vector2 = Vector2.ZERO) -> void:
	shake = minf(1.0, shake + amount)
	if dir != Vector2.ZERO:
		shake_dir = dir.normalized()

# ------------------------------------------------------------------ presentation
func _process(d: float) -> void:
	if level == null:
		return
	var f := Engine.get_physics_interpolation_fraction() if freeze <= 0 else 1.0
	if hero:
		hero.position = hero.render_pos(f).round()
	for e in ents:
		if is_instance_valid(e):
			e.position = e.render_pos(f).round()
			e.visible = on_screen(e.position, 110.0)
	_update_camera(d, f)

func _update_camera(d: float, f: float) -> void:
	var view := Vector2(K.VIEW_W, K.VIEW_H)
	if hero:
		var hp := hero.render_pos(f)
		look = lerpf(look, hero.facing * 34.0, 1.0 - exp(-d * 2.5))
		var target := hp + Vector2(look, -34.0)
		var kx := 1.0 - exp(-d * 10.0)
		var ky := 1.0 - exp(-d * (7.0 if hero.on_ground else 5.0))
		if absf(target.y - cam.y) > 70.0:
			ky = 1.0 - exp(-d * 14.0)
		cam.x = lerpf(cam.x, target.x, kx)
		cam.y = lerpf(cam.y, target.y, ky)
	var lim := Vector2(level.w, level.h) * K.CELL
	cam.x = clampf(cam.x, view.x * 0.5, maxf(view.x * 0.5, lim.x - view.x * 0.5))
	cam.y = clampf(cam.y, view.y * 0.5, maxf(view.y * 0.5, lim.y - view.y * 0.5))
	shake = maxf(0.0, shake - d * 1.6)
	var s := shake * shake
	var t := Time.get_ticks_msec() * 0.001 * 28.0
	_shake_off = Vector2(_noise.get_noise_2d(t, 0.0), _noise.get_noise_2d(0.0, t)) * s * 9.0 * shake_scale + shake_dir * s * 5.0 * sin(t * 2.0) * shake_scale
	var tl := cam + _shake_off - view * 0.5 - Vector2(1, 1)
	var tli := tl.floor()
	cam_frac = tl - tli
	get_viewport().canvas_transform = Transform2D(0.0, -tli)
	lview.set_camera(tl, Time.get_ticks_msec() * 0.001)
	if hero and hero_light:
		hero_light.position = hero.position + Vector2(0, -22)
		if hero_fill:
			hero_fill.position = hero_light.position

func cam_rect() -> Rect2:
	return Rect2(cam - Vector2(K.VIEW_W, K.VIEW_H) * 0.5, Vector2(K.VIEW_W, K.VIEW_H))
