shader_type spatial;
// White-hot matter thrown out of the cut: a ragged blob with a hard bright edge that is eaten away into orange scraps.
// MultiMesh instance: scale x / y = width / length, custom = (angle on screen, age 0..1, seed, roundness 0..1), colour = tint.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
varying flat vec4 data;
varying flat vec4 tint;

float hash(vec2 p) { p = fract(p * vec2(0.1031, 0.1030) + 0.33); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	data = INSTANCE_CUSTOM; tint = COLOR;
	vec2 q = VERTEX.xy * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	float s = sin(data.x); float c = cos(data.x);
	VERTEX = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz + vec3(q.x * c + q.y * s, -q.x * s + q.y * c, 0.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0; float age = data.y; float r = length(p);
	vec2 k = p * 1.6 + vec2(data.z * 61.0, data.z * 37.0 + age * 1.2);
	float n = noise(k * 1.4) * 0.65 + noise(k * 3.6) * 0.35;
	float v = 0.62 - r + (n - 0.5) * mix(1.25, 0.45, data.w) - age * age * 0.75;
	float core = smoothstep(0.0, 0.05, v);
	float rim = smoothstep(-0.14, 0.0, v) * (1.0 - core);
	float hollow = mix(1.0, 1.0 - smoothstep(0.06, 0.2, v), smoothstep(0.35, 0.8, age)); // burns out from the middle
	vec3 hot = mix(vec3(1.9, 1.6, 1.05), vec3(1.5, 0.4, 0.04), smoothstep(0.2, 0.85, age));
	ALBEDO = (core * hollow * hot + rim * vec3(1.6, 0.5, 0.05)) * tint.rgb * (1.0 - smoothstep(0.93, 1.0, r));
}
