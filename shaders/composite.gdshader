shader_type canvas_item;
// Final composite: shows the low-res world with sub-pixel camera scroll and sharp-bilinear scaling.
uniform sampler2D game : filter_linear, repeat_disable;
uniform vec2 game_size = vec2(642.0, 362.0);
uniform vec2 view_size = vec2(640.0, 360.0);
uniform vec2 frac_px = vec2(0.0);
void fragment() {
	vec2 tp = UV * view_size + vec2(1.0) + frac_px;
	vec2 fw = max(fwidth(tp), vec2(0.0001));
	vec2 fp = fract(tp);
	vec2 texel = floor(tp) + clamp(fp / fw, 0.0, 0.5) + clamp((fp - 1.0) / fw + 0.5, 0.0, 0.5);
	COLOR = vec4(texture(game, texel / game_size).rgb, 1.0);
}
