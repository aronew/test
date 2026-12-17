class_name Icons
## Small pixel icons painted in code: one per weapon and skill, plus the HUD symbols.
## item(id) and misc(name) return cached textures (20x20 and 16x16).

const S := 20
const WOOD := Color("7a5236")
const WOOD_D := Color("4f3424")
const BRASSC := Color("d0a04e")
const STEEL := Color("c4cee0")
const STEEL_D := Color("7d889e")
const IRONC := Color("5c6478")
const CLEAR := Color(0, 0, 0, 0)

static var _cache: Dictionary = {}

static func _thick(p: Props.Painter, a: Vector2, b: Vector2, w: float, c: Color) -> void:
	var n := (b - a).normalized().orthogonal() * w * 0.5
	p.poly(PackedVector2Array([a + n, b + n, b - n, a - n]), c)

static func item(id: String) -> Texture2D:
	var key := "item:" + id
	if _cache.has(key):
		return _cache[key]
	var p := Props.Painter.new(S, S)
	var tint: Color = Items.def(id)["tint"] if Items.DEFS.has(id) else Color.WHITE
	var st := STEEL.lerp(tint, 0.35)
	var sd := STEEL_D.lerp(tint.darkened(0.3), 0.35)
	match id:
		"saber":
			p.poly(PackedVector2Array([Vector2(6, 13), Vector2(8, 15), Vector2(14.5, 10), Vector2(18, 3.5), Vector2(18.5, 1), Vector2(15, 4), Vector2(10, 9)]), st)
			p.line(8, 13, 16, 5, sd)
			_thick(p, Vector2(4, 12), Vector2(9, 16.5), 1.8, BRASSC)
			_thick(p, Vector2(2.5, 18), Vector2(6, 14.5), 2.4, WOOD)
		"fangs":
			p.poly(PackedVector2Array([Vector2(4, 14), Vector2(6.5, 15.5), Vector2(12.5, 7), Vector2(13, 3.5), Vector2(9.5, 6)]), st)
			_thick(p, Vector2(2, 18), Vector2(5, 14.5), 2.4, WOOD)
			_thick(p, Vector2(3, 12.5), Vector2(7.5, 16), 1.5, BRASSC)
			p.poly(PackedVector2Array([Vector2(16, 14), Vector2(13.5, 15.5), Vector2(8.5, 9.5), Vector2(7, 5.5), Vector2(11, 7.5)]), sd)
			_thick(p, Vector2(18, 18), Vector2(15, 14.5), 2.4, WOOD_D)
			_thick(p, Vector2(17, 12.5), Vector2(12.5, 16), 1.5, BRASSC)
		"maul":
			_thick(p, Vector2(2.5, 18.5), Vector2(12, 8), 2.2, WOOD)
			p.poly(PackedVector2Array([Vector2(8, 6), Vector2(13, 1), Vector2(19, 7), Vector2(14, 12)]), IRONC.lerp(tint, 0.3))
			_thick(p, Vector2(10.5, 3.5), Vector2(16.5, 9.5), 1.4, st)
		"pike":
			_thick(p, Vector2(1.5, 18.5), Vector2(13.5, 6.5), 1.8, WOOD)
			p.poly(PackedVector2Array([Vector2(12, 8), Vector2(11, 4), Vector2(19, 1), Vector2(16, 9)]), st)
			_thick(p, Vector2(10.5, 6.5), Vector2(13.5, 9.5), 1.6, BRASSC)
		"needle":
			_thick(p, Vector2(7, 13), Vector2(18.5, 1.5), 1.5, st)
			p.oval(6.5, 13.5, 2.8, 2.8, BRASSC)
			_thick(p, Vector2(2, 18), Vector2(5.5, 14.5), 2.2, WOOD)
		"cleaver":
			p.poly(PackedVector2Array([Vector2(7, 12), Vector2(10, 15.5), Vector2(18.5, 8.5), Vector2(18.5, 3), Vector2(13, 3)]), st)
			p.line(9, 13, 17, 6, sd)
			p.px(15, 5, CLEAR)
			_thick(p, Vector2(2.5, 18.5), Vector2(8, 13), 2.4, WOOD)
		"bow":
			var prev := Vector2.ZERO
			for i in 13:
				var a := -1.25 + 2.5 * i / 12.0
				var q := Vector2(5.0 + 10.0 * cos(a), 10.0 + 9.5 * sin(a))
				if i > 0:
					_thick(p, prev, q, 2.0, WOOD)
				prev = q
			p.line(8, 1, 8, 19, Color("d9d4c4"))
			_thick(p, Vector2(3, 10), Vector2(17, 10), 1.2, WOOD_D.lightened(0.3))
			p.poly(PackedVector2Array([Vector2(15, 7.5), Vector2(19.5, 10), Vector2(15, 12.5)]), st)
		"knives":
			for k: Array in [[Vector2(10, 18), Vector2(3.5, 4)], [Vector2(10, 18), Vector2(10, 1.5)], [Vector2(10, 18), Vector2(16.5, 4)]]:
				var a: Vector2 = k[0]
				var b: Vector2 = k[1]
				var mid := a.lerp(b, 0.42)
				_thick(p, a, mid, 2.0, WOOD_D)
				p.poly(PackedVector2Array([mid + (b - a).normalized().orthogonal() * 1.6, b, mid - (b - a).normalized().orthogonal() * 1.6]), st)
		"arbalest":
			_thick(p, Vector2(2.5, 18), Vector2(15, 5.5), 2.6, WOOD)
			_thick(p, Vector2(8, 2.5), Vector2(18, 12.5), 2.0, IRONC.lightened(0.2))
			p.line(8, 3, 7, 13, Color("d9d4c4"))
			p.line(18, 12, 7, 13, Color("d9d4c4"))
			p.poly(PackedVector2Array([Vector2(14, 3.5), Vector2(18.5, 1.5), Vector2(16.5, 6)]), st)
		"buckler":
			p.oval(10, 10, 8.5, 8.5, sd)
			p.oval(10, 10, 6.5, 6.5, st)
			p.oval(10, 10, 2.6, 2.6, BRASSC)
			for a in 6:
				p.px(int(round(10 + 7.2 * cos(a * TAU / 6.0))), int(round(10 + 7.2 * sin(a * TAU / 6.0))), BRASSC)
		"firepot":
			p.oval(10, 13, 6, 5.8, Color("c9542a"))
			p.oval(10, 14, 4, 3.6, Color("f0902e"))
			p.oval(9.5, 15, 2, 1.8, Color("ffd465"))
			p.rect(8, 4, 4, 4, Color("8fb4c2"))
			p.rect(7, 2, 6, 2, WOOD)
			p.px(13, 1, Color("ffb040"))
			p.px(14, 0, Color("ff7030"))
		"frost":
			p.poly(PackedVector2Array([Vector2(10, 0.5), Vector2(15.5, 10), Vector2(10, 19.5), Vector2(4.5, 10)]), Color("7cc6ee"))
			p.poly(PackedVector2Array([Vector2(10, 4), Vector2(13, 10), Vector2(10, 16), Vector2(7, 10)]), Color("c9efff"))
			p.poly(PackedVector2Array([Vector2(2, 13), Vector2(5, 12), Vector2(4, 17)]), Color("9fd8f5"))
			p.poly(PackedVector2Array([Vector2(18, 7), Vector2(15, 8), Vector2(16, 3)]), Color("9fd8f5"))
		"blink":
			p.oval(10, 10, 8, 8, Color("8e5ad6"))
			p.oval(13.2, 7.6, 6.3, 6.3, CLEAR)
			p.oval(7.5, 12.5, 2.2, 2.2, Color("c9a8ff"))
			p.px(14, 6, Color("e6d6ff"))
			p.px(15, 6, Color("e6d6ff"))
			p.px(14, 5, Color("e6d6ff"))
			p.px(14, 7, Color("e6d6ff"))
			p.px(13, 6, Color("e6d6ff"))
		"thorns":
			p.oval(10, 15, 5, 4, Color("5d7a3a"))
			p.oval(9, 14.5, 2.2, 1.6, Color("8fb354"))
			_thick(p, Vector2(10, 12), Vector2(10, 3), 1.6, Color("6fa043"))
			for k: Array in [[10, 9, 5, 6], [10, 7, 15, 4], [10, 5, 6, 2], [10, 11, 15, 9]]:
				p.line(k[0], k[1], k[2], k[3], Color("9ccc5a"))
		_:
			p.oval(10, 10, 6, 6, tint)
	var tex := p.finish(id.hash() % 97, 0.2, true)
	_cache[key] = tex
	return tex

static func misc(name: String) -> Texture2D:
	var key := "misc:" + name
	if _cache.has(key):
		return _cache[key]
	var p := Props.Painter.new(16, 16)
	match name:
		"coin":
			p.oval(8, 8, 5.5, 5.5, Color("e2b23c"))
			p.oval(8, 8, 3.2, 3.2, Color("b8842a"))
			p.rect(7, 6, 2, 4, Color("f4d877"))
		"mote":
			p.poly(PackedVector2Array([Vector2(8, 1.5), Vector2(13, 8), Vector2(8, 14.5), Vector2(3, 8)]), Color("54c8ee"))
			p.poly(PackedVector2Array([Vector2(8, 4.5), Vector2(10.5, 8), Vector2(8, 11.5), Vector2(5.5, 8)]), Color("d6f8ff"))
		"key":
			p.oval(5, 5, 3.6, 3.6, Color("e6c15a"))
			p.oval(5, 5, 1.4, 1.4, CLEAR)
			_thick(p, Vector2(7, 7), Vector2(14, 14), 1.8, Color("e6c15a"))
			p.rect(11, 13, 2, 2, Color("e6c15a"))
			p.rect(13, 11, 2, 2, Color("e6c15a"))
		"phial":
			p.rect(6, 1, 4, 2, WOOD)
			p.rect(6, 3, 4, 3, Color("9fc3cc"))
			p.oval(8, 10, 5, 4.8, Color("9fc3cc"))
			p.oval(8, 10.6, 3.8, 3.6, Color("46d07a"))
			p.rect(6, 8, 2, 2, Color("b6ffcf"))
		"phial_empty":
			p.rect(6, 1, 4, 2, WOOD_D)
			p.rect(6, 3, 4, 3, Color("4a5868"))
			p.oval(8, 10, 5, 4.8, Color("4a5868"))
			p.oval(8, 10.6, 3.8, 3.6, Color("20283a"))
		"fury":
			p.poly(PackedVector2Array([Vector2(8, 1), Vector2(12.5, 7), Vector2(13, 11), Vector2(10.5, 15), Vector2(5.5, 15), Vector2(3, 11), Vector2(5, 6.5), Vector2(6.5, 9)]), Color("e0483a"))
			p.poly(PackedVector2Array([Vector2(8, 7), Vector2(10.5, 11), Vector2(9.5, 14), Vector2(6.5, 14), Vector2(5.5, 11)]), Color("ffb14a"))
		"finesse":
			p.poly(PackedVector2Array([Vector2(13.5, 1.5), Vector2(14.5, 6), Vector2(8, 13), Vector2(4, 12), Vector2(3, 8)]), Color("9a6be8"))
			p.line(3, 13, 12, 4, Color("e2d0ff"))
			_thick(p, Vector2(1.5, 14.5), Vector2(4, 12), 1.6, Color("d9d4c4"))
		"fortitude":
			p.poly(PackedVector2Array([Vector2(2.5, 2.5), Vector2(13.5, 2.5), Vector2(13.5, 8.5), Vector2(8, 14.5), Vector2(2.5, 8.5)]), Color("3fae68"))
			p.poly(PackedVector2Array([Vector2(5, 5), Vector2(11, 5), Vector2(11, 8), Vector2(8, 11.5), Vector2(5, 8)]), Color("9be8ad"))
		"skull":
			p.oval(8, 7, 5.5, 5, Color("d9d4c4"))
			p.rect(5, 10, 6, 4, Color("d9d4c4"))
			p.rect(5, 6, 2, 2, Color("15131c"))
			p.rect(9, 6, 2, 2, Color("15131c"))
			p.rect(7, 12, 1, 2, Color("15131c"))
			p.rect(9, 12, 1, 2, Color("15131c"))
		"curse":
			p.oval(8, 8, 6, 6, Color("8b3ad0"))
			p.oval(8, 8, 3.4, 3.4, Color("1a1024"))
			p.oval(8, 8, 1.4, 1.4, Color("e58cff"))
		"waystone":
			p.poly(PackedVector2Array([Vector2(8, 1), Vector2(12, 6), Vector2(11, 15), Vector2(5, 15), Vector2(4, 6)]), Color("5f79b8"))
			p.rect(7, 5, 2, 6, Color("a8e4ff"))
		"lock":
			p.oval(8, 5.5, 3.6, 3.6, Color("8c93a8"))
			p.oval(8, 5.5, 1.8, 1.8, CLEAR)
			p.rect(3, 7, 10, 8, Color("d0a04e"))
			p.rect(7, 9, 2, 4, Color("3b2f1c"))
		_:
			p.oval(8, 8, 5, 5, Color.WHITE)
	var tex := p.finish(name.hash() % 89, 0.2, true)
	_cache[key] = tex
	return tex
