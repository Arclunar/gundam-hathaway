shader_type spatial;
// 12-22 user: night windows on the downloaded building models (their textures are daytime): additive material_overlay
// on the near model. Fog is off here - an additive pass would ADD the fog colour - and faded by hand instead.
render_mode blend_add, unshaded, fog_disabled, cull_back, depth_draw_never, shadows_disabled;
#include "res://shaders/immersive_city_light.gdshaderinc"
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	ALBEDO = city_light(wpos, normalize(wnrm), normalize(wpos - CAMERA_POSITION_WORLD), TIME) * exp(-length(VERTEX) * 0.00012);
}
