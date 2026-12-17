extends RefCounted
## Level structure = a tree of room nodes, built by a per-biome recipe before any
## geometry exists (port of the level kit's struct.js).
##
##   node / exit / cross          make nodes (a cross is a Corridor that becomes a split once it has 2+ children)
##   a.chain(b)                   b becomes a child of a; returns b so calls read along the path
##   add_before / add_after       insert above a node / between a node and its first child
##   list_between(s, ends, min)   nodes on the paths from s to each end (s excluded, end included), depth >= min
##   add_between                  insert before ONE uniformly random node of list_between -> inline on the path
##   branch_between               insert a new cross via add_between and hang the room under it -> a dead end
##   branch_or_add_between        1 in 3 a branch, otherwise inline
##   add_rooms(type, n, ...)      shuffle list_between once; room i goes before slot i % slots
##   add_teleports(2)             crosses become teleporters, then every room ends within 2 rooms of one
##   add_elite_room(p)            with chance p, one elite room inline before a random indoor node at depth >= 2
##
## Nodes are addressed either by the RoomNode itself or by the string id given in opts ("start", "cross", ...).
## No class_name on purpose:  const Struct = preload("res://src/gen/struct.gd")

const Rng = preload("res://src/gen/rng.gd")

const DEST := {"Shop": true, "Treasure": true, "PaidTreasure": true, "CursedTreasure": true, "Healing": true,
	"Merchant": true, "Exit": true, "Boss": true, "KeyGate": true, "AbilityGate": true}
const LEAF_TP := {"Combat": true, "Corridor": true, "Entrance": true, "Trap": true}


class RoomNode extends RefCounted:
	var uid: int = 0
	var id: Variant = null            ## String id for named spine nodes, else null
	var type: String = ""             ## Entrance, Exit, Combat, Corridor, Treasure, Shop, Teleport, Boss, ...
	var template: Variant = null      ## forced template id (set piece) or null
	var group: String = ""            ## template library to draw from
	var children: Array = []          ## Array of RoomNode
	var constraint: String = "All"    ## which side the link from the parent may use
	var flags: Dictionary = {}        ## set: flag name -> true  ("Cross", "Hidden", "Outside", ...)
	var exit_to: Variant = null       ## Exit nodes: where the exit leads
	var lock: Variant = null          ## gate rooms: what opens them
	var data: Dictionary = {}         ## free-form payload from the recipe
	var _parent: WeakRef = null       ## weak, so the tree has no reference cycles
	var parent: RoomNode:
		get:
			return _parent.get_ref() if _parent != null else null
		set(v):
			_parent = weakref(v) if v != null else null

	func set_parent(p: RoomNode) -> RoomNode:
		var old: RoomNode = parent
		if old != null:
			var i: int = old.children.find(self)
			if i >= 0:
				old.children.remove_at(i)
		parent = p
		if p != null:
			p.children.append(self)
		return self

	## n becomes a child of this node. Returns n.
	func chain(n: RoomNode) -> RoomNode:
		n.set_parent(self)
		return n

	func add_flag(f: String) -> RoomNode:
		flags[f] = true
		return self

	func has_flag(f: String) -> bool:
		return flags.has(f)

	func depth() -> int:
		var d: int = 0
		var n: RoomNode = parent
		while n != null:
			d += 1
			n = n.parent
		return d


var rng: Rng
var group: String = "default"
var all: Array = []                 ## every live RoomNode, in creation order
var by_id: Dictionary = {}
var root: RoomNode = null
var no_teleport: bool = false
var _uid: Array = [0]               ## shared uid counter, [int]; one per build() call


## `uid_counter` is a one-element Array shared by every Struct of one build() call, so uids keep
## counting across seed retries exactly like the kit's module-level counter does in one process.
func _init(seed: Variant = 1, p_group: String = "default", uid_counter: Variant = null) -> void:
	rng = Rng.new(seed)
	group = p_group
	if uid_counter is Array:
		_uid = uid_counter


static func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	if v is String or v is StringName:
		return not String(v).is_empty()
	if v is bool:
		return v
	if v is int or v is float:
		return v != 0
	return true


## opts: id, template, group, constraint, flags (Array), exitTo, lock, data
func node(type: String, opts: Dictionary = {}) -> RoomNode:
	var n := RoomNode.new()
	_uid[0] += 1
	n.uid = _uid[0]
	var v: Variant = opts.get("id")
	n.id = v if _truthy(v) else null
	n.type = type
	v = opts.get("template")
	n.template = v if _truthy(v) else null
	v = opts.get("group")
	n.group = String(v) if _truthy(v) else group
	v = opts.get("constraint")
	n.constraint = String(v) if _truthy(v) else "All"
	v = opts.get("flags")
	if v is Array:
		for f: Variant in v:
			n.flags[String(f)] = true
	v = opts.get("exitTo")
	n.exit_to = v if _truthy(v) else null
	v = opts.get("lock")
	n.lock = v if _truthy(v) else null
	v = opts.get("data")
	n.data = v if v is Dictionary else {}
	all.append(n)
	if n.id != null:
		by_id[n.id] = n
	if root == null:
		root = n
	return n


func exit(target: Variant, opts: Dictionary = {}) -> RoomNode:
	var o: Dictionary = opts.duplicate()
	o["exitTo"] = target
	return node("Exit", o)


func cross(id: Variant = null) -> RoomNode:
	return node("Corridor", {"id": id, "flags": ["Cross"]})


## Resolve a RoomNode or a string id to the RoomNode.
func find(id: Variant) -> RoomNode:
	if id is RoomNode:
		return id
	var n: Variant = by_id.get(id)
	if n == null:
		push_error("struct: no node '%s'" % str(id))
		return null
	return n


func list_between(start: Variant, ends: Variant, min_dist: int = 0) -> Array:
	var s: RoomNode = find(start)
	var out: Array = []
	var e_list: Array = ends if ends is Array else [ends]
	for e: Variant in e_list:
		var path: Array = []
		var n: RoomNode = find(e)
		while n != null and n != s:
			path.append(n)
			n = n.parent
		if n != s:
			push_error("struct: start is not an ancestor of %s" % str(e))
			continue
		for k: RoomNode in path:
			if k.depth() >= min_dist and not out.has(k):
				out.append(k)
	return out


## n takes ref's place; ref becomes n's child.
func add_before(n: RoomNode, ref: Variant) -> RoomNode:
	var r: RoomNode = find(ref)
	var p: RoomNode = r.parent
	if p != null:
		var i: int = p.children.find(r)
		p.children.remove_at(i)
		n.parent = p
		p.children.insert(i, n)
	else:
		root = n
	r.parent = null
	r.set_parent(n)
	return n


## n goes between ref and ref's first child.
func add_after(n: RoomNode, ref: Variant) -> RoomNode:
	var r: RoomNode = find(ref)
	var c: RoomNode = r.children[0] if not r.children.is_empty() else null
	n.set_parent(r)
	if c != null:
		c.set_parent(n)
	return n


func add_between(n: RoomNode, start: Variant, ends: Variant, min_dist: int = 0) -> RoomNode:
	var slots: Array = list_between(start, ends, min_dist)
	if slots.is_empty():
		drop(n)
		return null
	return add_before(n, rng.pick(slots))


func branch_between(n: RoomNode, start: Variant, ends: Variant, min_dist: int = 0) -> RoomNode:
	var c: RoomNode = cross()
	if add_between(c, start, ends, min_dist) == null:
		drop(n)
		return null
	n.set_parent(c)
	return n


func branch_or_add_between(n: RoomNode, start: Variant, ends: Variant, min_dist: int = 0) -> RoomNode:
	if rng.next_int(3) == 0:
		return branch_between(n, start, ends, min_dist)
	return add_between(n, start, ends, min_dist)


func add_rooms(type: String, count: int, start: Variant, ends: Variant, min_dist: int = 0, opts: Dictionary = {}) -> Array:
	var slots: Array = rng.shuffle(list_between(start, ends, min_dist))
	var out: Array = []
	if slots.is_empty():
		return out
	for i: int in count:
		out.append(add_before(node(type, opts), slots[i % slots.size()]))
	return out


func drop(n: RoomNode) -> void:
	var i: int = all.find(n)
	if i >= 0:
		all.remove_at(i)


## Undirected tree distance to the nearest node of a type (999 if none).
func type_distance(n: RoomNode, type: String) -> int:
	var seen: Dictionary = {n: true}
	var q: Array = [n]
	var d: int = 0
	while not q.is_empty():
		var nq: Array = []
		for k: RoomNode in q:
			if k.type == type:
				return d
			var p: RoomNode = k.parent
			if p != null and not seen.has(p):
				seen[p] = true
				nq.append(p)
			for m: RoomNode in k.children:
				if not seen.has(m):
					seen[m] = true
					nq.append(m)
		q = nq
		d += 1
	return 999


# Non-hidden nodes ordered by depth; equal depths keep creation order (JS sort is stable).
func _by_depth() -> Array:
	var buckets: Array = []
	for n: RoomNode in all:
		if n.flags.has("Hidden"):
			continue
		var d: int = n.depth()
		while buckets.size() <= d:
			buckets.append([])
		buckets[d].append(n)
	var out: Array = []
	for b: Array in buckets:
		out.append_array(b)
	return out


func add_teleports(max_dist: int = 2) -> void:
	if no_teleport:
		return
	for n: RoomNode in _by_depth():   # pass 1: crosses
		if n.type == "Corridor" and n.children.size() >= 2 and type_distance(n, "Teleport") >= 2:
			n.type = "Teleport"
	for n: RoomNode in _by_depth():   # pass 2: by room type
		if type_distance(n, "Teleport") <= max_dist:
			continue
		if DEST.has(n.type) and n.parent != null:
			add_before(node("Teleport"), n)
		elif LEAF_TP.has(n.type) and n.children.is_empty():
			add_after(node("Teleport"), n)
	for n: RoomNode in _by_depth():   # pass 3: anything left
		if n.parent != null and type_distance(n, "Teleport") > max_dist:
			add_before(node("Teleport"), n)


func add_elite_room(chance: float) -> RoomNode:
	if not rng.chance(chance):
		return null
	var c: Array = []
	for n: RoomNode in all:
		if n.parent != null and n.depth() >= 2 and not n.flags.has("Outside") and not n.flags.has("Hidden"):
			c.append(n)
	if c.is_empty():
		return null
	var elite: RoomNode = node("EliteRoom")
	return add_before(elite, rng.pick(c))


func count(type: String) -> int:
	var k: int = 0
	for n: RoomNode in all:
		if n.type == type:
			k += 1
	return k


## Set (Dictionary node -> true) of every node on a path from the entrance to an Exit.
func main_path() -> Dictionary:
	var on: Dictionary = {}
	for e: RoomNode in all:
		if e.type != "Exit":
			continue
		var n: RoomNode = e
		while n != null:
			on[n] = true
			n = n.parent
	return on


## Same shape as the kit's Struct.toJSON().
func to_json() -> Array:
	var main: Dictionary = main_path()
	var out: Array = []
	for n: RoomNode in all:
		var p: RoomNode = n.parent
		out.append({
			"uid": n.uid, "id": n.id, "type": n.type, "template": n.template, "group": n.group,
			"parent": (p.uid if p != null else null), "depth": n.depth(), "main": main.has(n),
			"constraint": n.constraint, "flags": n.flags.keys(), "exitTo": n.exit_to, "lock": n.lock,
		})
	return out
