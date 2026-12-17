extends Node
## Run state and rules (autoload "G"): hero stats, scaling curves from the kit, inventory, currencies.

signal hp_changed
signal inventory_changed
signal currency_changed
signal hero_died

const STATS := ["fury", "finesse", "fortitude"]
const STAT_FIRST := {"fury": 0.65, "finesse": 0.5, "fortitude": 0.7}
const STAT_ZERO_TIER := {"fury": 35.0, "finesse": 25.0, "fortitude": 60.0}

var rng := RandomNumberGenerator.new()
var hp := 100.0
var max_hp := 100.0
var rally := 0.0              # health that can still be won back by landing hits
var rally_wait := 0           # ticks before the rally pool starts to drain
var last_hit_tick := -9999
var tiers := {"fury": 1, "finesse": 1, "fortitude": 1}
var gold := 0
var motes := 0
var keys := 0
var weapons: Array = [null, null]     # item dictionaries
var skills: Array = [null, null]
var phials := 2
var phials_max := 2
var perks: Array = []
var kills := 0
var streak := 0.0             # quick-kill streak for the speed bonus
var streak_t := 0
var difficulty := 0
var depth := 0
var loot_level := 1
var run_ticks := 0
var godmode := false

func _ready() -> void:
	rng.randomize()

func new_run(seed_value: int = 0) -> void:
	if seed_value != 0:
		rng.seed = seed_value
	tiers = {"fury": 1, "finesse": 1, "fortitude": 1}
	gold = 0
	motes = 0
	keys = 0
	kills = 0
	streak = 0.0
	depth = 0
	loot_level = 1
	run_ticks = 0
	perks = []
	phials_max = 2
	phials = phials_max
	weapons = [Items.make("saber", 1), Items.make("bow", 1)]
	skills = [null, null]
	recalc()
	hp = max_hp
	rally = 0.0
	hp_changed.emit()
	inventory_changed.emit()
	currency_changed.emit()

# ---------------------------------------------------------------- scaling (kit curves)
static func hero_damage_mul(tier: int) -> float:
	return pow(1.15, tier - 1)

static func enemy_damage_mul(tier: int) -> float:
	return pow(1.09, tier - 1) * (1.0 + 0.55 * (tier - 1))

static func enemy_life_mul(tier: int) -> float:
	return pow(1.08, tier - 1) * (1.0 + 0.12 * (tier - 1))

func life_mul(stat: String) -> float:
	var n: int = int(tiers[stat]) - 1
	var m := 1.0
	for k in n:
		m += STAT_FIRST[stat] * maxf(0.0, 1.0 - float(k) / (STAT_ZERO_TIER[stat] - 1.0))
	return m

func recalc() -> void:
	var old := max_hp
	max_hp = round(100.0 * life_mul("fury") * life_mul("finesse") * life_mul("fortitude"))
	if has_perk("stout"):
		max_hp = round(max_hp * 1.25)
	if max_hp > old:
		hp += max_hp - old
	hp = minf(hp, max_hp)
	hp_changed.emit()

func has_perk(id: String) -> bool:
	return perks.has(id)

func add_scroll(stat: String) -> void:
	tiers[stat] = int(tiers[stat]) + 1
	recalc()
	inventory_changed.emit()

func stat_tier_of(item: Dictionary) -> int:
	var t := 1
	for s in item.get("stats", []):
		t = maxi(t, int(tiers[s]))
	return t

# ---------------------------------------------------------------- health
func heal(amount: float) -> void:
	hp = minf(max_hp, hp + amount)
	rally = minf(rally, max_hp - hp)
	hp_changed.emit()

## Returns the damage actually taken.
func damage_hero(amount: float, tick: int) -> float:
	if godmode:
		return 0.0
	var dmg := minf(amount, hp) if hp > 0.0 else 0.0
	hp -= amount
	if hp <= 0.0:
		hp = 0.0
		rally = 0.0
	else:
		rally = minf(max_hp - hp, rally + amount * 0.8)
		rally_wait = K.ticks(0.3)
	last_hit_tick = tick
	streak = 0.0
	hp_changed.emit()
	if hp <= 0.0:
		hero_died.emit()
	return dmg

## A landed hit wins back part of the rally pool.
func rally_heal(dealt: float) -> void:
	if rally <= 0.0 or hp <= 0.0:
		return
	var h := minf(minf(dealt * 0.12, 0.2 * max_hp), rally)
	hp += h
	rally -= h
	hp_changed.emit()

func tick_run() -> void:
	run_ticks += 1
	if rally > 0.0:
		if rally_wait > 0:
			rally_wait -= 1
		else:
			rally = maxf(0.0, rally - max_hp * 0.08 * K.DT)
			if int(run_ticks) % 6 == 0:
				hp_changed.emit()
	if streak_t > 0:
		streak_t -= 1
		if streak_t == 0:
			streak = 0.0

func on_kill() -> void:
	kills += 1
	streak += 1.0
	streak_t = K.ticks(6.0)

func speed_bonus() -> float:
	var k := 0.0
	if streak >= 9.0:
		k = 1.0
	elif streak >= 4.5:
		k = 0.5
	return 1.0 + 0.4 * k * 0.5

func add_gold(n: int) -> void:
	gold += n
	currency_changed.emit()

func add_motes(n: int) -> void:
	motes += n
	currency_changed.emit()

static func prettify(x: float) -> int:
	if x < 10.0:
		return int(ceil(x))
	if x < 500.0:
		return int(round(x / 10.0)) * 10
	if x < 5000.0:
		return int(round(x / 50.0)) * 50
	return int(round(x / 100.0)) * 100
