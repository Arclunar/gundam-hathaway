shader_type spatial;
// Light scattered by the rain around a street lamp head: one additive card per lamp, turned to the camera.
render_mode blend_add, unshaded, fog_disabled, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://shaders/immersive_city_plan.gdshaderinc"
uniform float power = 1.0;
varying float fade;
void vertex() {
	vec3 head = (MODEL_MATRIX * vec4(3.05, 9.0, 0.0, 1.0)).xyz;
	vec3 v = (VIEW_MATRIX * vec4(head, 1.0)).xyz;
	float d = length(v);
	float size = 5.5 + d * 0.006; // keeps far lamps from shrinking to nothing
	fade = (1.0 - state_at(head.xz).g) * smoothstep(3.0, 14.0, d) * exp(-d * 0.0016);
	POSITION = PROJECTION_MATRIX * vec4(v + vec3(VERTEX.xy * size, min(1.0, d * 0.1)), 1.0);
}
void fragment() {
	float g = pow(max(1.0 - length(UV - 0.5) * 2.0, 0.0), 2.4);
	ALBEDO = vec3(1.0, 0.56, 0.24) * (g * 0.16 + pow(g, 7.0) * 2.2) * fade * power;
}
