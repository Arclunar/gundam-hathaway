shader_type spatial;
// Overlay on the hull of a suit cut by a saber: the gash opens in jagged white-hot gaps, the armour round it is lit red from
// inside. Positions are in the frame of the cut: x along the stroke, y across it, z towards the attacker (metres).
render_mode unshaded, blend_premul_alpha, depth_draw_never, shadows_disabled, fog_disabled;
uniform mat4 to_cut;
uniform float half_len = 6.0;
uniform float height = 21.0;
uniform float heat = 0.0; // red glow and gaps, 0..1
uniform float seam = 0.0; // the thin line right after the blade, 0..1
uniform float time = 0.0;
varying vec3 at;

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() { at = (to_cut * (MODEL_MATRIX * vec4(VERTEX, 1.0))).xyz; }

void fragment() {
	float u = height / 21.0;
	vec3 p = at / u;
	float len = half_len / u;
	float taper = 1.0 - smoothstep(0.75, 1.1, abs(p.x) / len);
	float jag = (noise(vec3(p.x * 0.9, 3.0, p.z * 0.5)) - 0.5) * 2.4 + (noise(vec3(p.x * 2.7, 9.0, p.z * 1.4)) - 0.5) * 0.9;
	float blot = noise(vec3(p.x * 0.75 + 4.0, time * 0.7, p.z * 0.4));
	float d = abs(p.y + jag);
	float w = 1.15 * heat * smoothstep(0.42 - 0.35 * heat, 0.95, blot) * taper; // gaps here and there first, then all of it
	float gap = 1.0 - smoothstep(w * 0.8, w + 0.03, d);
	gap *= step(0.02, w);
	float rim = (1.0 - smoothstep(w, w + 0.35 + 0.3 * heat, d)) * smoothstep(0.0, 0.25, w);
	float thin = (1.0 - smoothstep(0.05, 0.28, abs(p.y + jag * 0.15))) * taper * seam;
	vec3 r = vec3(max(abs(p.x) - len * 0.45, 0.0), p.y, p.z * 0.7);
	float reach = mix(1.8, 5.2, heat);
	float red = exp(-dot(r, r) / (reach * reach)) * heat;
	red *= 0.85 + 0.15 * sin(time * 31.0) * sin(time * 19.0);
	float shade = 0.55 + 0.45 * clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0); // keeps the armour's shape in the red
	ALBEDO = red * red * shade * vec3(1.5, 0.05, 0.01) + red * vec3(0.12, 0.004, 0.0) + rim * vec3(1.3, 0.36, 0.03) + gap * vec3(1.9, 1.6, 1.05) + thin * vec3(3.0, 1.5, 0.4);
	ALPHA = clamp(red * 1.1, 0.0, 0.92); // covers the paint: red from inside, not pink
}
