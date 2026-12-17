class_name Pickup extends Entity
## Loot on the ground: gold and motes fly to the hero; food heals on touch; gear and scrolls wait for the interact key.

var kind := "gold"       # gold, mote, food, key, item, scroll
var value := 1
var item = null
var stat := ""
var age := 0
var magnet := false
var bob := 0.0
var taken := false
var price := 0

func setup(w: World, kind_: String, at: Vector2, value_: int = 1) -> void:
	world = w
	lvl = w.level
	kind = kind_
	value = value_
	hw = 0.2
	hh = 0.4
	fric_x = 0.94
	teleport(at)

func tick() -> void:
	age += 1
	bob += 0.08
	var h := world.hero
	if h == null:
		phys()
		return
	var d := h.center() - center()
	var auto := (kind == "gold" or kind == "mote" or kind == "food" or kind == "key") and price == 0
	if auto and age > 20 and h.st != Hero.St.DEAD:
		var reach := 3.2 if kind != "food" else 1.2
		if G.has_perk("magnet"):
			reach *= 2.0
		if magnet or d.length() < reach:
			if kind == "food" and G.hp >= G.max_hp:
				magnet = false
			else:
				magnet = true
		if magnet:
			use_gravity = false
			pp = p
			var sp := minf(0.55, 0.08 + age * 0.004)
			p += d.normalized() * minf(d.length(), sp)
			if d.length() < 0.5:
				_collect(h)
			return
	phys()
	if on_ground and absf(v.x) < 0.002:
		v.x = 0.0
	if just_landed and land_height > 0.5 and (kind == "gold"):
		v.y = -minf(0.12, land_height * 0.03)
		skip_gravity = true

func can_interact() -> bool:
	return (kind == "item" or kind == "scroll" or price > 0) and age > 20 and not taken and not dead

func prompt() -> String:
	if price > 0:
		return "Buy  %d" % price
	if kind == "scroll":
		return "Read"
	return "Take"

func interact(h: Hero) -> void:
	if price > 0:
		if G.gold < price:
			world.toast(position + Vector2(0, -30), "Not enough brass", Color(1.0, 0.5, 0.4))
			Sfx.play("empty")
			return
		G.add_gold(-price)
		price = 0
		Sfx.play("buy")
		if kind != "item" and kind != "scroll":
			_collect(h)
			return
	match kind:
		"scroll":
			dead = true
			G.add_scroll(stat)
			world.fx.ring(position + Vector2(0, -8), 34.0, _c(), 14.0)
			world.fx.heal(h)
			world.toast(position + Vector2(0, -30), "+1 %s" % stat.capitalize(), _c())
			Sfx.play("scroll")
		"item":
			var def: Dictionary = Items.def(item["id"])
			var old = null
			if def["kind"] == "skill":
				var sl := 0 if G.skills[0] == null else (1 if G.skills[1] == null else 0)
				old = G.skills[sl]
				G.skills[sl] = item
			else:
				var sl := -1
				for i in 2:
					if G.weapons[i] != null and Items.def(G.weapons[i]["id"])["kind"] == def["kind"]:
						sl = i
				if sl < 0:
					sl = 0 if G.weapons[0] == null else (1 if G.weapons[1] == null else -1)
				if sl < 0:
					sl = 1 if def["kind"] != "melee" else 0
				old = G.weapons[sl]
				G.weapons[sl] = item
				if h.combat:
					h.combat.cancel()
			dead = true
			G.inventory_changed.emit()
			world.item_taken.emit(item)
			world.fx.pickup(p + Vector2(0, -0.3), _c())
			Sfx.play("equip")
			if old != null:
				var pk := world.drop_item(p + Vector2(0, -0.3), old)
				pk.v = Vector2(-h.facing * 0.08, -0.18)

func _collect(h: Hero) -> void:
	dead = true
	match kind:
		"gold":
			G.add_gold(value)
			world.fx.pickup(p + Vector2(0, -0.3), Color(1.0, 0.85, 0.3))
			Sfx.play("coin", -6.0, G.rng.randf_range(0.95, 1.15))
		"mote":
			G.add_motes(value)
			world.fx.pickup(p + Vector2(0, -0.3), Color(0.5, 0.9, 1.0))
			Sfx.play("mote", -3.0, G.rng.randf_range(0.95, 1.1))
		"food":
			G.heal(G.max_hp * 0.15 * value)
			world.fx.heal(h)
			Sfx.play("heal")
		"key":
			G.keys += 1
			G.currency_changed.emit()
			world.fx.pickup(p, Color(1.0, 0.9, 0.6))
			Sfx.play("key")

# ------------------------------------------------------------------ visuals
var _glow: Node2D

func _ready() -> void:
	_glow = Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_glow.material = m
	add_child(_glow)
	_glow.draw.connect(_draw_glow)

func _process(_d: float) -> void:
	queue_redraw()
	_glow.queue_redraw()

func _c() -> Color:
	match kind:
		"gold": return Color(1.0, 0.82, 0.3)
		"mote": return Color(0.45, 0.95, 1.0)
		"food": return Color(0.5, 1.0, 0.5)
		"key": return Color(1.0, 0.9, 0.5)
		"scroll": return {"fury": Color(1.0, 0.4, 0.35), "finesse": Color(0.7, 0.5, 1.0), "fortitude": Color(0.4, 1.0, 0.6)}.get(stat, Color(1, 1, 0.8))
		"item": return (Items.def(item["id"])["tint"] as Color) if item != null else Color.WHITE
	return Color.WHITE

func _draw() -> void:
	var out := Color("0a0b16")
	var t := age * 0.08
	var y := -5.0 + (sin(t * 1.3 + position.x) * 1.5 if kind in ["item", "scroll", "key", "food"] else 0.0)
	var cl := _c()
	match kind:
		"gold":
			var big := value >= 20
			var w := absf(cos(t * 2.0 + position.x * 0.3)) * (3.0 if big else 2.2) + 0.8
			var hgt := 3.0 if big else 2.2
			draw_rect(Rect2(-w - 1.0, -hgt - 3.0, w * 2.0 + 2.0, hgt * 2.0 + 2.0), out)
			draw_rect(Rect2(-w, -hgt - 2.0, w * 2.0, hgt * 2.0), cl)
			draw_rect(Rect2(-w, -hgt - 2.0, maxf(1.0, w * 0.6), hgt * 2.0), Color(1.0, 0.95, 0.7))
		"mote":
			var r := 2.0 + sin(t * 3.0) * 0.5
			draw_circle(Vector2(0, -4), r + 1.0, out)
			draw_circle(Vector2(0, -4), r, cl)
			draw_rect(Rect2(-0.6, -4.8, 1.2, 1.2), Color.WHITE)
		"food":
			draw_circle(Vector2(0, y), 4.6, out)
			draw_circle(Vector2(0, y), 3.6, Color(0.75, 0.25, 0.25))
			draw_circle(Vector2(-1, y - 1), 1.2, Color(1.0, 0.6, 0.55))
			draw_line(Vector2(0.5, y - 3.5), Vector2(2.0, y - 6.0), Color(0.3, 0.7, 0.3), 1.2)
		"key":
			draw_circle(Vector2(-3, y), 3.4, out)
			draw_line(Vector2(-1, y), Vector2(6, y), out, 3.0)
			draw_circle(Vector2(-3, y), 2.4, cl)
			draw_circle(Vector2(-3, y), 1.0, out)
			draw_line(Vector2(-1, y), Vector2(5, y), cl, 1.2)
			draw_line(Vector2(4, y), Vector2(4, y + 2), cl, 1.2)
		"scroll":
			draw_rect(Rect2(-5, y - 4, 10, 8), out)
			draw_rect(Rect2(-4, y - 3, 8, 6), Color(0.92, 0.86, 0.7))
			draw_rect(Rect2(-4, y - 3, 8, 1.5), cl)
			draw_rect(Rect2(-4, y + 1.5, 8, 1.5), cl)
			draw_rect(Rect2(-1, y - 1, 2, 2), cl)
		"item":
			var def: Dictionary = Items.def(item["id"]) if item != null else {}
			var k: String = def.get("kind", "melee")
			draw_set_transform(Vector2(0, y - 2.0), -0.6 + sin(t) * 0.1, Vector2.ONE)
			if k == "melee":
				draw_line(Vector2(-7, 0), Vector2(8, 0), out, 4.0)
				draw_line(Vector2(-7, 0), Vector2(-3, 0), Color(0.45, 0.3, 0.2), 2.0)
				draw_line(Vector2(-3, -2.5), Vector2(-3, 2.5), Color(0.8, 0.6, 0.3), 1.4)
				draw_line(Vector2(-2, 0), Vector2(7.5, 0), cl, 2.0)
				draw_line(Vector2(-2, -0.6), Vector2(6.5, -0.6), Color.WHITE, 1.0)
			elif k == "bow":
				draw_arc(Vector2(-2, 0), 6.5, -1.2, 1.2, 8, out, 3.4)
				draw_arc(Vector2(-2, 0), 6.5, -1.2, 1.2, 8, Color(0.55, 0.4, 0.3), 1.6)
				draw_line(Vector2(0.4, -6.0), Vector2(0.4, 6.0), cl, 1.0)
			elif k == "shield":
				draw_circle(Vector2.ZERO, 6.0, out)
				draw_circle(Vector2.ZERO, 5.0, cl.darkened(0.3))
				draw_circle(Vector2.ZERO, 2.0, cl)
			else:
				draw_circle(Vector2.ZERO, 5.5, out)
				draw_circle(Vector2.ZERO, 4.5, cl.darkened(0.25))
				draw_rect(Rect2(-1.5, -1.5, 3, 3), cl.lightened(0.4))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_glow() -> void:
	var cl := _c()
	var t := age * 0.08
	var r := 5.0 if kind in ["gold", "mote"] else 11.0
	var pulse := 0.8 + 0.2 * sin(t * 2.0)
	_glow.draw_circle(Vector2(0, -4), r * pulse, Color(cl.r, cl.g, cl.b, 0.10))
	_glow.draw_circle(Vector2(0, -4), r * 0.55 * pulse, Color(cl.r, cl.g, cl.b, 0.14))
	if kind in ["item", "scroll"]:
		for i in 3:
			var a := t * 0.9 + i * TAU / 3.0
			_glow.draw_rect(Rect2(Vector2(cos(a) * 8.0 - 0.5, -6.0 + sin(a * 1.7) * 6.0 - 0.5), Vector2(1.2, 1.2)), Color(cl.r, cl.g, cl.b, 0.6))
