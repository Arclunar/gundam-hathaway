shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;
uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic;
uniform float power = 0.0;

void fragment() {
	vec3 pigment = texture(paint, UV).rgb;
	float gold = smoothstep(0.015, 0.15, pigment.g - pigment.b * 1.5)
		* smoothstep(0.23, 0.55, pigment.g / max(pigment.r, 0.001))
		* smoothstep(0.035, 0.24, pigment.r);
	ALBEDO = mix(vec3(0.68,0.23,0.015),vec3(1.75,1.04,0.17),min(power,1.0));
	ALPHA = gold * min(power,1.0);
}
