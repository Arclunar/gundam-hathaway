shader_type spatial;
// Distant stand-in of a city building (assets/models/coastal_city/far/, tools/bake_city_far.gd): one opaque pass,
// baked average colour + the same night windows as the near model.
#include "res://shaders/immersive_city_light.gdshaderinc"
uniform vec3 wall_gain = vec3(1.0); // = the near model's detail x WALL_GAIN (immersive_city.gd)
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	ALBEDO = COLOR.rgb * wall_gain;
	ROUGHNESS = 0.7;
	EMISSION = city_light(wpos, normalize(wnrm), normalize(wpos - CAMERA_POSITION_WORLD), TIME);
}
