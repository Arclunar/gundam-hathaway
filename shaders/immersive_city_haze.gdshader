shader_type spatial;
// 12-24 CITY-001 A4: low haze over the coastal city, lit from below by its street light (sodium orange), moonlit grey
// in a blackout. One box over the land (immersive_city.gd _build_haze), back faces drawn so it works from inside too.
// Density falls off with height (exp, scale height `scale_h`); the optical depth along the view ray is integrated
// in closed form between where the ray enters the box and the nearer of (box exit, opaque scene depth).
// Not the global fog (world_builder.gd) - that one stays as it is.
render_mode unshaded, blend_premul_alpha, cull_front, depth_draw_never, depth_test_disabled, fog_disabled, shadows_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 box_lo;
uniform vec3 box_hi;
uniform float density = 0.00022; // per metre at the ground
uniform float scale_h = 120.0;
uniform float glow = 0.08; // light the haze scatters toward the camera (premultiplied: added)...
uniform float dim = 0.3; // ...and how much of what is behind it it hides: low, the skyline is lit up, not greyed out
uniform float power = 1.0; // street electricity (set_blackout / city response)
uniform vec3 lit_col : source_color = vec3(0.8, 0.52, 0.32); // smoky, a little warm from the streets (film: dark mist, not an orange dome)
uniform vec3 dark_col : source_color = vec3(0.45, 0.55, 0.75); // moonlit, in a blackout

void fragment() {
	vec3 o = CAMERA_POSITION_WORLD;
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 d = normalize(wp - o);
	// slab test against the box
	vec3 inv = 1.0 / (mix(vec3(-1.0), vec3(1.0), step(0.0, d)) * max(abs(d), vec3(1e-5))); // no 1/0 on an axis-aligned ray
	vec3 t0 = (box_lo - o) * inv;
	vec3 t1 = (box_hi - o) * inv;
	vec3 tn = min(t0, t1);
	vec3 tf = max(t0, t1);
	float ta = max(max(max(tn.x, tn.y), tn.z), 0.0);
	float tb = min(min(tf.x, tf.y), tf.z);
	// opaque scene behind
	float z = texture(depth_tex, SCREEN_UV).x;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	tb = min(tb, length(v.xyz / v.w));
	if (tb <= ta) discard;
	// integral of density * exp(-(y - lo) / H) along the ray, closed form
	float ya = o.y + d.y * ta - box_lo.y;
	float yb = o.y + d.y * tb - box_lo.y;
	float tau = abs(d.y) > 1e-4
		? density * scale_h * (exp(-ya / scale_h) - exp(-yb / scale_h)) / d.y
		: density * exp(-ya / scale_h) * (tb - ta);
	float a = 1.0 - exp(-max(tau, 0.0));
	ALBEDO = mix(dark_col, lit_col, power) * glow * a;
	ALPHA = dim * a;
}
