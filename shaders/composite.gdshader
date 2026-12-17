shader_type canvas_item;
render_mode unshaded;
// Final image: sharp-bilinear upscale of the low-res world with sub-pixel camera scroll, then bloom from the bright
// parts, a colour grade, vignette, screen flash and the red edge shown while the hero is hurt.
uniform sampler2D game : filter_linear, repeat_disable;
uniform vec2 frac_px = vec2(0.0);
uniform vec2 game_size = vec2(642.0, 362.0);
uniform vec2 view_size = vec2(640.0, 360.0);
uniform float bloom = 0.55;
uniform float vignette = 0.42;
uniform vec4 flash : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float hurt = 0.0;
uniform float low_hp = 0.0;
uniform float fade = 0.0;          // 1 = black
uniform float desat = 0.0;
uniform vec3 grade_lift = vec3(0.0);
uniform float time = 0.0;
uniform float exposure = 1.18;
uniform float gamma = 0.84;

vec3 samp(vec2 tp) {    // tp in game texels
	vec2 scale = vec2(textureSize(game, 0)) / game_size;
	vec2 texel = tp;
	vec2 f = fract(texel);
	vec2 px_scale = max(vec2(1.0), floor(1.0 / max(fwidth(texel), vec2(0.0001))));
	vec2 uvf = clamp(f * px_scale, vec2(0.0), vec2(0.5)) + clamp((f - 1.0) * px_scale + 0.5, vec2(0.0), vec2(0.5));
	return texture(game, (floor(texel) + uvf) / game_size * scale).rgb;
}
vec3 bright(vec2 tp) {
	vec3 c = texture(game, tp / game_size).rgb;
	float l = max(c.r, max(c.g, c.b));
	return c * smoothstep(0.55, 1.0, l);
}
void fragment() {
	vec2 tp = UV * view_size + vec2(1.0) + frac_px;
	vec3 col = samp(tp);
	// bloom: two rings of taps around the pixel
	vec3 b = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.7853982;
		vec2 d = vec2(cos(a), sin(a));
		b += bright(tp + d * 2.5) * 0.09;
		b += bright(tp + d * 6.0) * 0.055;
		b += bright(tp + d * 11.0) * 0.03;
	}
	col += b * bloom;
	col = clamp(pow(max(col, vec3(0.0)) * exposure, vec3(gamma)), vec3(0.0), vec3(1.0));
	// grade: gentle S-curve and lifted shadows tinted by the biome
	col = col * col * (3.0 - 2.0 * col) * 0.35 + col * 0.65;
	col += grade_lift * (1.0 - col);
	float g = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(g), desat);
	// vignette
	vec2 q = UV - 0.5;
	float v = smoothstep(0.35, 0.95, length(q * vec2(1.0, 0.8)) * 1.35);
	col *= 1.0 - v * vignette;
	// hurt edge and low-health pulse
	float edge = smoothstep(0.25, 0.75, length(q * vec2(1.0, 0.85)));
	float pulse = low_hp * (0.35 + 0.25 * sin(time * 5.0));
	col = mix(col, vec3(0.75, 0.05, 0.08), clamp(edge * (hurt * 0.75 + pulse), 0.0, 0.8));
	col = mix(col, flash.rgb, flash.a);
	col *= 1.0 - fade;
	COLOR = vec4(col, 1.0);
}
