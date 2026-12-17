shader_type canvas_item;
// Foreground terrain drawn from the level data texture (one texel per cell):
//   R = collision code, G = distance to the nearest open cell (solid) or wall (open), B = back-wall noise, A = moss
// Everything is computed on whole world pixels so the result reads as pixel art: stone courses with bevels,
// a lit cap on walkable tops, moss and grass, hanging roots under ceilings, planks, ladders and crawl-gap rubble.
uniform sampler2D data : filter_nearest, repeat_disable;
uniform vec2 grid = vec2(64.0, 32.0);
uniform vec3 c_deep : source_color = vec3(0.03, 0.03, 0.06);
uniform vec3 c_dark : source_color = vec3(0.10, 0.11, 0.18);
uniform vec3 c_mid : source_color = vec3(0.17, 0.19, 0.29);
uniform vec3 c_light : source_color = vec3(0.30, 0.34, 0.47);
uniform vec3 c_hi : source_color = vec3(0.55, 0.62, 0.78);
uniform vec3 c_moss : source_color = vec3(0.14, 0.36, 0.30);
uniform vec3 c_moss_hi : source_color = vec3(0.35, 0.68, 0.45);
uniform vec3 c_wood : source_color = vec3(0.36, 0.24, 0.17);
uniform vec3 c_wood_hi : source_color = vec3(0.62, 0.45, 0.28);
uniform float moss_amount = 0.5;
uniform float course = 12.0;      // stone course height in px
uniform float block = 24.0;       // stone length in px
uniform float seed = 1.0;
varying vec2 wpx;

void vertex() { wpx = VERTEX; }

float hash(vec2 p) { return fract(sin(dot(p + seed, vec2(127.1, 311.7))) * 43758.5453); }
float hash1(float p) { return fract(sin((p + seed) * 78.233) * 43758.5453); }
float vnoise(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(hash1(i), hash1(i + 1.0), f); }

vec4 cellv(vec2 c) {
	if (c.x < 0.0 || c.y < 0.0 || c.x >= grid.x || c.y >= grid.y) return vec4(1.0 / 255.0, 1.0, 0.0, 0.0);
	return texelFetch(data, ivec2(c), 0);
}
float code(vec2 c) { return floor(cellv(c).r * 255.0 + 0.5); }
bool wall(vec2 c) { float t = code(c); return t == 1.0 || t == 6.0; }
float depth_at(vec2 c) { return cellv(c).g * 255.0 / 16.0; }   // cells

void fragment() {
	vec2 px = floor(wpx);
	vec2 c = floor(px / 24.0);
	vec2 f = px - c * 24.0;
	vec4 d = cellv(c);
	float t = floor(d.r * 255.0 + 0.5);
	vec3 col = vec3(0.0);
	float a = 0.0;
	vec3 nrm = vec3(0.0, 0.0, 1.0);
	bool here = (t == 1.0 || t == 6.0);
	bool up = wall(c + vec2(0.0, -1.0));
	bool dn = wall(c + vec2(0.0, 1.0));
	bool lf = wall(c + vec2(-1.0, 0.0));
	bool rt = wall(c + vec2(1.0, 0.0));
	float mossy = vnoise(px.x / 41.0) * 0.6 + vnoise(px.x / 13.0 + 7.0) * 0.4;
	mossy = mossy * (0.55 + d.a) ;
	bool is_moss = mossy > (1.0 - moss_amount * 0.75);
	if (here) {
		a = 1.0;
		// distance to the surface in px: exact inside this cell, plus the smooth cell-distance field deeper in
		float e = 99.0;
		if (!up) e = min(e, f.y);
		if (!dn) e = min(e, 23.0 - f.y);
		if (!lf) e = min(e, f.x);
		if (!rt) e = min(e, 23.0 - f.x);
		if (up && lf && !wall(c + vec2(-1.0, -1.0))) e = min(e, length(f));
		if (up && rt && !wall(c + vec2(1.0, -1.0))) e = min(e, length(vec2(23.0 - f.x, f.y)));
		if (dn && lf && !wall(c + vec2(-1.0, 1.0))) e = min(e, length(vec2(f.x, 23.0 - f.y)));
		if (dn && rt && !wall(c + vec2(1.0, 1.0))) e = min(e, length(vec2(23.0 - f.x, 23.0 - f.y)));
		vec2 q = (f + 0.5) / 24.0 - 0.5;
		vec2 c2 = c + sign(q);
		vec2 w = abs(q);
		float dd = mix(mix(depth_at(c), depth_at(vec2(c2.x, c.y)), w.x), mix(depth_at(vec2(c.x, c2.y)), depth_at(c2), w.x), w.y);
		float deep = e < 90.0 ? e : max(24.0, (dd - 0.5) * 24.0);
		// stone courses
		float row = floor(px.y / course);
		float off = floor(hash1(row * 3.7) * block);
		float bx = floor((px.x + off) / block);
		float lx = mod(px.x + off, block);
		float ly = mod(px.y, course);
		float bw = block;
		float hb = hash(vec2(bx, row));
		if (hb > 0.62) { bw = block * 0.5; float hx = floor(lx / bw); lx -= hx * bw; hb = hash(vec2(bx * 2.0 + hx, row + 91.0)); }
		vec3 base = hb < 0.5 ? c_dark : (hb < 0.9 ? c_mid : mix(c_mid, c_light, 0.5));
		col = base;
		if (lx < 1.0 || ly < 1.0) { col = c_deep * 1.4; }
		else if (ly < 2.0) { col = mix(base, c_light, 0.55); nrm = vec3(0.0, 0.55, 0.83); }
		else if (lx < 2.0) { col = mix(base, c_light, 0.3); nrm = vec3(-0.55, 0.0, 0.83); }
		else if (ly >= course - 1.0) { col = mix(base, c_deep, 0.5); nrm = vec3(0.0, -0.55, 0.83); }
		else if (lx >= bw - 1.0) { col = mix(base, c_deep, 0.35); nrm = vec3(0.55, 0.0, 0.83); }
		else {
			// surface pitting
			float pit = hash(px * 0.73);
			if (pit > 0.93) col = mix(base, c_deep, 0.35);
			else if (pit < 0.04) col = mix(base, c_light, 0.25);
		}
		// cracked stones
		if (t == 6.0) {
			float cr = abs(fract((px.x + px.y * 0.6) / 9.0) - 0.5);
			if (cr < 0.07 || hash(floor(px / 3.0)) > 0.8) col = c_deep;
		}
		// depth: full detail near the surface, then two dithered steps into near-black
		float dth = (mod(px.x + px.y, 2.0) < 1.0) ? 3.0 : 0.0;
		if (deep > 34.0 + dth) col = mix(col, c_deep, 0.55);
		if (deep > 52.0 + dth) col = mix(col, c_deep, 0.75);
		if (deep > 74.0 + dth) col = c_deep;
		// walkable top: a cap slab with a bright lip
		if (!up) {
			if (f.y < 1.0) { col = c_hi; nrm = vec3(0.0, 0.7, 0.7); }
			else if (f.y < 4.0) {
				col = c_light;
				float joint = mod(px.x + floor(hash1(c.y) * 17.0), 19.0);
				if (joint < 1.0) col = c_mid;
				nrm = vec3(0.0, 0.4, 0.9);
			}
			else if (f.y < 5.0) col = c_deep * 1.6;
			if (is_moss) {
				float mh = 2.0 + floor(hash1(px.x * 1.31) * 3.0);
				if (f.y < mh) col = (f.y < 1.0 || hash(px) > 0.7) ? c_moss_hi : c_moss;
			}
		}
		// ceiling underside
		if (!dn && f.y > 21.0) { col = mix(col, c_deep, f.y > 22.0 ? 0.8 : 0.45); }
		// side faces: lit on the left, shaded on the right
		if (!lf && f.x < 1.0) { col = mix(col, c_hi, 0.45); nrm = vec3(-0.7, 0.0, 0.7); }
		if (!rt && f.x > 22.0) { col = mix(col, c_deep, 0.5); nrm = vec3(0.7, 0.0, 0.7); }
		// knock a pixel out of convex corners
		if (!up && !lf && f.x < 1.0 && f.y < 1.0) a = 0.0;
		if (!up && !rt && f.x > 22.0 && f.y < 1.0) a = 0.0;
	} else {
		bool wall_dn = dn;
		bool wall_up = up;
		// grass and moss tufts growing above a walkable top
		if (wall_dn && is_moss && t != 2.0) {
			float gh = floor(hash1(px.x * 0.77) * 5.0) * step(0.35, hash1(floor(px.x / 2.0) * 1.9));
			if (23.0 - f.y < gh) { col = (23.0 - f.y >= gh - 1.0) ? c_moss_hi : c_moss; a = 1.0; }
		}
		// roots and drips hanging under ceilings
		if (wall_up && t != 3.0) {
			float clump = vnoise(px.x / 23.0 + 3.0);
			float rh = floor(hash1(px.x * 1.93) * 7.0 * clump * clump * 2.0) * step(0.55, hash1(floor(px.x / 2.0) * 3.3));
			if (f.y < rh) { col = (d.a > 0.45) ? mix(c_moss, c_deep, 0.5) : c_dark; a = 1.0; }
		}
		if (t == 2.0) {
			// one-way platform: planks on iron brackets
			bool l2 = code(c + vec2(-1.0, 0.0)) == 2.0 || lf;
			bool r2 = code(c + vec2(1.0, 0.0)) == 2.0 || rt;
			if (f.y < 5.0) {
				a = 1.0;
				col = c_wood;
				if (f.y < 1.0) { col = c_wood_hi; nrm = vec3(0.0, 0.6, 0.8); }
				else if (f.y >= 4.0) col = c_wood * 0.5;
				float pj = mod(px.x + floor(hash1(c.y * 5.0) * 13.0), 16.0);
				if (pj < 1.0 && f.y > 0.0) col = c_wood * 0.45;
				if (!l2 && f.x < 1.0) a = 0.0;
				if (!r2 && f.x > 22.0) a = 0.0;
			} else if (f.y < 9.0) {
				// bracket under each end and every third cell
				bool brk = (!l2 && f.x > 1.0 && f.x < 4.0) || (!r2 && f.x > 19.0 && f.x < 22.0) || (mod(c.x, 3.0) == 0.0 && f.x > 10.0 && f.x < 13.0);
				if (brk && f.y - 5.0 < 4.0 - abs(f.x - (f.x < 6.0 ? 2.5 : (f.x > 18.0 ? 20.5 : 11.5))) * 2.0 + 2.0) { a = 1.0; col = c_dark * 1.3; }
			}
		} else if (t == 3.0) {
			// ladder: two rails and rungs
			bool rail = (f.x >= 5.0 && f.x < 7.0) || (f.x >= 17.0 && f.x < 19.0);
			bool rung = mod(px.y, 6.0) < 2.0 && f.x >= 7.0 && f.x < 17.0;
			if (rail) { a = 1.0; col = (f.x == 5.0 || f.x == 17.0) ? c_wood_hi : c_wood; }
			else if (rung) { a = 1.0; col = mod(px.y, 6.0) < 1.0 ? c_wood_hi : c_wood * 0.7; }
			bool top = code(c + vec2(0.0, -1.0)) != 3.0;
			if (top && f.y < 3.0 && f.x >= 3.0 && f.x < 21.0) { a = 1.0; col = f.y < 1.0 ? c_wood_hi : c_wood; }
		} else if (t == 5.0) {
			// crawl gap: rubble on the floor and roots above so it reads as a squeeze
			float rb = floor(hash1(floor(px.x / 3.0) * 2.1) * 5.0);
			if (23.0 - f.y < rb) { a = 1.0; col = hash(floor(px / 2.0)) > 0.5 ? c_dark : c_mid; }
			float rr = floor(hash1(px.x * 0.91 + 5.0) * 9.0);
			if (f.y < rr && hash1(floor(px.x / 2.0) * 7.7) > 0.45) { a = 1.0; col = c_dark * 0.8; }
		}
	}
	COLOR = vec4(col, a);
	NORMAL = vec3(nrm.x, -nrm.y, nrm.z);
}
