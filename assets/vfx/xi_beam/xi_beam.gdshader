// ART-004 beam body and near-field pulse on the shared Simulation quad.
// Mesh: QuadMesh size (1,1), center_offset (0,0.5,0)  -> local VERTEX.x in [-0.5,0.5] (width),
//       VERTEX.y in [0,1] (along the beam, 0 = muzzle). Node basis: origin = muzzle,
//       Y axis = beam direction (unit length; length comes from `length_m`). Billboarding around
//       the beam axis is done here, so one quad per shot replaces the 16-segment CylinderMesh.
// Visual only: projectile logic, sweep and hit radius are untouched.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 core_color : source_color = vec4(0.91, 1.0, 0.93, 1.0);    // #E8FFED R7-F green: film core clips to white with a mint fringe (#BDFBE6)
uniform vec4 halo_color : source_color = vec4(0.22, 0.95, 0.40, 1.0);     // #38F266 R7-F: film halo #4FF27B..#32DB5D, a touch more saturated to survive the white core
uniform float core_energy = 5.0;       // v3: was 12 - at 12 the core clipped into a hard white slab
uniform float halo_energy = 2.6;       // v3.1: was 2 (v3), colour band read weak in game
uniform float core_frac = 0.45;        // v3: film core is ~40% of the visible glow width
uniform float glow_spread = 3.5;       // v3.1: was 2.4 - room for the long film bloom tail
uniform float glow_tight = 12.0;       // v3.1: colour band (absolute width ~1.3x v3)
uniform vec4 bloom_color : source_color = vec4(0.08, 0.62, 0.27, 1.0);  // #149E45 R7-F: film outer bloom #149F38 -> #0F6931 (deep green, slight teal)
uniform float bloom_level = 0.5;       // v3.1: was 0.35 - faint wide tail (film)
uniform float tip_taper_m = 6.0;
uniform float root_fade_m = 1.5;
uniform float min_core_px = 3.0;      // v2b: core never thinner than 3 px (it aliased into dots at 700 m)
uniform float min_halo_px = 9.0;
uniform float base_width_m = 4.4;     // v3.5: xi_beam.gd WIDTH (uncharged)
uniform float charge_cap_mult = 2.5;  // E11: was 1.6 (16% H) -> full charge read only ~1.6x in 1P; now the cap scales with the whole x2.5
uniform float max_width_frac = 0.10;  // v3.3: drawn strip never wider than 10% of screen height (1P near segment was a 25% wedge)      // v2b: halo never thinner than 9 px

instance uniform float age = 0.0;        // s since the beam appeared (charge excluded)
instance uniform float hold = 0.11;      // s at full strength
instance uniform float fade = 0.45;      // s of afterglow (v2b: was 0.38, invisible in game)
instance uniform float length_m = 1500.0;
instance uniform float width_m = 4.4;    // halo diameter during the flash

// Only the initial pulse widens, never the persistent stream or cockpit view.
instance uniform float flash_gain = 0.0;
instance uniform float visual_width_scale = 1.0;
varying float v_pulse;
varying float v_along;
varying float v_fade;
varying float v_core;
varying float v_off;   // E4: metres from the axis (exact along any triangle edge)
varying float v_w;     // E4: local strip width; v_off / v_w replaces UV.x so the two triangles of a tapered segment agree

void vertex() {
	float k = clamp((age - hold) / max(fade, 0.001), 0.0, 1.0);
	float ease_out = 1.0 - pow(1.0 - k, 3.0);
	v_fade = pow(1.0 - k, 1.5);                               // v2b: slower than ease-out cubic so the afterglow is seen
	// E4: the quad is subdivided along its length (xi_beam.gd) and spaced cubically so segments are dense
	// near the muzzle. One 4-vertex trapezoid split into two triangles bent the centreline (>17 px kink).
	float t = VERTEX.y * VERTEX.y * VERTEX.y;
	v_along = t;

	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(MODEL_MATRIX[1].xyz);
	vec3 p_axis = origin + axis * t * length_m;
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
	float charge_k = clamp(width_m / base_width_m, 1.0, charge_cap_mult); // E11: 1 normal .. 2.5 full charge
	// E11: pixel floors scale with charge too (at 500 m the normal shot sat on the 9 px floor -> charge only 1.9x)
	float width = max(width_m * (1.0 + 0.6 * ease_out), min_halo_px * charge_k * m_per_px) * glow_spread;
	// v3.5: the cap scales with the D7 charge width (x2.5 at full) up to charge_cap_mult, else charge reads as a normal shot
	float metres = t * length_m;
	float pulse_time = smoothstep(0.016, 0.064, age) * (1.0 - smoothstep(0.096, 0.166, age));
	float flare = smoothstep(0.4, 4.6, metres) * (1.0 - smoothstep(12., 37., metres));
	v_pulse = flash_gain * pulse_time * flare * (1.0 - smoothstep(65., 210., distance(origin,cam)));
	width = min(width, max_width_frac * charge_k / h_per_m);
	width += v_pulse * min(0.18 / h_per_m, width_m * 1.1);
	float core_m = max(width_m * core_frac, min_core_px * charge_k * m_per_px) * pow(1.0 - k, 2.0);
	v_core = clamp(core_m / width, 0.02, 0.4);                   // core collapses first
	v_core = mix(v_core, 0.40, v_pulse);
	// Scale the full profile after screen-space limits and the initial pulse.
	width *= visual_width_scale;
	v_off = VERTEX.x * width;
	v_w = width;
	vec3 world = p_axis + side * VERTEX.x * width;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float d = clamp(abs(v_off / max(v_w, 1e-4)) * 2.0, 0.0, 1.0); // 0 centre .. 1 edge (E4: not UV.x, see v_off)
	// v3 (user: 2D flat, hard edge -> film 绿色光束): continuous falloff, no cel bands, no hard cutoff.
	// E4: a 6 m taper on a 600-3000 m beam was sub-pixel -> the end read as a hard cut at the reticle.
	// Taper over >= 4% of the length (<= 150 m) and narrow the profile with it, not only the alpha.
	float tip_len = clamp(0.04 * length_m, tip_taper_m, 150.0);
	float tip = 1.0 - smoothstep(1.0 - tip_len / length_m, 1.0, v_along);
	d = clamp(d / max(tip, 0.2), 0.0, 1.0);
	// Short, unequal filaments peel away from the main pulse. Everything
	// uses the beam's own axis, so it works from either side of the hull.
	float hot = d;
	float strand = 0.0;
	if (v_pulse > 0.001) {
		float m = v_along * length_m;
		float x = v_off * 2.0 / max(v_w, 1e-4);
		float fringe = 0.013*sin(m*1.6 + x*3.3 + age*57.) + 0.006*sin(m*3.1 - age*81.);
		hot = max(0.0, d - v_pulse * fringe);
		float upper = x - 0.42 - 0.018*m + 0.018*sin(m*1.4);
		float lower = x + 0.49 + 0.016*m;
		strand = v_pulse * (exp(-upper*upper*290.) * (1.0-smoothstep(9.0,16.0,m))
			+ 0.76*exp(-lower*lower*450.) * (1.0-smoothstep(6.0,11.0,m)));
	}
	float core = exp(-(hot * hot) / max(v_core * v_core, 1e-5) * 1.5);   // gaussian: white bleeds into colour
	core = mix(core, 1.0 - smoothstep(0.25, 0.34, hot), 0.93*v_pulse);
	float halo = exp(-d * d * mix(glow_tight,6.4,v_pulse));
	float edge = (1.0 - d) * (1.0 - d);                       // v3.2: tail reaches exactly 0 at the quad border (no cut line)
	float bloom = bloom_level * exp(-d * 2.5) * edge;
	float root = smoothstep(0.0, root_fade_m / length_m, v_along);
	// faint shimmer only in the afterglow (cheap, no texture)
	float shimmer = 1.0 - 0.15 * (1.0 - v_fade) * (0.5 + 0.5 * sin(v_along * length_m * 0.08 - TIME * 40.0));
	vec3 c = core_color.rgb * core * core_energy + halo_color.rgb * halo * halo_energy + bloom_color.rgb * bloom * halo_energy; // additive: white core over the colour glow
	c += strand * (2.3*core_color.rgb + halo_color.rgb);
	ALBEDO = c * tip * root * v_fade * shimmer;
}
