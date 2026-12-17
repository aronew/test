class_name Thing extends Node2D
## A placed world object: torches, chests, doors, teleporters, fountains, breakables, hazards.
## `p` is the anchor in cells (floor contact for standing objects). The world ticks things near the hero and
## offers the nearest usable one to the interact key.

var world: World
var kind := ""
var p := Vector2.ZERO
var data: Dictionary = {}
var used := false
var dead := false
var radius := 1.7
var age := 0
var sprite: Sprite2D
var glow: Node2D
var light: PointLight2D
var cells: Array = []             # door / hidden wall cells this thing owns
var hp := 1.0
var shake := 0.0
var open_t := -1

static func make(w: World, kind_: String, at: Vector2, d: Dictionary = {}) -> Thing:
	var t := Thing.new()
	t.world = w
	t.kind = kind_
	t.p = at
	t.data = d
	t.position = (at * K.CELL).round()
	t._build()
	return t

func pal() -> Dictionary:
	return world.lview.prop_pal

func _sprite(prop: String, variant: int = 0, z: int = 0) -> Dictionary:
	var pr := Props.get_prop(prop, pal(), variant)
	if sprite == null:
		sprite = Sprite2D.new()
		sprite.centered = false
		add_child(sprite)
	sprite.texture = pr["tex"]
	sprite.offset = -(pr["anchor"] as Vector2)
	sprite.z_index = z
	if pr.get("unlit", false):
		var m := CanvasItemMaterial.new()
		m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		sprite.material = m
	else:
		sprite.material = LevelView.soft_mat(0.5)
	return pr

func _glow() -> void:
	glow = Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	glow.material = m
	glow.z_index = 2
	add_child(glow)
	glow.draw.connect(_draw_glow)

func _build() -> void:
	match kind:
		"torch":
			_sprite("sconce")
			_glow()
			z_index = -30
			light = world.lview.add_light(position + Vector2(0, -6), 250.0, 2.0, world.lview.biome["light"], true, true)
		"brazier":
			_sprite("brazier")
			_glow()
			z_index = -5
			light = world.lview.add_light(position + Vector2(0, -22), 270.0, 2.1, world.lview.biome["light"], true, true)
		"chest", "chest_paid", "chest_cursed":
			_sprite(kind)
			_glow()
			z_index = -4
		"teleporter":
			var pr := _sprite("obelisk")
			_glow()
			z_index = -6
			light = world.lview.add_light(position + Vector2(0, -22), 90.0, 0.5, Color(0.4, 0.7, 1.0), false)
		"exit":
			_sprite("gate")
			_glow()
			z_index = -35
			light = world.lview.add_light(position + Vector2(0, -30), 120.0, 0.8, data.get("tint", Color(0.6, 0.8, 1.0)), false)
		"fountain":
			_sprite("fountain")
			_glow()
			z_index = -5
			light = world.lview.add_light(position + Vector2(0, -16), 110.0, 0.8, Color(0.5, 1.0, 0.75), false)
		"altar":
			_sprite("statue", 0)
			_glow()
			z_index = -6
			radius = 2.0
			light = world.lview.add_light(position + Vector2(0, -24), 120.0, 0.8, Color(0.5, 0.9, 1.0), false)
		"stall":
			_sprite("stall")
			z_index = -8
			radius = 0.0
			light = world.lview.add_light(position + Vector2(0, -30), 130.0, 0.9, Color(1.0, 0.8, 0.5), false)
		"lock_key", "lock_rune":
			var pr := _sprite("lock_seal")
			_glow()
			z_index = 12
			radius = 2.2
			var top := 999.0
			var bot := -999.0
			for c: Vector2i in cells_of():
				top = minf(top, c.y)
				bot = maxf(bot, c.y + 1.0)
			sprite.position = Vector2(0, ((top + bot) * 0.5 - p.y) * K.CELL)
		"hidden":
			radius = 0.0
		"breakable":
			_sprite(String(data.get("prop", "barrel")), int(data.get("variant", 0)))
			z_index = -3
			radius = 0.0
			hp = 1.0
		"spikes":
			sprite = null
			z_index = 9
			radius = 0.0
		"bell":
			_sprite("bell")
			z_index = -36
			radius = 0.0
	if kind == "lock_key" or kind == "lock_rune" or kind == "hidden":
		for c: Vector2i in cells_of():
			world.level.set_t(c.x, c.y, Level.DOOR if kind != "hidden" else Level.BREAK)

func cells_of() -> Array:
	if not cells.is_empty():
		return cells
	cells = data.get("cells", [])
	return cells

# ------------------------------------------------------------------ interaction
func can_interact() -> bool:
	if dead or radius <= 0.0:
		return false
	match kind:
		"chest", "chest_paid", "chest_cursed":
			return not used
		"exit":
			return world.boss == null or not is_instance_valid(world.boss) or world.boss.st == Mob.St.DEAD
		"teleporter", "altar":
			return true
		"fountain":
			return not used
		"lock_key", "lock_rune":
			return not used
	return false

func prompt() -> String:
	match kind:
		"chest": return "Open"
		"chest_paid": return "Pay %d" % int(data.get("toll", 500))
		"chest_cursed": return "Open (cursed)"
		"teleporter": return "Travel" if used else "Attune"
		"exit": return "Enter: %s" % String(data.get("label", "onward"))
		"fountain": return "Drink"
		"altar": return "Kneel"
		"lock_key": return "Unlock (needs a key)" if G.keys <= 0 else "Unlock"
		"lock_rune": return "Break the seal" if G.has_unlock("rune") else "Sealed: needs the Sunder Rune"
	return ""

func interact(h: Hero) -> void:
	match kind:
		"chest":
			_open_chest(h, 0.0)
		"chest_paid":
			var toll := int(data.get("toll", 500))
			if G.gold < toll:
				world.toast(position + Vector2(0, -26), "Not enough brass", Color(1, 0.5, 0.4))
				Sfx.play("empty")
				return
			G.add_gold(-toll)
			_open_chest(h, 1.0)
		"chest_cursed":
			G.curse += 10
			G.hp_changed.emit()
			world.toast(position + Vector2(0, -30), "Cursed: 10 kills", Color(0.85, 0.4, 1.0))
			world.fx.ring(position + Vector2(0, -8), 40.0, Color(0.8, 0.3, 1.0, 0.9), 16.0)
			Sfx.play("curse")
			_open_chest(h, 1.0)
			world.drop_scroll(p + Vector2(0, -0.5), "")
		"teleporter":
			if not used:
				used = true
				world.fx.ring(position + Vector2(0, -18), 36.0, Color(0.5, 0.8, 1.0, 0.9), 16.0)
				Sfx.play("attune")
				light.energy = 1.2
				light.set_meta("base", 1.2)
				world.map_dirty = true
			else:
				world.request_travel(self)
		"exit":
			world.request_exit(self)
		"fountain":
			used = true
			G.phials = G.phials_max
			G.heal(G.max_hp)
			G.inventory_changed.emit()
			world.fx.heal(h)
			world.fx.ring(position + Vector2(0, -12), 40.0, Color(0.5, 1.0, 0.7, 0.9), 16.0)
			Sfx.play("heal")
			light.energy = 0.25
			light.set_meta("base", 0.25)
		"altar":
			world.request_altar(self)
		"lock_key":
			if G.keys <= 0:
				world.toast(position + Vector2(0, -40), "Locked", Color(1, 0.8, 0.4))
				Sfx.play("empty")
				return
			G.keys -= 1
			G.inventory_changed.emit()
			_unseal()
		"lock_rune":
			if not G.has_unlock("rune"):
				world.toast(position + Vector2(0, -40), "Sealed", Color(0.6, 0.9, 1.0))
				Sfx.play("empty")
				return
			_unseal()

func _unseal() -> void:
	used = true
	dead = true
	for c: Vector2i in cells_of():
		world.level.set_t(c.x, c.y, Level.AIR)
		world.fx.sparks(Vector2(c.x + 0.5, c.y + 0.5) * K.CELL, 4, Vector2.ZERO, Color(0.7, 0.9, 1.0), 2.5)
	Sfx.play("unlock")
	world.add_shake(0.3)
	queue_free()

func _open_chest(_h: Hero, bonus: float) -> void:
	used = true
	open_t = 0
	_sprite("chest_open")
	Sfx.play("chest")
	world.add_shake(0.15)
	world.fx.sparks(position + Vector2(0, -10), 12, Vector2(0, -1), Color(1.0, 0.9, 0.5), 3.5)
	world.fx.ring(position + Vector2(0, -8), 30.0, Color(1.0, 0.9, 0.5, 0.9), 12.0)
	var at := p + Vector2(0, -0.6)
	var kinds: Array = data.get("kinds", ["melee", "bow", "shield", "skill"])
	var it := Items.random_item(G.rng, kinds, G.loot_level + int(bonus), 0.15 + bonus * 0.35)
	world.drop_item(at, it)
	world.drop_gold(at, int(data.get("gold", 60)))
	if data.get("key", false):
		world.drop("key", at, 1)
	if data.get("scroll", false):
		world.drop_scroll(at + Vector2(0.8, 0), "")

## Struck by a melee swing or an explosion. Returns true when something happened.
func hit(dir: int, _power: float) -> bool:
	if dead:
		return false
	match kind:
		"breakable":
			dead = true
			var at := position + Vector2(0, -8)
			world.fx.chips(at, 8, Vector2(dir, -0.5), Color(0.55, 0.4, 0.3), 2.6)
			world.fx.dust(p, 3, Vector2(dir * 0.3, -0.2))
			Sfx.play("smash", 0.0, G.rng.randf_range(0.93, 1.07))
			var roll := G.rng.randf()
			if roll < 0.45:
				world.drop_gold(p + Vector2(0, -0.4), G.rng.randi_range(4, 14))
			elif roll < 0.5:
				world.drop("food", p + Vector2(0, -0.4), 1)
			queue_free()
			return true
		"hidden":
			dead = true
			for c: Vector2i in cells_of():
				world.level.set_t(c.x, c.y, Level.AIR)
				world.fx.chips(Vector2(c.x + 0.5, c.y + 0.5) * K.CELL, 4, Vector2(dir, -0.3), Color(0.4, 0.4, 0.5), 2.6)
			Sfx.play("break")
			world.add_shake(0.45)
			world.toast(position + Vector2(0, -30), "A hidden way!", Color(1.0, 0.9, 0.6))
			world.reveal_hidden()
			queue_free()
			return true
	return false

func hit_rect() -> Rect2:
	if kind == "hidden":
		var r := Rect2()
		var first := true
		for c: Vector2i in cells_of():
			var cr := Rect2(c.x, c.y, 1, 1)
			r = cr if first else r.merge(cr)
			first = false
		return r
	return Rect2(p.x - 0.4, p.y - 0.9, 0.8, 0.9)

# ------------------------------------------------------------------ tick + draw
func tick() -> void:
	age += 1
	if open_t >= 0:
		open_t += 1
	if kind == "spikes":
		var h := world.hero
		if h and h.st != Hero.St.DEAD and h.st != Hero.St.ROLL:
			var w := float(data.get("w", 1))
			if h.p.x + h.hw > p.x and h.p.x - h.hw < p.x + w and absf(h.p.y - p.y) < 0.35 and h.v.y >= 0.0:
				var res := h.hurt(12.0 * G.enemy_damage_mul(world.tier), h.p.x - h.facing, 0.3, null)
				if res == Hero.HURT_TAKEN:
					h.v.y = -0.2
					h.on_ground = false
	if (kind == "torch" or kind == "brazier") and age % 9 == 0 and world.on_screen(position, 60.0):
		world.fx.embers(position + Vector2(0, -8 if kind == "torch" else -20), 1, Color(1.0, 0.7, 0.3, 0.9), 3.0)

func _process(_d: float) -> void:
	if not visible:
		return
	if glow:
		glow.queue_redraw()
	if kind == "spikes":
		queue_redraw()

func _draw() -> void:
	if kind == "spikes":
		var pr := Props.get_prop("spikes", pal(), 0)
		for i in int(data.get("w", 1)):
			draw_texture(pr["tex"], Vector2(i * K.CELL, -11))

func _flame(at: Vector2, s: float) -> void:
	var t := Time.get_ticks_msec() * 0.001 + position.x * 0.13
	var fl := sin(t * 11.0) * 0.5 + sin(t * 23.0) * 0.3
	var sway := sin(t * 5.0) * 1.2 * s
	var hgt := (8.0 + fl * 1.6) * s
	var w := 3.2 * s
	glow.draw_colored_polygon(PackedVector2Array([at + Vector2(-w, 0), at + Vector2(-w * 0.7, -hgt * 0.5), at + Vector2(sway, -hgt), at + Vector2(w * 0.7, -hgt * 0.45), at + Vector2(w, 0), at + Vector2(0, 2.0 * s)]), Color(1.0, 0.45, 0.12, 0.9))
	glow.draw_colored_polygon(PackedVector2Array([at + Vector2(-w * 0.6, 0), at + Vector2(sway * 0.6, -hgt * 0.68), at + Vector2(w * 0.6, 0), at + Vector2(0, 1.5 * s)]), Color(1.0, 0.8, 0.3, 0.9))
	glow.draw_colored_polygon(PackedVector2Array([at + Vector2(-w * 0.3, 0), at + Vector2(sway * 0.3, -hgt * 0.36), at + Vector2(w * 0.3, 0)]), Color(1.0, 1.0, 0.85, 1.0))
	glow.draw_circle(at + Vector2(0, -hgt * 0.4), 10.0 * s, Color(1.0, 0.6, 0.2, 0.06))

func _draw_glow() -> void:
	var t := Time.get_ticks_msec() * 0.001
	match kind:
		"torch":
			_flame(Vector2(0, -1), 0.85)
		"brazier":
			_flame(Vector2(0, -17), 1.25)
		"chest", "chest_paid", "chest_cursed":
			if not used:
				var cl := Color(1.0, 0.85, 0.4) if kind != "chest_cursed" else Color(0.8, 0.35, 1.0)
				if kind == "chest_paid":
					cl = Color(0.5, 0.8, 1.0)
				var a := 0.10 + 0.05 * sin(t * 3.0)
				glow.draw_circle(Vector2(0, -8), 16.0, Color(cl.r, cl.g, cl.b, a))
				for i in 3:
					var ph := fmod(t * 0.6 + i * 0.33, 1.0)
					glow.draw_rect(Rect2(Vector2(-8 + i * 8 + sin(t * 2.0 + i) * 2.0, -10.0 - ph * 16.0), Vector2(1.2, 1.2)), Color(cl.r, cl.g, cl.b, 1.0 - ph))
		"teleporter":
			var cl := Color(0.45, 0.75, 1.0) if used else Color(0.35, 0.45, 0.7)
			var a := (0.2 + 0.1 * sin(t * 2.5)) * (1.0 if used else 0.4)
			glow.draw_circle(Vector2(0, -20), 14.0, Color(cl.r, cl.g, cl.b, a * 0.6))
			if used:
				for i in 5:
					var ph := fmod(t * 0.5 + i * 0.2, 1.0)
					var ang := i * 1.3 + t
					glow.draw_rect(Rect2(Vector2(cos(ang) * 10.0, -4.0 - ph * 36.0), Vector2(1.2, 1.2)), Color(cl.r, cl.g, cl.b, 1.0 - ph))
		"exit":
			var cl: Color = data.get("tint", Color(0.6, 0.8, 1.0))
			for i in 6:
				var yy := -8.0 - i * 8.0
				var ww := 15.0 - maxf(0.0, i - 3.0) * 4.0
				var a := 0.10 + 0.05 * sin(t * 2.0 + i * 0.8)
				glow.draw_rect(Rect2(-ww, yy - 8.0, ww * 2.0, 8.0), Color(cl.r, cl.g, cl.b, a))
			for i in 6:
				var ph := fmod(t * 0.4 + i * 0.17, 1.0)
				glow.draw_rect(Rect2(Vector2(-12 + i * 5 + sin(t + i) * 2.0, -2.0 - ph * 50.0), Vector2(1.2, 1.2)), Color(cl.r, cl.g, cl.b, 0.9 * (1.0 - ph)))
		"fountain":
			if not used:
				var cl := Color(0.5, 1.0, 0.75)
				glow.draw_rect(Rect2(-14, -15, 28, 2), Color(cl.r, cl.g, cl.b, 0.6 + 0.2 * sin(t * 3.0)))
				for i in 5:
					var ph := fmod(t * 0.7 + i * 0.2, 1.0)
					glow.draw_rect(Rect2(Vector2(-10 + i * 5, -15.0 - ph * 18.0), Vector2(1.2, 1.2)), Color(cl.r, cl.g, cl.b, 1.0 - ph))
		"altar":
			var cl := Color(0.5, 0.9, 1.0)
			glow.draw_circle(Vector2(0.5, -31), 3.0 + sin(t * 3.0), Color(cl.r, cl.g, cl.b, 0.5))
			glow.draw_circle(Vector2(0.5, -31), 9.0, Color(cl.r, cl.g, cl.b, 0.12))
		"lock_key", "lock_rune":
			var cl := Color(1.0, 0.8, 0.4) if kind == "lock_key" else Color(0.5, 0.9, 1.0)
			var sy := sprite.position.y
			var top := 999.0
			var bot := -999.0
			for c: Vector2i in cells_of():
				top = minf(top, c.y)
				bot = maxf(bot, c.y + 1.0)
			var y0 := (top - p.y) * K.CELL
			var y1 := (bot - p.y) * K.CELL
			glow.draw_rect(Rect2(-3, y0, 6, y1 - y0), Color(cl.r, cl.g, cl.b, 0.16 + 0.06 * sin(t * 3.0)))
			glow.draw_rect(Rect2(-1, y0, 2, y1 - y0), Color(cl.r, cl.g, cl.b, 0.5))
			glow.draw_circle(Vector2(0, sy), 16.0, Color(cl.r, cl.g, cl.b, 0.12))
