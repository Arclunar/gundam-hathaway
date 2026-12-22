shader_type spatial;
// Trees and palms of the coastal city: alpha-tested leaf cards, normals from the crown, wind, lamp light from below.
render_mode cull_disabled, depth_draw_opaque;
uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
uniform float wind = 1.0;
uniform float power = 1.0;
varying float hgt;
void vertex() {
	hgt = VERTEX.y;
	float t = TIME + float(INSTANCE_ID) * 1.7;
	float bend = pow(max(VERTEX.y, 0.0) * 0.1, 1.6) * wind;
	VERTEX.x += bend * (0.35 * sin(t * 1.3) + 0.25) + COLOR.a * 0.06 * sin(t * 6.0 + VERTEX.z * 3.0 + VERTEX.y * 2.0);
	VERTEX.z += bend * 0.2 * sin(t * 1.7 + 1.0) + COLOR.a * 0.06 * cos(t * 5.0 + VERTEX.x * 3.0);
}
void fragment() {
	vec4 t = COLOR.a > 0.5 ? texture(leaves, UV) : vec4(1.0);
	float lod = textureQueryLod(leaves, UV).x;
	if (t.a * (1.0 + max(lod, 0.0) * 0.28) < 0.45) discard;
	ALBEDO = t.rgb * COLOR.rgb;
	ROUGHNESS = COLOR.a > 0.5 ? 0.7 : 0.9;
	SPECULAR = 0.15;
	BACKLIGHT = ALBEDO * 0.5 * step(0.5, COLOR.a);
	EMISSION = ALBEDO * vec3(1.0, 0.56, 0.24) * power * 0.42 * exp(-abs(hgt - 5.0) * 0.28);
}
