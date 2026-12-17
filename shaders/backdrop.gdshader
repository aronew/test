shader_type canvas_item;
render_mode unshaded;
// Parallax backdrop: sky gradient, moon, stars, drifting cloud bands and four layers of ruined towers and arches
// with atmospheric fog between them. Camera-locked rectangle; layers scroll with `cam`.
uniform vec2 cam = vec2(0.0);
uniform vec2 view = vec2(642.0, 362.0);
uniform float time = 0.0;
uniform float seed = 3.0;
uniform vec3 sky_top : source_color = vec3(0.03, 0.04, 0.10);
uniform vec3 sky_mid : source_color = vec3(0.10, 0.13, 0.28);
uniform vec3 sky_low : source_color = vec3(0.30, 0.32, 0.50);
uniform vec3 fog_col : source_color = vec3(0.36, 0.40, 0.60);
uniform vec3 near_col : source_color = vec3(0.04, 0.05, 0.10);
uniform vec3 moon_col : source_color = vec3(0.92, 0.95, 1.0);
uniform vec3 window_col : source_color = vec3(1.0, 0.72, 0.36);
uniform vec2 moon_pos = vec2(0.72, 0.24);
uniform float moon_size = 26.0;
uniform float stars = 1.0;
uniform float cavern = 0.0;          // 1 = underground: stalactites from above, no sky bodies
uniform float glow_low = 0.0;        // warm glow rising from below (forge)
uniform vec3 glow_col : source_color = vec3(1.0, 0.4, 0.15);
uniform float horizon = 0.62;        // where the far layer sits on screen (0 top .. 1 bottom)

float hash(vec2 p) { return fract(sin(dot(p + seed, vec2(127.1, 311.7))) * 43758.5453); }
float hash1(float p) { return fract(sin((p + seed) * 78.233) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { return vnoise(p) * 0.55 + vnoise(p * 2.1 + 5.0) * 0.3 + vnoise(p * 4.3 + 9.0) * 0.15; }

// Returns 1 inside the silhouette of layer `li`; `lit` gets 1 on a lit window.
float skyline(vec2 p, float li, float cw, float base, float maxh, out float lit) {
	lit = 0.0;
	float col = floor(p.x / cw);
	float lx = p.x - col * cw;
	float h1 = hash1(col * 1.37 + li * 17.0);
	float h2 = hash1(col * 2.91 + li * 31.0);
	float h3 = hash1(col * 5.13 + li * 7.0);
	// broken ground line
	float ground = base + (fbm(vec2(p.x / (cw * 1.7) + li * 3.0, li)) - 0.5) * maxh * 0.35;
	float inside = step(ground, p.y);
	if (h1 > 0.32) {
		float m = floor(cw * (0.08 + h2 * 0.22));
		float wd = cw - m * 2.0;
		float hgt = floor(maxh * (0.35 + h3 * 0.65));
		float top = base - hgt;
		if (lx >= m && lx < cw - m) {
			float tx = lx - m;
			float roof = 0.0;
			if (h2 < 0.3) roof = (wd * 0.5 - abs(tx - wd * 0.5)) * 1.6;                 // spire
			else if (h2 < 0.6) roof = mod(tx, 6.0) < 3.0 ? 3.0 : 0.0;                    // battlements
			else roof = -step(0.5, hash(vec2(floor(tx / 4.0), col))) * floor(h3 * 14.0);  // broken top
			if (p.y >= top - roof) {
				inside = 1.0;
				// windows: sparse lit slits
				vec2 wg = floor(vec2(tx, p.y - top) / vec2(7.0, 11.0));
				vec2 wl = mod(vec2(tx, p.y - top), vec2(7.0, 11.0));
				if (p.y > top + 4.0 && p.y < ground - 6.0 && wl.x >= 2.0 && wl.x < 4.0 && wl.y >= 3.0 && wl.y < 7.0) {
					float wh = hash(wg + col * 13.0 + li * 5.0);
					if (wh > 0.93) lit = 1.0;
					else if (wh > 0.6) lit = -1.0;      // dark window
				}
			}
		}
		// a bridge with arches joining this tower to the next
		if (h3 > 0.55 && li > 0.5) {
			float by = base - floor(maxh * 0.28) - floor(h2 * 10.0);
			if (p.y >= by && p.y < by + 9.0) inside = 1.0;
			if (p.y >= by + 9.0 && p.y < by + 9.0 + cw * 0.3) {
				float aw = cw / 3.0;
				vec2 ap = vec2(mod(p.x, aw) - aw * 0.5, p.y - (by + 9.0 + cw * 0.3));
				if (length(ap * vec2(1.0, 0.75)) > aw * 0.42) inside = 1.0;
			}
		}
	}
	return inside;
}

void fragment() {
	vec2 sp = floor(UV * view);
	vec2 uv = sp / view;
	// sky
	vec3 col = uv.y < 0.5 ? mix(sky_top, sky_mid, uv.y * 2.0) : mix(sky_mid, sky_low, (uv.y - 0.5) * 2.0);
	float band = floor(uv.y * 26.0 + hash(sp) * 0.9) / 26.0;       // dithered banding
	col = band < 0.5 ? mix(sky_top, sky_mid, band * 2.0) : mix(sky_mid, sky_low, (band - 0.5) * 2.0);
	if (cavern < 0.5) {
		// stars
		vec2 stp = sp + floor(cam * 0.01);
		float sh = hash(stp);
		if (sh > 0.9975 && uv.y < 0.7) col += vec3(0.9, 0.95, 1.0) * stars * (0.5 + 0.5 * sin(time * 2.0 + sh * 400.0)) * (1.0 - uv.y);
		// moon with a stepped halo
		vec2 mp = moon_pos * view - cam * 0.008;
		float md = length(sp - mp);
		float halo = clamp(1.0 - md / (moon_size * 5.0), 0.0, 1.0);
		halo = floor(halo * halo * 7.0) / 7.0;
		col += moon_col * halo * 0.28;
		if (md < moon_size) {
			float crater = vnoise((sp - mp) / 6.0 + 20.0);
			col = moon_col * (crater > 0.62 ? 0.82 : 1.0);
			if (length(sp - mp - vec2(-moon_size * 0.25, -moon_size * 0.2)) > moon_size * 1.02) col *= 0.9;
		}
		// cloud bands drifting past the moon
		float cl = fbm(vec2((sp.x + cam.x * 0.02 + time * 3.0) / 110.0, sp.y / 26.0));
		float cm = smoothstep(0.55, 0.75, cl) * smoothstep(0.75, 0.2, uv.y);
		cm = floor(cm * 4.0) / 4.0;
		col = mix(col, mix(sky_mid, fog_col, 0.45), cm * 0.55);
	}
	// four silhouette layers, far to near
	float base_y = view.y * horizon;
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float sc = 0.04 + fi * fi * 0.035;            // 0.04, 0.075, 0.18, 0.355
		float scy = sc * 0.5;
		vec2 p = vec2(sp.x + cam.x * sc, sp.y + (cam.y - 1500.0) * scy);
		float cw = 34.0 + fi * 22.0;
		float maxh = 70.0 + fi * 55.0;
		float by = base_y + fi * 34.0;
		float lit;
		float s;
		if (cavern > 0.5) {
			// hanging and rising rock teeth
			float nx = p.x / (cw * 0.9);
			float up_t = fbm(vec2(nx, fi * 3.0)) * maxh * 1.3 + (hash1(floor(p.x / 9.0) + fi * 9.0) > 0.8 ? maxh * 0.25 : 0.0);
			float dn_t = fbm(vec2(nx + 40.0, fi * 5.0)) * maxh * 1.1;
			s = (p.y < up_t - 30.0 + fi * 14.0 || p.y > view.y - dn_t + 40.0 - fi * 10.0 + (by - base_y) * 0.2) ? 1.0 : 0.0;
			lit = 0.0;
			// glowing spores
			if (s > 0.5 && hash(floor(p / 3.0) + fi) > 0.992) lit = 1.0;
		} else {
			s = skyline(p, fi, cw, by, maxh, lit);
		}
		float depth = (fi + 1.0) / 4.0;
		vec3 lc = mix(mix(sky_low, fog_col, 0.5), near_col, depth * depth);
		lc = mix(lc, fog_col, clamp((sp.y - (by - maxh)) / (maxh * 2.2), 0.0, 1.0) * (1.0 - depth) * 0.6);
		if (s > 0.5) {
			col = lc;
			if (lit > 0.5) col = mix(lc, window_col, 0.35 + 0.65 * depth);
			else if (lit < -0.5) col = lc * 0.8;
		}
		// fog between layers
		float fg = fbm(vec2((sp.x + cam.x * sc * 1.2 + time * (4.0 + fi * 3.0)) / 150.0, sp.y / 40.0 + fi * 3.0));
		float fa = smoothstep(by - 20.0, by + 70.0, sp.y + (fg - 0.5) * 60.0) * (0.34 - depth * 0.14);
		fa = floor(fa * 9.0) / 9.0;
		col = mix(col, fog_col, fa);
	}
	if (glow_low > 0.0) {
		float g = smoothstep(0.35, 1.0, uv.y + (fbm(vec2(sp.x / 90.0 + time * 0.2, time * 0.15)) - 0.5) * 0.2);
		col += glow_col * floor(g * g * 6.0) / 6.0 * glow_low;
	}
	COLOR = vec4(col, 1.0);
}
