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
	var auto := kind == "gold" or kind == "mote" or kind == "food" or kind == "key"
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
	return (kind == "item" or kind == "scroll") and age > 20 and not taken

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
