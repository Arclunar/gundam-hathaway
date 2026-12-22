shader_type spatial;
// 12-21 user: lightning channel. Each segment is a camera-facing ribbon; COLOR.r = layer (1 white-hot core,
// 0 wide blue glow), COLOR.g = branch weight (side branches are fainter). UV.x runs across the ribbon.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float intensity = 0.0;
uniform vec3 core_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 glow_color : source_color = vec3(0.45, 0.55, 1.0);

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float core = COLOR.r;
	float fall = core > 0.5 ? exp(-x * x * 6.0) : exp(-x * x * 3.0) * 0.35;
	vec3 c = mix(glow_color, core_color, core);
	ALBEDO = c * fall * intensity * COLOR.g * (core > 0.5 ? 6.0 : 2.5);
}
