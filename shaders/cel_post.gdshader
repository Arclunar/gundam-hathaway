shader_type spatial;
// Toon look: brightness bands + ink outlines on everything solid (Settings.cel_shading).
//
// A quad under the camera writes clip space and covers the screen. It must be drawn FIRST of all transparent
// objects (render_priority -128, set by the two places that create it): screen_tex is copied before the transparent
// pass, so it holds no beam, flame, smoke or cloud. Drawn last (priority 100, until 2026-12-23) it painted that copy
// over all of them and they vanished. Drawn first, they come on top, untouched - and hide the outlines behind them.
//
// - The quad must not flip an axis and needs cull_disabled: the winding on screen is reversed otherwise.
// - canvas_item shaders cannot read the depth texture, hence a spatial one.
// - Bands work on luminance and scale the colour: per channel they broke hues and crushed shadows to black.
// - Sky pixels are left alone: no bands across the stars.
render_mode unshaded, blend_mix, cull_disabled, depth_test_disabled, depth_draw_never,
	shadows_disabled, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

uniform float intensity : hint_range(0.0, 1.0) = 1.0;
uniform float color_steps : hint_range(2.0, 24.0) = 6.0; // bands from black to white, in perceived brightness
uniform float posterize_mix : hint_range(0.0, 1.0) = 0.85;
uniform float saturation : hint_range(0.0, 2.0) = 1.30;
uniform float outline_width : hint_range(0.5, 4.0) = 2.0; // pixels at 1080p, scaled with the resolution
uniform float depth_edge_threshold : hint_range(0.001, 0.05) = 0.0035; // step in depth, as a share of the distance
uniform vec3 shadow_fill = vec3(0.016, 0.021, 0.038); // linear; a drawn shadow is a dark colour, not black (near things only)
uniform vec4 outline_color : source_color = vec4(0.03, 0.04, 0.07, 1.0);

// 1 near, 0 at the far plane, and proportional to 1 / distance: Godot's reversed depth as it is.
float inverse_depth(ivec2 at, ivec2 last) {
	float d = texelFetch(depth_tex, clamp(at, ivec2(0), last), 0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return 1.0 - d;
#else
	return d;
#endif
}

// 1 / distance runs straight across the screen on any flat surface, however steep: what the two neighbours predict
// for the middle is exact there, and wrong only where one surface passes in front of another. Positive = this pixel
// is the nearer one, so the line lies on the object, not on what is behind it.
float depth_edge_pair(float c, float a, float b) {
	float pred = (a + b) * 0.5;
	return (c - pred) / c;
}

void vertex() {
	POSITION = vec4(UV.x * 2.0 - 1.0, UV.y * 2.0 - 1.0, 0.0, 1.0);
}

void fragment() {
	ivec2 at = ivec2(FRAGCOORD.xy);
	ivec2 last = ivec2(VIEWPORT_SIZE) - 1;
	float d0 = inverse_depth(at, last);
	if (d0 <= 0.0000001) { discard; } // sky
	vec4 view = INV_PROJECTION_MATRIX * vec4(0.0, 0.0, texelFetch(depth_tex, at, 0).r, 1.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	view = INV_PROJECTION_MATRIX * vec4(0.0, 0.0, 1.0 - 2.0 * d0, 1.0);
#endif
	float dist = -view.z / view.w;

	int w = max(int(round(outline_width * VIEWPORT_SIZE.y / 1080.0)), 1);
	ivec2 side[4] = { ivec2(w, 0), ivec2(-w, 0), ivec2(0, w), ivec2(0, -w) };
	vec4 d;
	for (int i = 0; i < 4; i++) { d[i] = inverse_depth(at + side[i], last); }
	float depth_edge = max(depth_edge_pair(d0, d.x, d.y), depth_edge_pair(d0, d.z, d.w));
	// Far away only big steps count, or every wave crest gets a line; none at the horizon.
	float threshold = depth_edge_threshold * (1.0 + dist / 400.0);
	float edge = smoothstep(threshold, threshold * 2.5, depth_edge) * (1.0 - smoothstep(1500.0, 15000.0, dist));

	vec4 col = texelFetch(screen_tex, at, 0);
	float lum = dot(col.rgb, vec3(0.2126, 0.7152, 0.0722));
	vec3 c = col.rgb;
	if (lum > 1.0e-5) {
		// The band comes from the neighbourhood on the same surface, or fine texture turns into speckles.
		float around = lum;
		float weight = 1.0;
		for (int i = 0; i < 4; i++) {
			float same = step(abs(d[i] - d0), d0 * 0.01);
			around += dot(texelFetch(screen_tex, clamp(at + side[i], ivec2(0), last), 0).rgb, vec3(0.2126, 0.7152, 0.0722)) * same;
			weight += same;
		}
		float enc = pow(around / weight, 1.0 / 2.2);
		float level = enc * color_steps;
		float q = (floor(level) + smoothstep(0.36, 0.64, fract(level))) / color_steps;
		q = max(q, enc * 0.6); // the darkest band stays readable at night
		float glow = smoothstep(0.8, 1.6, lum); // lamps, windows and nozzles keep their light
		vec3 stepped = col.rgb * (pow(q / enc, 2.2)); // keeps the texture, moves the surface to its band
		c = mix(col.rgb, stepped, posterize_mix * intensity * (1.0 - glow));
		lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
	}
	c = max(mix(vec3(lum), c, mix(1.0, saturation, intensity)), vec3(0.0));
	c += shadow_fill * intensity * (1.0 - smoothstep(0.0, 0.05, lum)) * (1.0 - smoothstep(300.0, 900.0, dist));
	c = mix(c, min(c * 0.10, outline_color.rgb * 0.5), edge * intensity * 0.92); // min: never lighter than what it covers

	ALBEDO = c;
	ALPHA = 1.0;
}
