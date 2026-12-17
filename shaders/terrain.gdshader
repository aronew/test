shader_type canvas_item;
render_mode unshaded;
// First-pass terrain: reads the collision mask (one texel per cell). Replaced by the full material later.
uniform sampler2D mask : filter_nearest, repeat_disable;
uniform vec2 grid = vec2(64.0, 32.0);
varying vec2 wpx;
void vertex() { wpx = VERTEX; }
float cell(vec2 c) {
	if (c.x < 0.0 || c.y < 0.0 || c.x >= grid.x || c.y >= grid.y) return 1.0;
	return floor(texelFetch(mask, ivec2(c), 0).r * 255.0 + 0.5);
}
void fragment() {
	vec2 px = floor(wpx);
	vec2 c = floor(px / 24.0);
	vec2 f = px - c * 24.0;
	float t = cell(c);
	vec4 col = vec4(0.0);
	if (t == 1.0 || t == 6.0) {
		float up = cell(c + vec2(0.0, -1.0));
		col = vec4(0.10, 0.11, 0.16, 1.0);
		if (up != 1.0 && up != 4.0 && f.y < 3.0) col = vec4(0.42, 0.45, 0.55, 1.0);
	} else if (t == 2.0) {
		if (f.y < 5.0) col = vec4(0.55, 0.40, 0.25, 1.0);
	} else if (t == 3.0) {
		if (f.x < 3.0 || f.x > 20.0 || mod(f.y, 8.0) < 2.0) col = vec4(0.6, 0.5, 0.3, 1.0);
	} else if (t == 5.0) {
		col = vec4(0.25, 0.2, 0.3, 0.35);
	}
	COLOR = col;
}
