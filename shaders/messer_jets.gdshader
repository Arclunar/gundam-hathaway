shader_type spatial;
// Messer back thrusters: a short ray march through the exhaust, so it has depth from every angle, straight from behind
// included. Local +Z = out of the bell, metres. drive = (power, bend x, bend y, clock), set by messer_jets.gd.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

instance uniform vec4 drive;
uniform float bell = 0.36; // m, radius of the mouth
const int STEPS = 18;

varying vec3 at;
varying vec3 eye;
varying flat float len;
varying flat float wide;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	// unit box -> hull that just holds the flame, bend included
	float p = clamp(drive.x, 0.0, 1.0);
	len = 1.6 + 15.0 * p * p + 2.0 * p;
	wide = bell * (1.9 + 1.7 * p);
	vec2 off = drive.yz * len;
	vec2 lo = min(off, vec2(0.0)) - wide * 1.5;
	vec2 hi = max(off, vec2(0.0)) + wide * 1.5;
	VERTEX = vec3(mix(lo, hi, VERTEX.xy + 0.5), mix(-0.25, len, VERTEX.z + 0.5));
	at = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	vec3 d = normalize(at - eye);
	vec2 off = drive.yz * len;
	vec3 lo = vec3(min(off, vec2(0.0)) - wide * 1.5, -0.25);
	vec3 hi = vec3(max(off, vec2(0.0)) + wide * 1.5, len);
	vec3 far3 = max((lo - at) / d, (hi - at) / d);
	float span = min(far3.x, min(far3.y, far3.z));
	float step_m = span / float(STEPS);
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float power = drive.x;
	float clock = drive.w;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < STEPS; i++) {
		vec3 p = at + d * step_m * (float(i) + jitter);
		float u = clamp(p.z / len, 0.0, 1.0);
		p.xy -= off * u * u;
		// the tail whips about its own axis
		float slow = p.z * 0.32 - clock * 12.0;
		p.xy += (vec2(noise(vec3(slow, 3.1, 0.0)), noise(vec3(slow, 9.7, 0.0))) - 0.5) * wide * 1.5 * u * u;
		float r = length(p.xy);
		// leaves the bell narrow, swells, then burns out to a ragged tip
		float R = mix(bell * 0.9, wide, smoothstep(0.0, 0.3, u)) * (1.0 - 0.55 * u);
		if (r > R * 1.5 || p.z < -0.2) { continue; }
		vec3 q = vec3(p.xy * 1.5, p.z * 0.38 - clock * 21.0);
		float n = noise(q) * 0.65 + noise(q * vec3(2.3, 2.3, 2.1) + 7.0) * 0.35;
		float rag = r / R + (n - 0.5) * mix(0.3, 3.4, u);
		float body = smoothstep(1.0, 0.15, rag) * pow(1.0 - u, 1.1) * mix(1.0, 1.5 * smoothstep(0.3, 0.62, n), smoothstep(0.25, 0.75, u)); // torn into tongues
		float core = exp(-pow(r / (R * 0.36), 2.0)) * (1.0 - smoothstep(0.05, 0.5, u + (n - 0.5) * 0.5));
		// shock diamonds: knots along the axis, tighter as they fade
		float knot = pow(0.5 + 0.5 * cos(p.z * TAU / (wide * 2.3) - 0.6), 3.0) * exp(-6.0 * u) * exp(-pow(r / (R * 0.24), 2.0));
		vec3 fire = mix(vec3(1.55, 0.58, 0.13), vec3(0.62, 0.085, 0.015), smoothstep(0.1, 0.8, u + (0.5 - n) * 0.5));
		sum += (fire * body * 1.05 + vec3(2.5, 1.95, 1.2) * core + vec3(3.4, 3.0, 2.5) * knot * (0.35 + power)
			+ vec3(0.16, 0.34, 1.0) * exp(-pow((r / R - 0.75) * 4.0, 2.0)) * exp(-u * 16.0)) * step_m;
	}
	// per metre of flame passed; the same light whatever the suit's distance
	float flicker = 0.93 + 0.07 * sin(clock * 61.0) * sin(clock * 37.0);
	vec3 c = sum / (wide * 1.1) * flicker * mix(0.55, 1.15, power);
	ALBEDO = min(c, vec3(7.0)) * smoothstep(0.6, 3.0, -VERTEX.z);
	ALPHA = 1.0;
}
