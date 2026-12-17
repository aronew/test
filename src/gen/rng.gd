extends RefCounted
## Seeded Park-Miller "minimal standard" generator (port of the level kit's rng.js).
##
##   seed  = seed * 16807 % 2147483647
##   float = ((seed & 0x3fffffff) % 10007) / 10007
##   int(n)= (seed & 0x3fffffff) % n
##
## Every random choice of the level generator goes through one of these, so a
## seed reproduces a level exactly. The ORDER and COUNT of calls is part of the
## contract: never add, drop or reorder a call in ported code.
##
## Usage (no class_name on purpose):
##   const Rng = preload("res://src/gen/rng.gd")
##   var rng := Rng.new(1234)

const MOD: int = 2147483647
const MUL: int = 16807
const MASK: int = 0x3fffffff

var seed: int = 1


func _init(s: Variant = 1) -> void:
	seed = seed_from(s)


## Same normalisation as the kit: (abs(floor(seed)) % 2147483646) + 1.
static func seed_from(s: Variant) -> int:
	var v: int = int(floor(s)) if s is float else int(s)
	if v < 0:
		v = -v
	return (v % 2147483646) + 1


func next() -> int:
	seed = seed * MUL % MOD
	return seed


## Float in [0, 1) with 10007 distinct values (kit: rng.float()).
func next_float() -> float:
	seed = seed * MUL % MOD
	return float((seed & MASK) % 10007) / 10007.0


## Integer in [0, n). n <= 0 returns 0 WITHOUT advancing the generator (kit: rng.int()).
func next_int(n: int) -> int:
	if n <= 0:
		return 0
	seed = seed * MUL % MOD
	return (seed & MASK) % n


## Inclusive integer range (kit: rng.range()).
func range_incl(a: int, b: int) -> int:
	return a + next_int(b - a + 1)


func chance(p: float) -> bool:
	return next_float() < p


## Uniform pick. An empty array returns null and does not advance the generator.
func pick(a: Array) -> Variant:
	if a.is_empty():
		return null
	return a[next_int(a.size())]


## In-place Fisher-Yates from the end, exactly like the kit. Returns the same array.
func shuffle(a: Array) -> Array:
	var i: int = a.size() - 1
	while i > 0:
		var j: int = next_int(i + 1)
		var t: Variant = a[i]
		a[i] = a[j]
		a[j] = t
		i -= 1
	return a


## Same shuffle for packed int arrays (used on index lists in hot paths).
func shuffle_ints(a: PackedInt32Array) -> PackedInt32Array:
	var i: int = a.size() - 1
	while i > 0:
		var j: int = next_int(i + 1)
		var t: int = a[i]
		a[i] = a[j]
		a[j] = t
		i -= 1
	return a


## Weighted pick over an array of Dictionaries (weight read from `key`).
## One next_float() call, like the kit.
func weighted(items: Array, key: String = "weight") -> Variant:
	var total: float = 0.0
	for x: Variant in items:
		total += float(x[key])
	var r: float = next_float() * total
	for x: Variant in items:
		r -= float(x[key])
		if r < 0.0:
			return x
	return items[items.size() - 1]


# ---------------------------------------------------------------------------
# JavaScript number semantics shared by the ported generators.
# ---------------------------------------------------------------------------

## Math.round: nearest integer, halves toward +infinity (GDScript round() goes away from zero).
static func js_round(x: float) -> int:
	var f: float = floor(x)
	if x - f >= 0.5:
		return int(f) + 1
	return int(f)


## Math.hypot(a, b) exactly as V8 computes it (scaled Kahan sum, then sqrt * max).
## It can differ from sqrt(a*a + b*b) in the last bit, and the map scorer compares those values.
static func js_hypot(a: float, b: float) -> float:
	a = absf(a)
	b = absf(b)
	var mx: float = a if a > b else b
	if mx == 0.0:
		return 0.0
	# With two arguments the Kahan compensation term is exactly 0 after the first one.
	var na: float = a / mx
	var nb: float = b / mx
	return sqrt(na * na + nb * nb) * mx


## +x.toFixed(2): x rounded to 2 decimals on its EXACT binary value (ties up), then the nearest double.
## Valid for 0 <= x < 1e13.
static func js_to_fixed2(x: float) -> float:
	if x <= 0.0:
		return 0.0
	var buf := PackedByteArray()
	buf.resize(8)
	buf.encode_double(0, x)
	var bits: int = buf.decode_s64(0)
	var e: int = ((bits >> 52) & 0x7ff)
	var m: int = bits & 0xfffffffffffff
	if e == 0:
		return 0.0   # subnormal: far below 0.005
	m |= (1 << 52)
	e -= 1075        # x == m * 2^e exactly
	# n = floor(x * 100 + 0.5) with integers; m * 100 < 2^60
	var n: int
	if e >= 0:
		n = (m << e) * 100
	else:
		var sh: int = -e
		if sh > 62:
			return 0.0
		n = (m * 100 + (1 << (sh - 1))) >> sh
	return float(n) / 100.0
