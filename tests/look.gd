extends RefCounted
## Screenshot tour: walks to a few spots of a level and saves frames for visual review.

func run(h) -> void:
	var hero: Hero = h.hero
	G.new_run(7)
	await h.ticks(30)
	await h.shot("look_0")
	var spots: Array = String(h.args.get("spots", "")).split(";", false)
	var i := 1
	for s in spots:
		var xy: PackedStringArray = String(s).split(",")
		hero.teleport(Vector2(float(xy[0]), float(xy[1])))
		h.world.cam = hero.p * K.CELL + Vector2(0, -30)
		await h.ticks(20)
		await h.shot("look_%d" % i)
		i += 1
