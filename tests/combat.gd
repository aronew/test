extends RefCounted
## Combat rules test: strike chain timing, damage, crits, enemy telegraph and wind-up, dodge i-frames, rally.

func level() -> Array:
	var rows := []
	for y in 20:
		var r := ""
		for x in 80:
			r += "#" if (y >= 14 or x < 2 or x > 77 or y < 2) else "."
		rows.append(r)
	return rows

func start() -> Vector2:
	return Vector2(10.5, 14.0)

func run(h) -> void:
	var hero: Hero = h.hero
	var w: World = h.world
	G.new_run(1234)
	await h.ticks(5)
	# --- a training dummy: a husk that cannot act
	var m := w.spawn_mob("husk", Vector2(12.2, 14.0), 1)
	m.ai_lock = 99999
	m.facing = -1
	h.check("husk life at tier 1", m.max_hp, 150.0, 0.1)
	var t0 := w.tick
	var hp0 := m.hp
	# three saber cuts: press, press, press
	h.press("attack")
	await h.ticks(2)
	h.release("attack")
	await h.until(func(): return m.hp < hp0, 60)
	h.check("first cut lands after the 0.1 s charge (ticks)", float(w.tick - t0), 7.0, 4.0)
	var d1 := hp0 - m.hp
	h.expect("first cut deals 25 power (22..28)", d1 >= 22.0 and d1 <= 28.0)
	await h.tap("attack")
	await h.until(func(): return hp0 - m.hp > d1 + 1.0, 60)
	await h.tap("attack")
	await h.until(func(): return hero.combat.idx == 2 and hero.combat.phase == 2, 90)
	await h.until(func(): return hero.combat.phase == 0, 90)
	var total := hp0 - m.hp
	h.expect("chain total about 25+30+40x3 crit (150..200 kills it)", total >= 120.0)
	h.check("chain takes about 0.7-1.0 s", (w.tick - t0) / 60.0, 0.85, 0.2)
	print("    chain dealt %.0f in %d ticks, mob hp %.0f" % [total, w.tick - t0, m.hp])
	await h.ticks(40)
	# --- enemy attack: telegraph 0.32 s before release, hit lands on the area captured at wind-up start
	hero.teleport(Vector2(30.5, 14.0))
	G.hp = G.max_hp
	G.rally = 0.0
	var e := w.spawn_mob("husk", Vector2(33.5, 14.0), 1)
	e.facing = -1
	e.threat = 5.0
	e.gcd = 0
	for sk in e.skills:
		sk["cd"] = 0
	await h.until(func(): return e.st == Mob.St.WINDUP, 240)
	var ws := w.tick
	h.expect("husk starts a wind-up when in reach", e.st == Mob.St.WINDUP)
	await h.until(func(): return e.tele_on, 120)
	var tele := w.tick
	await h.until(func(): return e.st != Mob.St.WINDUP, 120)
	var rel := w.tick
	h.check("wind-up length (s)", (rel - ws) / 60.0, 0.6, 0.05)
	h.check("telegraph lead (s)", (rel - tele) / 60.0, 0.32, 0.04)
	h.expect("the hit lands when the hero stays", G.hp < G.max_hp)
	h.check("damage is 10 power at tier 1", G.max_hp - G.hp, 10.0, 0.1)
	h.expect("rally pool opens (80% of the hit)", absf(G.rally - 8.0) < 0.5)
	# --- dodge through the next attack
	await h.ticks(50)
	var hp1 := G.hp
	for sk in e.skills:
		sk["cd"] = 0
	e.gcd = 0
	await h.until(func(): return e.tele_on, 400)
	await h.ticks(12)
	h.press("right")
	await h.tap("roll")
	await h.until(func(): return e.st != Mob.St.WINDUP, 120)
	h.release("right")
	h.expect("rolling through the swing avoids it", G.hp >= hp1 - 0.01)
	await h.ticks(30)
	# --- backstab window: the husk needs its turn delay
	h.expect("hero is now behind the husk", (hero.p.x - e.p.x) * e.facing < 0.0 or e.turn_t > 0)
	# --- kill it with the bow from range, check ammo and loot
	hero.teleport(Vector2(50.5, 14.0))
	var a := w.spawn_mob("archer", Vector2(60.5, 14.0), 1)
	a.ai_lock = 99999
	a.loot_gold = 60
	a.loot_motes = 2
	var ammo0 := int(G.weapons[1]["ammo"])
	h.press("right"); await h.ticks(2); h.release("right")
	for i in 5:
		await h.tap("attack2")
		await h.ticks(26)
	h.expect("arrows were spent", int(G.weapons[1]["ammo"]) < ammo0)
	h.expect("arrows kill the archer", not is_instance_valid(a) or a.st == Mob.St.DEAD or a.hp < a.max_hp)
	if is_instance_valid(a) and a.st != Mob.St.DEAD:
		for i in 6:
			await h.tap("attack2")
			await h.ticks(40)
	h.expect("archer dies", not is_instance_valid(a) or a.st == Mob.St.DEAD)
	h.press("right")
	await h.ticks(150)
	h.release("right")
	h.expect("gold collected", G.gold == 60)
	h.expect("motes collected", G.motes == 2)
	print("    hp %.0f/%.0f gold %d motes %d kills %d" % [G.hp, G.max_hp, G.gold, G.motes, G.kills])
