extends RefCounted
## Biome structure scripts (port of the level kit's recipes.js, verbatim).
##
## A recipe is  func(s: Struct, o: Dictionary) -> void : it builds a fixed spine on `s`
## (entrance -> cross -> exits, with gates), then drops rooms between named nodes.
## Elite room and teleporters come last.
##
## Adding a recipe (three ways, pick one):
##   1. per call (thread-safe, no globals):   LevelGen.build({"recipe": "mine", "recipes": {"mine": my_callable}, ...})
##   2. per call, directly:                   LevelGen.build({"recipe": my_callable, ...})
##   3. once at startup, before any generator thread runs:   Recipes.register("mine", my_callable)
##
## Writing one:
##   static func my_biome(s, o: Dictionary) -> void:
##       var start = s.node("Entrance", {"id": "start"})
##       var x = start.chain(s.cross("cross"))
##       x.chain(s.exit("next-a", {"id": "exitA"}))
##       s.add_rooms("Combat", 8, "start", ["exitA"], 1)
##       s.branch_or_add_between(s.node("Treasure"), "start", ["exitA"], 2)
##       s.add_elite_room(0.5)
##       s.add_teleports(2)
## Keep the spine sacred: put content BETWEEN named nodes, never instead of them.
## Every random decision must go through s.rng.
## Create one node per statement (no `a.chain(s.node(..)).chain(s.node(..))`): GDScript evaluates the
## arguments of a chained call before its base, which would swap the uids of the two rooms.

const BUILTIN_NAMES: Array = ["start", "standard", "boss", "transition"]

static var _registered: Dictionary = {}


## Register an extra recipe globally. Call from the main thread during startup only.
static func register(name: String, fn: Callable) -> void:
	_registered[name] = fn


static func names() -> Array:
	var out: Array = BUILTIN_NAMES.duplicate()
	for k: Variant in _registered:
		if not out.has(k):
			out.append(k)
	return out


## Resolve a recipe: a Callable is returned as is; a name is looked up in `extra`
## (the per-call "recipes" option), then the registered ones, then the built-ins.
static func resolve(recipe: Variant, extra: Dictionary = {}) -> Callable:
	if recipe is Callable:
		return recipe
	var name: String = String(recipe)
	if extra.has(name):
		return extra[name]
	if _registered.has(name):
		return _registered[name]
	match name:
		"start":
			return start
		"standard":
			return standard
		"boss":
			return boss
		"transition":
			return transition
	return Callable()


# JS `o.key || fallback`
static func _or(o: Dictionary, key: String, fallback: Variant) -> Variant:
	var v: Variant = o.get(key)
	if v == null:
		return fallback
	if (v is String or v is StringName) and String(v).is_empty():
		return fallback
	if v is bool and v == false:
		return fallback
	if (v is int or v is float) and v == 0:
		return fallback
	return v


## First biome: entrance -> cross -> 2 exits (one behind an ability gate), ~6.6 combat rooms, a shop, chests.
## o: combat (5), extraCombatChance (0.5), elite (0.05), exitA ("next-a"), exitB ("next-b"), lockB ("ability-1")
static func start(s: Variant, o: Dictionary = {}) -> void:
	var p: Dictionary = {"combat": 5, "extraCombatChance": 0.5, "elite": 0.05}
	p.merge(o, true)
	var st: Variant = s.node("Entrance", {"id": "start"})
	var x: Variant = st.chain(s.cross("cross"))
	x.chain(s.exit(_or(o, "exitA", "next-a"), {"id": "exitA"}))
	# one statement per node: GDScript evaluates the arguments of a chained call before its base,
	# and node creation order decides the room uids
	var gate: Variant = x.chain(s.node("AbilityGate", {"id": "gateB", "lock": _or(o, "lockB", "ability-1")}))
	gate.chain(s.exit(_or(o, "exitB", "next-b"), {"id": "exitB"}))
	var extra: int = 1 if s.rng.chance(float(p["extraCombatChance"])) else 0
	s.add_rooms("Combat", int(p["combat"]) + extra, "start", ["exitA", "gateB"], 1)
	s.branch_or_add_between(s.node("Treasure"), "start", ["exitA", "gateB"], 2)                  # multi-chest variant 5%
	s.branch_or_add_between(s.node("Shop"), "start", ["exitA", "gateB"], 1)
	if s.rng.chance(0.7):
		s.branch_or_add_between(s.node("PaidTreasure"), "start", ["exitA", "gateB"], 1)          # 70%
	if s.rng.chance(0.2):
		s.branch_or_add_between(s.node("PaidTreasure"), "start", ["exitA", "gateB"], 1)          # 20%
	if s.rng.chance(0.05):
		s.branch_or_add_between(s.node("Treasure"), "start", ["exitA", "gateB"], 1)              # 5%
	if s.rng.chance(0.01):
		s.branch_or_add_between(s.node("CursedTreasure"), "start", ["exitA", "gateB"], 1)        # 1%
	s.add_elite_room(float(p["elite"]))
	s.add_teleports(2)


## A standard mid biome: ~9 combat on the path, ~3 on branches, 2 shops, a chest, traps, a key gate on one exit,
## a hidden-door pocket and a cursed chest at low odds.
## o: combat (10), traps ([0, 3]), shops (2), cursed (0.1), elite (0.5), hidden (1), exitA, exitB
static func standard(s: Variant, o: Dictionary = {}) -> void:
	var p: Dictionary = {"combat": 10, "traps": [0, 3], "shops": 2, "cursed": 0.1, "elite": 0.5, "hidden": 1}
	p.merge(o, true)
	var st: Variant = s.node("Entrance", {"id": "start"})
	var x: Variant = st.chain(s.cross("cross"))
	x.chain(s.exit(_or(o, "exitA", "next-a"), {"id": "exitA"}))
	var gate: Variant = x.chain(s.node("KeyGate", {"id": "gate", "lock": "key"}))
	gate.chain(s.exit(_or(o, "exitB", "next-b"), {"id": "exitB"}))
	s.add_rooms("Combat", int(p["combat"]), "start", ["exitA", "gate"], 1)
	var traps: Array = p["traps"]
	var n_traps: int = s.rng.range_incl(int(traps[0]), int(traps[1]))
	s.add_rooms("Trap", n_traps, "start", ["exitA", "gate"], 2)
	s.branch_between(s.node("Treasure", {"id": "key", "data": {"holds": "key"}}), "start", ["cross"], 1)
	for i: int in int(p["shops"]):
		s.branch_or_add_between(s.node("Shop"), "start", ["exitA", "gate"], 1)
	s.branch_or_add_between(s.node("Treasure"), "start", ["exitA", "gate"], 2)
	s.branch_or_add_between(s.node("Healing"), "start", ["exitA", "gate"], 3)
	if s.rng.chance(float(p["cursed"])):
		s.branch_or_add_between(s.node("CursedTreasure"), "start", ["exitA", "gate"], 2)
	for i: int in int(p["hidden"]):
		var d: Variant = s.branch_between(s.node("HiddenDoor", {"flags": ["Hidden"]}), "start", ["exitA", "gate"], 2)
		if d != null:
			# 0/1/2 rooms behind the door, weights 15/8/1
			var inner: int = int(s.rng.weighted([{"v": 0, "weight": 15}, {"v": 1, "weight": 8}, {"v": 2, "weight": 1}])["v"])
			var n: Variant = d
			for k: int in inner:
				n = n.chain(s.node("Combat", {"flags": ["Hidden"]}))
			n.chain(s.node("Treasure", {"flags": ["Hidden"]}))
	s.add_elite_room(float(p["elite"]))
	s.add_teleports(2)


## A boss level: entrance, arena, exit(s).   o: exit ("next"), secondExit (none)
static func boss(s: Variant, o: Dictionary = {}) -> void:
	s.no_teleport = true
	var st: Variant = s.node("Entrance", {"id": "start"})
	var b: Variant = st.chain(s.node("Boss", {"id": "boss", "constraint": "HorizontalOnly"}))
	b.chain(s.exit(_or(o, "exit", "next"), {"id": "exit"}))
	var second: Variant = _or(o, "secondExit", null)
	if second != null:
		b.chain(s.exit(second, {"id": "exit2"}))


## A rest stop between biomes: fixed 5-room path, no teleporters.   o: exit ("next")
static func transition(s: Variant, o: Dictionary = {}) -> void:
	s.no_teleport = true
	var n: Variant = s.node("Entrance", {"id": "start"})
	for t: String in ["Merchant", "Shop", "Healing"]:
		n = n.chain(s.node(t))
	n.chain(s.exit(_or(o, "exit", "next"), {"id": "exit"}))
