// ART-004 Xi beam rifle - beam body. DRAFT: NOT VERIFIED IN GODOT (written by 美术师, no engine run).
// Mesh: QuadMesh size (1,1), center_offset (0,0.5,0)  -> local VERTEX.x in [-0.5,0.5] (width),
//       VERTEX.y in [0,1] (along the beam, 0 = muzzle). Node basis: origin = muzzle,
//       Y axis = beam direction (unit length; length comes from `length_m`). Billboarding around
//       the beam axis is done here, so one quad per shot replaces the 16-segment CylinderMesh.
// Visual only: projectile logic, sweep and hit radius are untouched.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 core_color : source_color = vec4(1.0, 0.91, 1.0, 1.0);    // #FFE8FF
uniform vec4 halo_color : source_color = vec4(1.0, 0.3, 0.85, 1.0);      // #FF4DD9 v3: more saturated so the colour band survives next to the white core
uniform float core_energy = 5.0;       // v3: was 12 - at 12 the core clipped into a hard white slab
uniform float halo_energy = 2.6;       // v3.1: was 2 (v3), colour band read weak in game
uniform float core_frac = 0.45;        // v3: film core is ~40% of the visible glow width
uniform float glow_spread = 3.5;       // v3.1: was 2.4 - room for the long film bloom tail
uniform float glow_tight = 12.0;       // v3.1: colour band (absolute width ~1.3x v3)
uniform vec4 bloom_color : source_color = vec4(0.62, 0.5, 1.0, 1.0);  // v3.2: #9E80FF outer tint (放大对象特效: pink -> blue-violet edge)
uniform float bloom_level = 0.5;       // v3.1: was 0.35 - faint wide tail (film)
uniform float tip_taper_m = 6.0;
uniform float root_fade_m = 1.5;
uniform float min_core_px = 3.0;      // v2b: core never thinner than 3 px (it aliased into dots at 700 m)
uniform float min_halo_px = 9.0;
uniform float base_width_m = 4.4;     // v3.5: xi_beam.gd WIDTH (uncharged)
uniform float charge_cap_mult = 1.6;  // v3.5: full charge may widen the screen cap to 16% H
uniform float max_width_frac = 0.10;  // v3.3: drawn strip never wider than 10% of screen height (1P near segment was a 25% wedge)      // v2b: halo never thinner than 9 px

instance uniform float age = 0.0;        // s since the beam appeared (charge excluded)
instance uniform float hold = 0.11;      // s at full strength
instance uniform float fade = 0.45;      // s of afterglow (v2b: was 0.38, invisible in game)
instance uniform float length_m = 1500.0;
instance uniform float width_m = 4.4;    // halo diameter during the flash

varying float v_along;
varying float v_fade;
varying float v_core;

void vertex() {
	float k = clamp((age - hold) / max(fade, 0.001), 0.0, 1.0);
	float ease_out = 1.0 - pow(1.0 - k, 3.0);
	v_fade = pow(1.0 - k, 1.5);                               // v2b: slower than ease-out cubic so the afterglow is seen
	v_along = VERTEX.y;

	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(MODEL_MATRIX[1].xyz);
	vec3 p_axis = origin + axis * VERTEX.y * length_m;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 side = normalize(cross(axis, p_axis - cam));
	// v3.4: measure the real on-screen size of 1 m along `side` by projecting two points
	// (the P11/VIEWPORT_SIZE estimate read ~2.2x too small in game). h_per_m = fraction of screen height per metre.
	mat4 vp = PROJECTION_MATRIX * VIEW_MATRIX;
	vec4 c0 = vp * vec4(p_axis, 1.0);
	vec4 c1 = vp * vec4(p_axis + side, 1.0);
	vec2 d_ndc = c1.xy / max(c1.w, 1e-4) - c0.xy / max(c0.w, 1e-4);
	float h_per_m = max(length(d_ndc * 0.5 * VIEWPORT_SIZE) / VIEWPORT_SIZE.y, 1e-6);
	float m_per_px = 1.0 / (h_per_m * VIEWPORT_SIZE.y);
	float width = max(width_m * (1.0 + 0.6 * ease_out), min_halo_px * m_per_px) * glow_spread;
	// v3.5: the cap scales with the D7 charge width (x2.5 at full) up to charge_cap_mult, else charge reads as a normal shot
	width = min(width, max_width_frac * clamp(width_m / base_width_m, 1.0, charge_cap_mult) / h_per_m);
	float core_m = max(width_m * core_frac, min_core_px * m_per_px) * pow(1.0 - k, 2.0);
	v_core = clamp(core_m / width, 0.02, 0.4);                   // core collapses first
	vec3 world = p_axis + side * VERTEX.x * width;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float d = abs(UV.x * 2.0 - 1.0);                        // 0 centre .. 1 edge
	// v3 (user: 2D flat, hard edge -> film 绿色光束): continuous falloff, no cel bands, no hard cutoff.
	float core = exp(-(d * d) / max(v_core * v_core, 1e-5) * 1.5);   // gaussian: white bleeds into colour
	float halo = exp(-d * d * glow_tight);
	float edge = (1.0 - d) * (1.0 - d);                       // v3.2: tail reaches exactly 0 at the quad border (no cut line)
	float bloom = bloom_level * exp(-d * 2.5) * edge;
	float tip = 1.0 - smoothstep(1.0 - tip_taper_m / length_m, 1.0, v_along);
	float root = smoothstep(0.0, root_fade_m / length_m, v_along);
	// faint shimmer only in the afterglow (cheap, no texture)
	float shimmer = 1.0 - 0.15 * (1.0 - v_fade) * (0.5 + 0.5 * sin(v_along * length_m * 0.08 - TIME * 40.0));
	vec3 c = core_color.rgb * core * core_energy + halo_color.rgb * halo * halo_energy + bloom_color.rgb * bloom * halo_energy; // additive: white core over the colour glow
	ALBEDO = c * tip * root * v_fade * shimmer;
}
