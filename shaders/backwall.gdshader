shader_type canvas_item;
// Back wall behind the playfield: large dim masonry with ambient occlusion near the terrain. Where the level's
// noise field opens a hole, whole stones are missing and the parallax backdrop shows through.
uniform sampler2D data : filter_nearest, repeat_disable;
uniform vec2 grid = vec2(64.0, 32.0);
uniform vec3 c_a : source_color = vec3(0.07, 0.08, 0.14);
uniform vec3 c_b : source_color = vec3(0.10, 0.11, 0.19);
uniform vec3 c_c : source_color = vec3(0.14, 0.15, 0.25);
uniform vec3 c_line : source_color = vec3(0.03, 0.035, 0.07);
uniform vec3 c_stain : source_color = vec3(0.06, 0.12, 0.12);
uniform float hole = 0.56;
uniform float seed = 1.0;
uniform vec2 stone = vec2(32.0, 16.0);
varying vec2 wpx;

void vertex() { wpx = VERTEX; }

float hash(vec2 p) { return fract(sin(dot(p + seed, vec2(127.1, 311.7))) * 43758.5453); }
float hash1(float p) { return fract(sin((p + seed) * 78.233) * 43758.5453); }
vec4 cellv(vec2 c) {
	c = clamp(c, vec2(0.0), grid - 1.0);
	return texelFetch(data, ivec2(c), 0);
}
float field(vec2 p) {     // back-wall noise, bilinear between cell centres; p in px
	vec2 g = p / 24.0 - 0.5;
	vec2 i = floor(g);
	vec2 f = fract(g);
	float a = cellv(i).b, b = cellv(i + vec2(1.0, 0.0)).b, c = cellv(i + vec2(0.0, 1.0)).b, d = cellv(i + vec2(1.0, 1.0)).b;
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
// stone id and local position
void stone_at(vec2 px, out vec2 id, out vec2 lp, out vec2 size) {
	float row = floor(px.y / stone.y);
	float off = floor(hash1(row * 5.3) * stone.x);
	float bx = floor((px.x + off) / stone.x);
	id = vec2(bx, row);
	lp = vec2(mod(px.x + off, stone.x), mod(px.y, stone.y));
	size = stone;
}
bool present(vec2 id, float row_off) {
	vec2 centre = vec2((id.x + 0.5) * stone.x - row_off, (id.y + 0.5) * stone.y);
	return field(centre) < hole + (hash(id) - 0.5) * 0.06;
}
void fragment() {
	vec2 px = floor(wpx);
	vec2 c = floor(px / 24.0);
	vec4 d = cellv(c);
	float t = floor(d.r * 255.0 + 0.5);
	vec2 id; vec2 lp; vec2 sz;
	stone_at(px, id, lp, sz);
	float off = floor(hash1(id.y * 5.3) * stone.x);
	bool here = present(id, off);
	float a = here ? 1.0 : 0.0;
	float h = hash(id);
	vec3 col = h < 0.45 ? c_a : (h < 0.85 ? c_b : c_c);
	vec3 nrm = vec3(0.0, 0.0, 1.0);
	if (lp.x < 1.0 || lp.y < 1.0) col = c_line;
	else if (lp.y < 2.0) { col = mix(col, c_c, 0.5); nrm = vec3(0.0, 0.45, 0.9); }
	else if (lp.x < 2.0) { col = mix(col, c_c, 0.25); nrm = vec3(-0.45, 0.0, 0.9); }
	else if (lp.y >= sz.y - 1.0) { col = mix(col, c_line, 0.5); nrm = vec3(0.0, -0.45, 0.9); }
	else {
		float pit = hash(px * 0.61);
		if (pit > 0.95) col = mix(col, c_line, 0.4);
	}
	// damp stains running down from above
	float st = hash1(floor(px.x / 5.0) * 1.7);
	float sl = hash1(floor(px.x / 5.0) * 9.1) * 90.0 + 20.0;
	float sy = mod(px.y + hash1(floor(px.x / 5.0)) * 300.0, 300.0);
	if (st > 0.82 && sy < sl && hash(px) > 0.35) col = mix(col, c_stain, 0.5);
	// broken edge: stones next to a missing one get a dark outline and a lit rim
	if (here) {
		bool l = present(id + vec2(-1.0, 0.0), off);
		bool r = present(id + vec2(1.0, 0.0), off);
		if (!l && lp.x < 2.0) col = c_c * 1.25;
		if (!r && lp.x >= sz.x - 1.0) col = c_line;
	}
	// ambient occlusion towards the terrain (G holds the distance to the nearest wall for open cells)
	vec2 q = (px - c * 24.0 + 0.5) / 24.0 - 0.5;
	vec2 c2 = c + sign(q);
	vec2 w = abs(q);
	float dist = mix(mix(cellv(c).g, cellv(vec2(c2.x, c.y)).g, w.x), mix(cellv(vec2(c.x, c2.y)).g, cellv(c2).g, w.x), w.y) * 255.0 / 16.0;
	float ao = clamp((dist - 0.2) / 2.6, 0.0, 1.0);
	float dth = (mod(px.x + px.y, 2.0) < 1.0) ? 0.06 : 0.0;
	ao = floor((ao + dth) * 5.0) / 5.0;
	col *= mix(0.42, 1.0, ao);
	if (t == 1.0 || t == 6.0 || t == 4.0) a = 0.0;
	COLOR = vec4(col, a);
	NORMAL = vec3(nrm.x, -nrm.y, nrm.z);
}
