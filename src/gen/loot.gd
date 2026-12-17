extends RefCounted
## Per-level economy (port of the level kit's loot.js): the gold split, currency per kill, item drops and
## item levels, and sample shop prices for one level.
##
##   const Loot = preload("res://src/gen/loot.gd")
##   var eco := Loot.economy(Loot.inputs_from_level(level, {"minGold": 3000, "lootLevel": 3}), Rng.new(seed))

const Rng = preload("res://src/gen/rng.gd")

const C := {
	"minGoldOnMobs": 20, "eliteGold": 500, "nugget": 350, "mobCurrencyRatio": 0.25, "eliteCurrency": 7,
	"chestCurrencyChance": 0.15, "chestCurrency": 5, "mimicChance": 0.04,
	"itemsOnMobs": [{"n": 0, "weight": 200}, {"n": 1, "weight": 15}, {"n": 2, "weight": 3}],
	"healExtraChance": 0.05, "legendaryEliteDrop": 0.06,
	"bonus": {"mob": 0, "elite": 2, "boss": 1, "chest": 1, "cursedChest": 3, "shop": 2, "timedDoor": 2, "altar": 1},
	"moneyScale": 100, "shopItemsPerPage": 3, "paidChestDiscount": 0.66,
}
const SHOP_BASE: Array = [["melee", 1750], ["ranged", 2000], ["shield", 1500], ["skill", 2000], ["trinket", 5000]]
const AFFIX_COST: Array = [0.0, 0.3, 0.6]
## currency drop passes by difficulty step 0..5
const CURRENCY_PASSES: Array = [1, 1, 2, 2, 3, 3]


## Round a price the way the measured game does: below 10 up, below 500 to 10, below 5000 to 50, else to 100.
static func prettify(x: float) -> int:
	if x < 10.0:
		return int(ceil(x))
	if x < 500.0:
		return Rng.js_round(x / 10.0) * 10
	if x < 5000.0:
		return Rng.js_round(x / 50.0) * 50
	return Rng.js_round(x / 100.0) * 100


static func price(base: float, affix_cost: float, item_level: float) -> int:
	return prettify(float(Rng.js_round(base * (1.0 + affix_cost) + 100.0 * (item_level - 1.0))))


static func _num(v: Variant, fallback: float) -> float:
	if v == null:
		return fallback
	var f: float = float(v)
	return fallback if f == 0.0 else f     # JS `v || fallback`


static func _whole(x: float) -> Variant:
	return int(x) if x == floor(x) else x


## o: minGold (required), lootLevel (required), mobs (0), elites (0), chests (1), currencyPasses (1), currencyBonus (0)
## Returns { gold:{elites, perMob, mobs, piles, inPiles, total}, currency:{mobs, elites, chests},
##           items:[{src, level} | {src, count}], prices:[{kind, itemLevel, affixCost, price, paidChestToll}] }
static func economy(o: Dictionary, rng: Rng) -> Dictionary:
	var gold: Dictionary = {}
	var currency: Dictionary = {}
	var items: Array = []
	var prices: Array = []
	var budget: int = int(ceil(float(o["minGold"])))
	var elites: int = int(_num(o.get("elites"), 0.0))
	var mobs: int = int(_num(o.get("mobs"), 0.0))
	var loot_level: float = float(o["lootLevel"])
	var bonus: Dictionary = C["bonus"]
	var gold_elites: int = 0
	for i: int in elites:
		var g: int = Rng.js_round(float(C["eliteGold"]) * (0.9 + 0.2 * rng.next_float()))
		gold_elites += g
		budget -= g
	var per_mob: int = maxi(int(C["minGoldOnMobs"]), Rng.js_round(float(budget) * (0.5 + 0.1 * rng.next_float()) / float(maxi(1, mobs + elites))))
	var mg: int = 0
	for i: int in mobs:
		mg += Rng.js_round(float(per_mob) * (0.95 + 0.1 * rng.next_float()))
	budget -= mg
	var nug: float = float(C["nugget"]) * (0.9 + 0.2 * rng.next_float())
	var piles: int = maxi(1, Rng.js_round(float(budget) / nug))
	gold["elites"] = gold_elites
	gold["perMob"] = per_mob
	gold["mobs"] = mg
	gold["piles"] = piles
	gold["inPiles"] = maxi(0, budget)
	gold["total"] = gold_elites + mg + maxi(0, budget)
	var cur: int = 0
	var passes: int = int(_num(o.get("currencyPasses"), 1.0))
	var cur_bonus: float = _num(o.get("currencyBonus"), 0.0)
	for p: int in passes:
		var sgn: float = 1.0 if rng.chance(0.5) else -1.0
		cur += Rng.js_round(float(mobs) * (1.0 + sgn * 0.2 * rng.next_float()) * (1.0 + cur_bonus) * float(C["mobCurrencyRatio"]))
	currency["mobs"] = cur
	currency["elites"] = elites * int(C["eliteCurrency"])
	var cur_chests: int = 0
	var chests: int = int(_num(o.get("chests"), 1.0))
	for i: int in chests:
		if rng.chance(float(C["mimicChance"])):
			items.append({"src": "mimic chest", "level": _whole(loot_level + float(bonus["chest"]))})
			cur_chests += 8
			continue
		items.append({"src": "chest", "level": _whole(loot_level + float(bonus["chest"]))})
		if rng.chance(float(C["chestCurrencyChance"])):
			cur_chests += int(C["chestCurrency"])
	currency["chests"] = cur_chests
	var k: int = int(rng.weighted(C["itemsOnMobs"])["n"])
	for i: int in k:
		items.append({"src": "enemy", "level": _whole(loot_level + float(bonus["mob"]))})
	for i: int in elites:
		items.append({"src": "elite", "level": _whole(loot_level + float(bonus["elite"]))})
		if rng.chance(float(C["legendaryEliteDrop"])):
			items.append({"src": "elite legendary", "level": _whole(loot_level + float(bonus["altar"]))})
	items.append({"src": "healing on an enemy", "count": 2 if rng.chance(float(C["healExtraChance"])) else 1})
	for kb: Array in SHOP_BASE:
		var lvl: float = loot_level + float(bonus["shop"])
		var aff: float = AFFIX_COST[rng.next_int(3)]
		var pr: int = price(float(kb[1]), aff, lvl)
		prices.append({"kind": kb[0], "itemLevel": _whole(lvl), "affixCost": _whole(aff), "price": pr,
			"paidChestToll": prettify(float(pr) * float(C["paidChestDiscount"]))})
	return {"gold": gold, "currency": currency, "items": items, "prices": prices}


## The inputs the kit's CLI derives from a built level: mobs = non-elite enemies, elites = elite enemies,
## chests = rooms whose type contains "Treasure". Merge your own minGold / lootLevel / currencyPasses in `o`.
static func inputs_from_level(level: Dictionary, o: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"minGold": 3000, "lootLevel": 3, "mobs": 0, "elites": 0, "chests": 0, "currencyPasses": 1}
	for m: Dictionary in level.get("mobs", []):
		if m.get("elite", false):
			out["elites"] += 1
		else:
			out["mobs"] += 1
	for r: Dictionary in level.get("rooms", []):
		if String(r["type"]).contains("Treasure"):
			out["chests"] += 1
	out.merge(o, true)
	return out
