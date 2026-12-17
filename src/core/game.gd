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
var curse := 0                # kills left before the curse lifts; any hit is fatal while cursed
# ---- kept between runs (user://gloamfall.save)
var bank := 0                 # motes banked at altars
var unlocks: Array = []
var best_depth := 0
var wins := 0
var runs := 0
var max_difficulty := 0       # highest gloam level unlocked (each win at the top level opens the next, up to 5)
var settings := {"master": 0.8, "music": 0.7, "sfx": 0.9, "shake": 1.0, "fullscreen": false, "numbers": true}
# ---- this run's tally, for the end screens
var gold_earned := 0
var motes_banked := 0
var areas_cleared := 0
var damage_taken := 0.0

const SAVE_PATH := "user://gloamfall.save"
const UNLOCKS := {
	"phial3": {"name": "Third Phial", "text": "Carry one more healing phial.", "cost": 25},
	"rune": {"name": "Sunder Rune", "text": "Breaks the rune seals that bar side vaults.", "cost": 35},
	"purse": {"name": "Deep Purse", "text": "Begin each run with 400 brass.", "cost": 20},
	"arsenal": {"name": "Wanderer's Arsenal", "text": "Begin with a random melee weapon instead of the saber.", "cost": 30},
	"quiver": {"name": "Second Wind", "text": "Begin each run with a random skill.", "cost": 30},
	"phial4": {"name": "Fourth Phial", "text": "Carry yet another healing phial.", "cost": 60, "needs": "phial3"},
	"vigor": {"name": "Old Vigor", "text": "+15% maximum health.", "cost": 45},
	"keeper": {"name": "Brass Keeper", "text": "Keep a fifth of your brass when you fall.", "cost": 40},
}

func has_unlock(id: String) -> bool:
	return unlocks.has(id)

func can_buy(id: String) -> bool:
	var u: Dictionary = UNLOCKS[id]
	return not has_unlock(id) and bank >= int(u["cost"]) and (not u.has("needs") or has_unlock(String(u["needs"])))

## Buys a permanent unlock with banked motes and applies what can take effect at once.
func buy_unlock(id: String) -> bool:
	if not can_buy(id):
		return false
	bank -= int(UNLOCKS[id]["cost"])
	unlocks.append(id)
	var was := phials_max
	phials_max = 2 + (1 if has_unlock("phial3") else 0) + (1 if has_unlock("phial4") else 0)
	phials += phials_max - was
	recalc()
	inventory_changed.emit()
	currency_changed.emit()
	save_game()
	return true

## Moves the motes carried into the bank that survives death.
func bank_motes() -> int:
	var n := motes
	bank += n
	motes_banked += n
	motes = 0
	currency_changed.emit()
	save_game()
	return n

func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"bank": bank, "unlocks": unlocks, "best_depth": best_depth, "wins": wins, "runs": runs, "difficulty": difficulty, "max_difficulty": max_difficulty, "settings": settings, "kept_gold": kept_gold}))

func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if d is Dictionary:
		bank = int(d.get("bank", 0))
		unlocks = d.get("unlocks", [])
		best_depth = int(d.get("best_depth", 0))
		wins = int(d.get("wins", 0))
		runs = int(d.get("runs", 0))
		max_difficulty = clampi(int(d.get("max_difficulty", 0)), 0, 5)
		difficulty = clampi(int(d.get("difficulty", 0)), 0, max_difficulty)
		kept_gold = int(d.get("kept_gold", 0))
		for k in (d.get("settings", {}) as Dictionary):
			settings[k] = d["settings"][k]

var kept_gold := 0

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
	curse = 0
	gold_earned = 0
	motes_banked = 0
	areas_cleared = 0
	damage_taken = 0.0
	gold = kept_gold + (400 if has_unlock("purse") else 0)
	kept_gold = 0
	phials_max = 2 + (1 if has_unlock("phial3") else 0) + (1 if has_unlock("phial4") else 0)
	phials = phials_max
	var melee := "saber"
	if has_unlock("arsenal"):
		var ids: Array = Items.ids_of(["melee"])
		melee = String(ids[rng.randi_range(0, ids.size() - 1)])
	weapons = [Items.make(melee, 1), Items.make("bow", 1)]
	skills = [null, null]
	if has_unlock("quiver"):
		var sk: Array = Items.ids_of(["skill"])
		skills[0] = Items.make(String(sk[rng.randi_range(0, sk.size() - 1)]), 1)
	runs += 1
	recalc()
	max_hp = 0.0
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
	if has_unlock("vigor"):
		max_hp = round(max_hp * 1.15)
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
	if curse > 0:
		amount = hp + 1.0
	var dmg := minf(amount, hp) if hp > 0.0 else 0.0
	hp -= amount
	damage_taken += dmg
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
	if n > 0:
		gold_earned += n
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
