extends RefCounted
## Lock states in between "everything shut" and "everything open", on hand-made maps where one of them is a
## trap: Mend has to see it and repair it.
##   vault:  a breakable floor over a vault whose only way out is a key door (floor broken, no key: stuck)
##   sealed: the same with a door that takes an ability
##   pit:    behind the key door a drop into a pit whose only way out is a hidden wall (key used, wall not found)
## Then the bot plays the way out of what used to be the trap, move by move, on the real hero, in every state.
## Args: --show=1 prints the maps before and after.

const CH := {0: ".", 1: "#", 2: "=", 3: "H", 6: "B", 7: "D", 8: "R"}

func level() -> Array:
	return ["########", "#......#", "#......#", "#......#", "########", "########"]

func start() -> Vector2:
	return Vector2(3.5, 4.0)

func run(h) -> void:
	var hero: Hero = h.hero
	var pilot := Pilot.new(hero)
	for name: String in ["vault", "sealed", "pit"]:
		var m := _map(name)
		var cells: PackedByteArray = m["cells"]
		var w: int = m["w"]
		var hh: int = m["h"]
		var start: Vector2i = m["start"]
		var targets: Array = m["targets"]
		var ends: Array = [Reach.OPEN_ALL, 0]
		var mid: Array = m["between"]
		h.expect("%s: fine with every lock shut and with every lock open" % name, Mend._proven(cells, w, hh, start, targets, ends))
		h.expect("%s: a trap in a state in between" % name, not Mend._proven(cells, w, hh, start, targets, mid))
		if h.args.has("show"):
			_show(cells, w, hh)
		var keep := {}
		for t: Vector2i in targets:
			keep[t.y * w + t.x] = true
		var res := Mend.run(cells, w, hh, start, targets, keep)
		var fixed: PackedByteArray = res["cells"]
		print("%s: ok %s, ladders %d, cut %d, states %d, notes %s" % [name, res["ok"], res["ladders"], res["carved"], res["states"], res["notes"]])
		if h.args.has("show"):
			_show(fixed, w, hh)
		h.expect("%s: repaired" % name, res["ok"])
		h.expect("%s: the repair knew why" % name, (res["notes"] as Array).has("a lock state in between needed repair"))
		h.expect("%s: no trap in any state now" % name, Mend._proven(fixed, w, hh, start, targets, ends + mid))
		var locks_kept := true
		for i in cells.size():
			if cells[i] >= Level.BREAK and fixed[i] != cells[i]:
				locks_kept = false
		h.expect("%s: no lock was touched" % name, locks_kept)
		# the way out, played
		var pit_cell: Vector2i = m["trap"]
		var escapes := 0
		var failed := 0
		for mask: int in mid + ends:
			var R := Reach.of_state(fixed, w, hh, mask)
			var L := Level.new()
			L.w = w
			L.h = hh
			L.cells = R.typ.duplicate()
			L.room_at.resize(w * hh)
			L.room_at.fill(-1)
			hero.lvl = L
			pilot.lvl = L
			var a := R.node_below(pit_cell.x, pit_cell.y)
			var home := R.node_below(start.x, start.y)
			if a < 0 or home < 0 or R.flood(PackedInt32Array([home]))[a] == 0:
				continue        # (not a place the hero gets to in this state)
			escapes += 1
			for mv: Array in R.path(a, home):
				var from := R.node_xy(int(mv[1]))
				var to := R.node_xy(int(mv[2]))
				if int(mv[1]) >= R.n:
					pilot.place_ladder(from.x, from.y)
				else:
					pilot.place(from.x, from.y)
				pilot.dj_late = 4
				pilot.go_late = 0
				if pilot.play(int(mv[0]), from, to, 600) != Pilot.DONE:
					failed += 1
					print("  %s state %d: %s %s -> %s failed (%s)" % [name, mask, Reach.KIND_NAMES[int(mv[0])], from, to, pilot.why])
		h.expect("%s: the hero gets out of it in %d states" % [name, escapes], escapes >= 2 and failed == 0)

func _map(name: String) -> Dictionary:
	var w := 44
	var hh := 16
	var c := PackedByteArray()
	c.resize(w * hh)
	c.fill(Level.SOLID)
	var out := {"w": w, "h": hh, "cells": c, "start": Vector2i(2, 4), "targets": [], "between": []}
	if name == "pit":
		_box(c, w, 1, 1, 20, 4, Level.AIR)          # the entrance hall
		_box(c, w, 21, 1, 21, 4, Level.DOOR)        # key door
		_box(c, w, 22, 1, 42, 4, Level.AIR)         # the room behind it
		_box(c, w, 30, 5, 33, 5, Level.AIR)         # ... with a hole in its floor
		_box(c, w, 1, 6, 24, 13, Level.AIR)         # the passage under the hall
		_box(c, w, 5, 5, 5, 13, Level.LADDER)
		_box(c, w, 25, 6, 26, 13, Level.BREAK)      # hidden wall
		_box(c, w, 27, 6, 38, 13, Level.AIR)        # the pit under the hole
		out["targets"] = [Vector2i(40, 4)]
		out["between"] = [Reach.KEYS, Reach.BREAKS]
		out["trap"] = Vector2i(36, 13)
	else:
		_box(c, w, 1, 1, 42, 4, Level.AIR)          # the hall
		_box(c, w, 10, 5, 12, 5, Level.BREAK)       # breakable floor
		_box(c, w, 1, 6, 21, 13, Level.AIR)         # the vault under it
		_box(c, w, 22, 6, 22, 13, Level.DOOR if name == "vault" else Reach.SEAL)
		_box(c, w, 23, 6, 42, 13, Level.AIR)        # the way round, down a ladder from the hall
		_box(c, w, 30, 5, 30, 13, Level.LADDER)
		out["targets"] = [Vector2i(4, 13)]
		out["trap"] = Vector2i(4, 13)
		out["between"] = [Reach.BREAKS, Reach.KEYS if name == "vault" else Reach.SEALS]
	return out

func _box(c: PackedByteArray, w: int, x0: int, y0: int, x1: int, y1: int, v: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			c[y * w + x] = v

func _show(c: PackedByteArray, w: int, hh: int) -> void:
	for y in hh:
		var row := ""
		for x in w:
			row += String(CH.get(int(c[y * w + x]), "?"))
		print("    " + row)
