shader_type canvas_item;
render_mode unshaded, blend_add;
// Low ground mist: drifting noise that thins towards the top and the ends of its strip.
uniform vec4 tint : source_color = vec4(0.4, 0.5, 0.8, 0.1);
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }
void fragment() {
	vec2 q = floor(wp) / 30.0;
	float n = vnoise(vec2(q.x * 1.3 + TIME * 0.12, q.y * 2.0)) * 0.6 + vnoise(vec2(q.x * 2.9 - TIME * 0.2, q.y * 4.0 + 7.0)) * 0.4;
	float edge = smoothstep(0.0, 0.6, UV.x) ;
	float fall = smoothstep(0.0, 1.0, UV.y);
	float a = n * fall * fall * edge;
	a = floor(a * 6.0) / 6.0;
	COLOR = vec4(tint.rgb, a * tint.a * 4.0);
}
