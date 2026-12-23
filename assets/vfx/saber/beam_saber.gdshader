shader_type spatial;
// MEL-001 beam saber: light around a line segment, not a lit cylinder. Each pixel takes the closest distance between
// its view ray and the blade axis, so there is no outline from any angle, end-on included. Blade runs along local -Z.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(1.0, 0.45, 0.9);
uniform float len = 15.0;      // m, current length (grows on ignition)
uniform float start = 1.2;     // m, emitter
uniform float core = 0.13;     // m, white-hot thread
uniform float body = 0.42;     // m, plasma
uniform float reach = 1.7;     // m, where the halo ends (= half the hull box)
uniform float power = 1.0;
uniform float seed = 0.0;

varying vec3 at;
varying vec3 eye;
varying flat float shiver;

float hash(float n) { return fract(sin(n * 127.1 + seed) * 43758.5453); }
float noise(float x) {
	float i = floor(x), f = fract(x);
	return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void vertex() {
	at = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	shiver = 0.92 + 0.08 * noise(TIME * 43.0);
}

void fragment() {
	vec3 d = normalize(at - eye);
	// closest point of the view ray to the axis, s = metres from the grip
	float dz = -d.z;
	float along = -eye.z;
	vec2 dp = d.xy;
	float flat_len = max(dot(dp, dp), 1e-5);
	float t = max(-dot(eye.xy, dp) / flat_len, 0.0);
	float s = clamp(along + dz * t, start, max(len, start));
	vec3 on = vec3(0.0, 0.0, -s);
	t = max(dot(on - eye, d), 0.0);
	float r = length(eye + d * t - on);

	if (r > reach) discard; // corners of the hull

	float k = clamp((s - start) / max(len - start, 0.01), 0.0, 1.0);
	// thick at the emitter, thinning to a point; the plasma streams outwards and shivers
	float taper = mix(1.0, 0.72, k) * (1.0 - smoothstep(0.7, 1.0, k) * 0.8);
	float flow = noise(s * 0.45 - TIME * 17.0) * 0.7 + noise(s * 1.2 - TIME * 36.0) * 0.3;
	float px = length(on - eye) * abs(dFdx(SCREEN_UV.x)) * 0.9; // stay about a pixel wide far away
	float rc = max(core * taper, px);
	float rb = max(body * taper * (0.86 + 0.26 * flow), px * 2.0);

	float hot = exp(-pow(r / rc, 2.0));
	float plasma = exp(-pow(r / rb, 2.0));
	float halo = 1.0 / (1.0 + pow(r / (rb * 1.15), 2.0));
	halo *= pow(clamp(1.0 - r / reach, 0.0, 1.0), 1.1); // same light as reach 2.2 / 1.6, a quarter less screen
	float fade = mix(1.0, 0.55, smoothstep(0.7, 1.0, k)) * shiver * power;
	vec3 pale = mix(tint, vec3(1.0), 0.82);
	ALBEDO = (pale * hot * 2.6 + tint * plasma * (1.0 + 0.45 * flow) + tint * halo * 0.42) * fade;
	ALPHA = 1.0;
}
