class_name World extends Node2D
## The running level: owns the grid, the hero, every entity and the camera, and advances the fixed-step simulation.

signal ticked
signal mob_killed(m: Mob)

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
var terrain: Polygon2D
var mask_tex: ImageTexture
var _mask_version := -1
var layer_back: Node2D
var layer_ents: Node2D
var layer_fx: Node2D
var paused := false

func _ready() -> void:
	_noise.frequency = 0.9
	layer_back = Node2D.new(); layer_back.z_index = -20; add_child(layer_back)
	layer_ents = Node2D.new(); layer_ents.z_index = 0; add_child(layer_ents)
	terrain = Polygon2D.new(); terrain.z_index = 10; add_child(terrain)
	var sm := ShaderMaterial.new(); sm.shader = load("res://shaders/terrain.gdshader"); terrain.material = sm
	layer_fx = Node2D.new(); layer_fx.z_index = 20; add_child(layer_fx)
	fx = Fx.new(); fx.world = self; add_child(fx)

func load_level(L: Level) -> void:
	for e in ents:
		if is_instance_valid(e):
			e.queue_free()
	ents.clear()
	mobs.clear()
	traps.clear()
	fx.clear()
	level = L
	var sz := Vector2(L.w, L.h) * K.CELL
	terrain.polygon = PackedVector2Array([Vector2.ZERO, Vector2(sz.x, 0), sz, Vector2(0, sz.y)])
	_refresh_mask()
	(terrain.material as ShaderMaterial).set_shader_parameter("grid", Vector2(L.w, L.h))

func _refresh_mask() -> void:
	var img := Image.create_from_data(level.w, level.h, false, Image.FORMAT_R8, level.cells)
	if mask_tex == null or mask_tex.get_width() != level.w or mask_tex.get_height() != level.h:
		mask_tex = ImageTexture.create_from_image(img)
	else:
		mask_tex.update(img)
	(terrain.material as ShaderMaterial).set_shader_parameter("mask", mask_tex)
	_mask_version = level.version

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
	hero.jumped.connect(func(air): fx.jump_dust(hero, air); Sfx.play("jump2" if air else "jump", -4.0))
	hero.landed.connect(func(h): fx.land_dust(hero, h); Sfx.play("land", -6.0 + minf(6.0, h)))
	hero.roll_started.connect(func(): fx.dust(hero.p, 5, Vector2(-hero.facing * 0.6, 0)); Sfx.play("roll", -3.0))
	hero.pounded.connect(_on_pound)
	cam = hero.p * K.CELL + Vector2(0, -24)
	return hero

func add_ent(e: Node, layer: Node2D = null) -> void:
	ents.append(e)
	(layer if layer else layer_ents).add_child(e)

func spawn_mob(id: String, at: Vector2, tier: int = 1, elite: bool = false) -> Mob:
	var m := Mob.new()
	m.setup(self, id, at, tier, elite)
	mobs.append(m)
	add_ent(m)
	return m

func add_shot(s: Shot) -> void:
	s.z_index = 6
	add_ent(s)

func add_trap(at: Vector2, radius: float, life: int, dmg: float, item) -> void:
	traps.append({"p": at, "r": radius, "t": life, "dmg": dmg, "item": item, "cd": {}})
	fx.ring(at * K.CELL, radius * K.CELL, Color(0.5, 1.0, 0.5, 0.8), 14.0)

func drop(kind: String, at: Vector2, value: int = 1, burst: bool = true) -> Pickup:
	var pk := Pickup.new()
	pk.setup(self, kind, at, value)
	if burst:
		pk.v = Vector2(G.rng.randf_range(-0.12, 0.12), -G.rng.randf_range(0.12, 0.28))
		pk.skip_gravity = true
	add_ent(pk)
	return pk

func drop_gold(at: Vector2, amount: int) -> void:
	var n := clampi(int(ceil(amount / 12.0)), 1, 6)
	var left := amount
	for i in n:
		var val := int(ceil(left / float(n - i)))
		left -= val
		drop("gold", at, val)

## Breakables and other props struck by a melee swing.
func hit_props(_r: Rect2, _dir: int, _power: float) -> void:
	pass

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
	mob_killed.emit(m)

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
	var i := 0
	while i < ents.size():
		var e = ents[i]
		if not is_instance_valid(e) or e.dead:
			if is_instance_valid(e):
				e.queue_free()
			ents.remove_at(i)
			continue
		e.tick()
		i += 1
	if level.version != _mask_version:
		_refresh_mask()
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
	_shake_off = Vector2(_noise.get_noise_2d(t, 0.0), _noise.get_noise_2d(0.0, t)) * s * 9.0 + shake_dir * s * 5.0 * sin(t * 2.0)
	var tl := cam + _shake_off - view * 0.5 - Vector2(1, 1)
	var tli := tl.floor()
	cam_frac = tl - tli
	get_viewport().canvas_transform = Transform2D(0.0, -tli)

func cam_rect() -> Rect2:
	return Rect2(cam - Vector2(K.VIEW_W, K.VIEW_H) * 0.5, Vector2(K.VIEW_W, K.VIEW_H))
