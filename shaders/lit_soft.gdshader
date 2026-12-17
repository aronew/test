shader_type canvas_item;
// Sprites and characters without normal maps take every light at full strength, which washes them out next to
// a torch. This scales each light's contribution so they stay readable while still warming near a flame.
uniform float gain = 0.4;
void light() {
	LIGHT = vec4(LIGHT_COLOR.rgb * COLOR.rgb * LIGHT_ENERGY * gain, LIGHT_COLOR.a);
}
