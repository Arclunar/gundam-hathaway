// Missile exhaust plume (R7-A). One quad, billboarded around the missile's +Z axis (the plume direction):
// UV.y 0 = nozzle -> 1 = tip, UV.x across. Node scale: x = plume radius, z = plume length.
// Soft gaussian body + hot core near the nozzle, ragged flickering edge, additive.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform vec3 color_core : source_color = vec3(1.0, 0.99, 0.9);
uniform vec3 color_near : source_color = vec3(1.0, 0.92, 0.45);
uniform vec3 color_far : source_color = vec3(1.0, 0.55, 0.08);
uniform float energy = 1.15;
instance uniform float seed = 0.0;
instance uniform float strength = 1.0;  // phase brightness (ignition pop / boost / cruise), set by missile_exhaust.gd

float hash(float x) { return fract(sin(x * 91.17) * 43758.55); }
float vnoise(float x) { float i = floor(x); return mix(hash(i), hash(i + 1.0), smoothstep(0.0, 1.0, fract(x))); }

void vertex() {
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 axis_v = (MODEL_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	float len = length(axis_v);
	vec3 axis = axis_v / max(len, 1e-5);
	float radius = length((MODEL_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - origin;
	vec3 side = cross(axis, to_cam);
	side = length(side) > 1e-4 ? normalize(side) : INV_VIEW_MATRIX[0].xyz;  // head-on: any screen axis
	// Nozzle bulb: start slightly ahead of the nozzle so the hot spot isn't clipped by the quad edge.
	vec3 world = origin + axis * mix(-0.08 * len, len, UV.y) + side * (UV.x - 0.5) * 2.0 * radius;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
}

void fragment() {
	float y = clamp(UV.y * 1.08 - 0.08, 0.0, 1.0);         // 0 at the nozzle
	float x = (UV.x - 0.5) * 2.0;
	float t = TIME * 26.0 + seed * 31.0;
	float flick = 0.8 + 0.2 * vnoise(t);
	float ragged = 1.0 + 0.22 * (vnoise(y * 9.0 - TIME * 34.0 + seed * 7.0) - 0.5) * 2.0 * y;
	float w = mix(0.62, 0.12, pow(y, 0.8)) * ragged;          // width profile, narrowing to the tip
	float body = exp(-pow(x / w, 2.0) * 2.2) * pow(1.0 - y, 1.7);
	float core = exp(-pow(x / (w * 0.38), 2.0) * 2.5) * pow(1.0 - y, 4.0);
	float bulb = exp(-(x * x + pow(UV.y * 1.08 - 0.08, 2.0) * 40.0) * 3.0);
	vec3 col = mix(color_far, color_near, pow(1.0 - y, 1.5)) * body + color_core * (core * 0.9 + bulb * 0.35);
	ALBEDO = col * energy * flick * strength;
}
