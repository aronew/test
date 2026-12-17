class_name Items
## Weapon and skill definitions. Strike rows follow the kit's tuple: charge, lock-after, power, crit multiplier,
## plus the hit box (reach / up / down in cells) and feel values (lunge, knock-back, hit-stop, shake, breach bonus).
## All names and designs are original; the numbers follow the kit's archetype table.

const DEFS := {
	# ------------------------------------------------------------ melee
	"saber": {"name": "Rusted Saber", "kind": "melee", "stats": ["fury"], "price": 1750, "tint": Color(0.80, 0.86, 0.95),
		"desc": "A dependable three-cut chain.", "crit": "finisher", "blade": {"len": 15.0, "w": 2.2, "shape": "saber"},
		"strikes": [
			{"c": 0.10, "l": 0.00, "pw": 25, "cm": 1.0, "reach": 1.9, "up": 0.5, "down": 0.2, "lunge": 0.10, "kb": 0.10, "stop": 3, "shake": 0.12, "arc": [-110.0, 50.0]},
			{"c": 0.10, "l": 0.00, "pw": 30, "cm": 1.0, "reach": 1.9, "up": 0.3, "down": 0.4, "lunge": 0.10, "kb": 0.10, "stop": 3, "shake": 0.12, "arc": [70.0, -80.0]},
			{"c": 0.24, "l": 0.25, "pw": 40, "cm": 1.5, "reach": 2.2, "up": 0.9, "down": 0.3, "lunge": 0.20, "kb": 0.30, "stop": 6, "shake": 0.25, "arc": [-150.0, 70.0]},
		]},
	"fangs": {"name": "Twin Fangs", "kind": "melee", "stats": ["finesse"], "price": 1750, "tint": Color(0.75, 0.95, 0.85),
		"desc": "Five quick stabs. Critical from behind.", "crit": "backstab", "blade": {"len": 9.0, "w": 1.8, "shape": "dagger", "dual": true},
		"strikes": [
			{"c": 0.07, "l": 0.00, "pw": 25, "cm": 1.56, "reach": 1.5, "up": 0.2, "down": 0.2, "lunge": 0.09, "kb": 0.05, "stop": 2, "shake": 0.08, "arc": [-40.0, 30.0]},
			{"c": 0.08, "l": 0.00, "pw": 28, "cm": 1.56, "reach": 1.5, "up": 0.2, "down": 0.2, "lunge": 0.09, "kb": 0.05, "stop": 2, "shake": 0.08, "arc": [40.0, -30.0]},
			{"c": 0.08, "l": 0.00, "pw": 28, "cm": 1.56, "reach": 1.5, "up": 0.2, "down": 0.2, "lunge": 0.09, "kb": 0.05, "stop": 2, "shake": 0.08, "arc": [-50.0, 20.0]},
			{"c": 0.10, "l": 0.00, "pw": 30, "cm": 1.56, "reach": 1.5, "up": 0.2, "down": 0.2, "lunge": 0.09, "kb": 0.05, "stop": 2, "shake": 0.08, "arc": [50.0, -20.0]},
			{"c": 0.20, "l": 0.22, "pw": 50, "cm": 1.56, "reach": 1.8, "up": 0.5, "down": 0.3, "lunge": 0.22, "kb": 0.25, "stop": 5, "shake": 0.2, "arc": [-120.0, 60.0]},
		]},
	"maul": {"name": "Gravebreaker", "kind": "melee", "stats": ["fury", "fortitude"], "price": 1750, "tint": Color(0.95, 0.80, 0.60),
		"desc": "Slow, crushing blows that stagger. Critical on stunned foes.", "crit": "stunned", "blade": {"len": 17.0, "w": 5.0, "shape": "maul"},
		"strikes": [
			{"c": 0.40, "l": 0.20, "pw": 104, "cm": 1.0, "reach": 2.3, "up": 1.0, "down": 0.3, "lunge": 0.12, "kb": 0.35, "stop": 7, "shake": 0.35, "br": 1.0, "arc": [-160.0, 60.0]},
			{"c": 0.50, "l": 0.25, "pw": 112, "cm": 1.5, "reach": 2.3, "up": 0.6, "down": 0.4, "lunge": 0.12, "kb": 0.35, "stop": 7, "shake": 0.35, "br": 1.0, "arc": [80.0, -100.0]},
			{"c": 0.50, "l": 0.40, "pw": 180, "cm": 2.0, "reach": 2.6, "up": 1.4, "down": 0.4, "lunge": 0.16, "kb": 0.55, "stop": 10, "shake": 0.6, "br": 2.0, "arc": [-190.0, 80.0], "quake": true},
		]},
	"pike": {"name": "Pilgrim's Pike", "kind": "melee", "stats": ["fortitude"], "price": 1750, "tint": Color(0.85, 0.85, 0.70),
		"desc": "Long thrusts. Critical when it strikes two or more.", "crit": "multi", "blade": {"len": 24.0, "w": 1.6, "shape": "pike"},
		"strikes": [
			{"c": 0.38, "l": 0.00, "pw": 70, "cm": 1.7, "reach": 3.3, "up": 0.0, "down": 0.0, "lunge": 0.16, "kb": 0.20, "stop": 4, "shake": 0.15, "thrust": true},
			{"c": 0.10, "l": 0.00, "pw": 75, "cm": 1.7, "reach": 3.3, "up": 0.0, "down": 0.0, "lunge": 0.10, "kb": 0.20, "stop": 4, "shake": 0.15, "thrust": true},
			{"c": 0.20, "l": 0.20, "pw": 80, "cm": 1.7, "reach": 3.5, "up": 0.3, "down": 0.0, "lunge": 0.20, "kb": 0.40, "stop": 6, "shake": 0.25, "thrust": true},
		]},
	"needle": {"name": "Duelist's Needle", "kind": "melee", "stats": ["finesse", "fury"], "price": 1750, "tint": Color(0.95, 0.75, 0.90),
		"desc": "Critical for a moment after a dodge.", "crit": "after_roll", "blade": {"len": 16.0, "w": 1.4, "shape": "needle"},
		"strikes": [
			{"c": 0.20, "l": 0.10, "pw": 37, "cm": 3.0, "reach": 2.4, "up": 0.0, "down": 0.0, "lunge": 0.25, "kb": 0.15, "stop": 4, "shake": 0.15, "thrust": true},
			{"c": 0.10, "l": 0.00, "pw": 32, "cm": 2.0, "reach": 2.1, "up": 0.3, "down": 0.2, "lunge": 0.10, "kb": 0.08, "stop": 3, "shake": 0.1, "arc": [-70.0, 40.0]},
			{"c": 0.10, "l": 0.00, "pw": 32, "cm": 2.0, "reach": 2.1, "up": 0.2, "down": 0.3, "lunge": 0.10, "kb": 0.08, "stop": 3, "shake": 0.1, "arc": [60.0, -50.0]},
			{"c": 0.10, "l": 0.18, "pw": 32, "cm": 2.0, "reach": 2.4, "up": 0.0, "down": 0.0, "lunge": 0.2, "kb": 0.2, "stop": 4, "shake": 0.15, "thrust": true},
		]},
	"cleaver": {"name": "Headsman's Cleaver", "kind": "melee", "stats": ["fury"], "price": 1750, "tint": Color(0.95, 0.65, 0.60),
		"desc": "One heavy chop. Critical on wounded foes.", "crit": "wounded", "blade": {"len": 14.0, "w": 4.5, "shape": "cleaver"},
		"strikes": [
			{"c": 0.20, "l": 0.30, "pw": 80, "cm": 2.0, "reach": 2.0, "up": 1.2, "down": 0.4, "lunge": 0.16, "kb": 0.4, "stop": 7, "shake": 0.35, "br": 0.5, "arc": [-170.0, 70.0]},
		]},
	# ------------------------------------------------------------ ranged
	"bow": {"name": "Hunter's Bow", "kind": "bow", "stats": ["finesse"], "price": 2000, "tint": Color(0.80, 0.95, 0.70),
		"desc": "Three arrows, the last one heavy. Critical at long range.", "crit": "far", "ammo": 6, "reload": 0.7,
		"shot": {"speed": 0.62, "grav": 0.0, "life": 55, "kind": "arrow"},
		"strikes": [
			{"c": 0.25, "l": 0.10, "pw": 35, "cm": 1.5, "kb": 0.08, "stop": 2, "shake": 0.06},
			{"c": 0.25, "l": 0.10, "pw": 40, "cm": 1.5, "kb": 0.08, "stop": 2, "shake": 0.06},
			{"c": 0.40, "l": 0.10, "pw": 60, "cm": 1.5, "kb": 0.2, "stop": 4, "shake": 0.12},
		]},
	"knives": {"name": "Flick Knives", "kind": "bow", "stats": ["finesse"], "price": 2000, "tint": Color(0.9, 0.9, 1.0),
		"desc": "Fast throws that open bleeding wounds.", "crit": "bleeding", "ammo": 8, "reload": 0.45,
		"shot": {"speed": 0.5, "grav": 0.0015, "life": 40, "kind": "knife", "bleed": 3.0},
		"strikes": [
			{"c": 0.12, "l": 0.08, "pw": 22, "cm": 1.5, "kb": 0.04, "stop": 2, "shake": 0.05},
		]},
	"arbalest": {"name": "Siege Arbalest", "kind": "bow", "stats": ["finesse", "fortitude"], "price": 2000, "tint": Color(1.0, 0.85, 0.6),
		"desc": "A single piercing bolt. Slow to load.", "crit": "far", "ammo": 2, "reload": 1.2,
		"shot": {"speed": 0.9, "grav": 0.0, "life": 50, "kind": "bolt", "pierce": 4},
		"strikes": [
			{"c": 0.57, "l": 0.50, "pw": 300, "cm": 2.0, "kb": 0.5, "stop": 8, "shake": 0.4},
		]},
	# ------------------------------------------------------------ shield
	"buckler": {"name": "Warden's Buckler", "kind": "shield", "stats": ["fortitude"], "price": 1500, "tint": Color(0.75, 0.85, 1.0),
		"desc": "Hold to block. Raise it just in time to parry.", "crit": "always",
		"strikes": [
			{"c": 0.0, "l": 0.15, "pw": 20, "cm": 2.0, "reach": 1.4, "up": 0.3, "down": 0.2, "kb": 0.45, "stop": 6, "shake": 0.3, "br": 3.0},
		]},
	# ------------------------------------------------------------ skills (cooldown based)
	"firepot": {"name": "Cinder Flask", "kind": "skill", "stats": ["fury"], "price": 1800, "tint": Color(1.0, 0.6, 0.3),
		"desc": "A thrown flask that bursts into flame.", "cd": 9.0, "pw": 60, "radius": 2.6, "burn": 5.0},
	"frost": {"name": "Rime Burst", "kind": "skill", "stats": ["finesse"], "price": 2000, "tint": Color(0.6, 0.9, 1.0),
		"desc": "Freezes everything around you for a moment.", "cd": 12.0, "pw": 25, "radius": 4.0, "freeze": 2.5},
	"blink": {"name": "Shade Step", "kind": "skill", "stats": ["finesse"], "price": 2000, "tint": Color(0.8, 0.6, 1.0),
		"desc": "Dash through foes, cutting each one.", "cd": 6.0, "pw": 70, "dist": 6.0},
	"thorns": {"name": "Bramble Seed", "kind": "skill", "stats": ["fortitude"], "price": 1500, "tint": Color(0.6, 1.0, 0.5),
		"desc": "Grows a snare that bleeds whatever walks in.", "cd": 10.0, "pw": 18, "radius": 2.2, "life": 6.0},
}

const AFFIXES := {
	"keen": {"name": "Keen", "text": "+20% damage", "dmg": 0.2, "cost": 0.3},
	"searing": {"name": "Searing", "text": "Hits set foes alight", "burn": 3.0, "cost": 0.4},
	"barbed": {"name": "Barbed", "text": "Hits cause bleeding", "bleed": 2.0, "cost": 0.4},
	"hunter": {"name": "Hunter's", "text": "+40% damage to burning or bleeding foes", "vs_dot": 0.4, "cost": 0.4},
	"vampiric": {"name": "Leeching", "text": "Kills restore 2% health", "leech": 0.02, "cost": 0.6},
	"brutal": {"name": "Brutal", "text": "+35% critical damage", "crit": 0.35, "cost": 0.4},
	"swift": {"name": "Swift", "text": "Kills speed you up", "haste": 1.0, "cost": 0.3},
	"breaker": {"name": "Sundering", "text": "+100% stagger", "breach": 1.0, "cost": 0.3},
	"gilded": {"name": "Gilded", "text": "Foes drop 30% more gold", "gold": 0.3, "cost": 0.2},
}

static func def(id: String) -> Dictionary:
	return DEFS[id]

static func make(id: String, level: int = 1, affixes: Array = [], quality: int = 0) -> Dictionary:
	var d: Dictionary = DEFS[id]
	return {"id": id, "level": level, "affixes": affixes, "quality": quality, "kind": d["kind"], "stats": d["stats"],
		"ammo": int(d.get("ammo", 0)), "cd": 0}

static func name_of(item: Dictionary) -> String:
	var d: Dictionary = DEFS[item["id"]]
	var n: String = d["name"]
	for a in item.get("affixes", []):
		n = "%s %s" % [AFFIXES[a]["name"], n]
		break
	var q := int(item.get("quality", 0))
	if q > 0:
		n += " " + "+".repeat(q)
	return n

## The kit's item damage bonus: 0.25 x stat-bonus count + 0.75 x (adjusted level - 1) / 18.
static func level_bonus(item: Dictionary) -> float:
	var adj := int(item.get("level", 1)) + 2 * int(item.get("quality", 0))
	var cnt := int(floor(adj / 3.0)) + int(floor((adj - 1) / 3.0))
	var b := 0.25 * cnt + 0.75 * (adj - 1) / 18.0
	for a in item.get("affixes", []):
		b += float(AFFIXES[a].get("dmg", 0.0))
	return b

static func affix_sum(item: Dictionary, key: String) -> float:
	var s := 0.0
	for a in item.get("affixes", []):
		s += float(AFFIXES[a].get(key, 0.0))
	return s

static func price(item: Dictionary) -> int:
	var d: Dictionary = DEFS[item["id"]]
	var impact := 0.0
	for a in item.get("affixes", []):
		impact += float(AFFIXES[a]["cost"])
	return G.prettify(float(d["price"]) * (1.0 + impact) + 100.0 * (int(item["level"]) - 1))

static func ids_of(kinds: Array) -> Array:
	var out := []
	for id in DEFS:
		if kinds.has(DEFS[id]["kind"]):
			out.append(id)
	return out

static func random_item(rng: RandomNumberGenerator, kinds: Array, level: int, bonus_quality: float = 0.0) -> Dictionary:
	var ids := ids_of(kinds)
	var id: String = ids[rng.randi() % ids.size()]
	var affixes := []
	var keys := AFFIXES.keys()
	var n := 0
	if rng.randf() < 0.55:
		n = 1
	if rng.randf() < 0.15:
		n = 2
	if DEFS[id]["kind"] == "skill" or DEFS[id]["kind"] == "shield":
		n = mini(n, 1)
	while affixes.size() < n:
		var a: String = keys[rng.randi() % keys.size()]
		if not affixes.has(a):
			affixes.append(a)
	var q := 0
	if rng.randf() < 0.12 + bonus_quality:
		q = 1
	if rng.randf() < 0.03 + bonus_quality * 0.5:
		q = 2
	return make(id, level, affixes, q)

## Rough sustained damage per second (weapons) or per cast (skills) with the hero's current stats, for item cards.
static func rating(item: Dictionary) -> float:
	var d: Dictionary = DEFS[item["id"]]
	var mul := (1.0 + level_bonus(item)) * G.hero_damage_mul(G.stat_tier_of(item))
	if d["kind"] == "skill":
		return float(d["pw"]) * mul
	var pw := 0.0
	var time := 0.0
	for s: Dictionary in d["strikes"]:
		pw += float(s["pw"])
		time += float(s["c"]) + float(s["l"]) + 0.12
	return pw / maxf(0.2, time) * mul

static func kind_label(item: Dictionary) -> String:
	match String(DEFS[item["id"]]["kind"]):
		"melee": return "Melee weapon"
		"bow": return "Ranged weapon"
		"shield": return "Shield"
		"skill": return "Skill"
	return ""

## The slot an item would take: {"skill": bool, "slot": int}
static func slot_for(item: Dictionary) -> Dictionary:
	var d: Dictionary = DEFS[item["id"]]
	if d["kind"] == "skill":
		return {"skill": true, "slot": 0 if G.skills[0] == null else (1 if G.skills[1] == null else 0)}
	var sl := -1
	for i in 2:
		if G.weapons[i] != null and DEFS[G.weapons[i]["id"]]["kind"] == d["kind"]:
			sl = i
	if sl < 0:
		sl = 0 if G.weapons[0] == null else (1 if G.weapons[1] == null else -1)
	if sl < 0:
		sl = 1 if d["kind"] != "melee" else 0
	return {"skill": false, "slot": sl}
