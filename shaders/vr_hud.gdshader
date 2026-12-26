shader_type spatial;
// VR: the flat game's whole 2D picture (root viewport, transparent) hung in front of the pilot. It is placed at
// infinity along the gameplay camera's frustum, so markers stay on their targets for both eyes, but takes the depth
// of the panoramic screen: over everything outside, behind the console. The readout blocks at the sides are cut out of
// it and shown on small panels of their own that face the pilot (placed).
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform sampler2D picture : filter_linear, repeat_disable; // sRGB values, premultiplied
uniform vec2 half_tan = vec2(1.2, 0.67);
uniform float depth_ratio = 0.02; // camera near / distance it is occluded at (reversed Z)
uniform bool placed = false; // an ordinary quad in space showing only this part of the picture:
uniform vec4 part = vec4(0.0, 0.0, 1.0, 1.0); // left, top, width, height
uniform vec4 cuts[5]; // parts left out of the main picture

void vertex() {
	const float FAR = 1000.0;
	if (placed) {
		UV = part.xy + UV * part.zw;
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	} else {
		vec4 p = PROJECTION_MATRIX * VIEW_MATRIX * MODEL_MATRIX * vec4(VERTEX.xy * 2.0 * half_tan * FAR, -FAR, 1.0);
		p.z = p.w * depth_ratio;
		POSITION = p;
	}
}

void fragment() {
	if (!placed) {
		for (int i = 0; i < 5; i++) {
			vec2 q = (UV - cuts[i].xy) / max(cuts[i].zw, vec2(0.000001));
			if (cuts[i].z > 0.0 && q == clamp(q, 0.0, 1.0)) discard;
		}
	}
	vec4 c = texture(picture, UV);
	vec3 s = c.rgb / max(c.a, 0.001);
	ALBEDO = mix(s / 12.92, pow((s + 0.055) / 1.055, vec3(2.4)), step(0.04045, s)) * c.a;
	ALPHA = c.a;
}
