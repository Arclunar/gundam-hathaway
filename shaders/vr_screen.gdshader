shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, shadows_disabled;
// The cockpit screens and their frames in VR (vr_console.gd): shows the given sRGB colours unchanged. The city's
// picture grading (ACES tonemap, exposure, contrast, saturation) would turn them neon blue, so its inverse is applied first.
uniform sampler2D picture : filter_linear, repeat_disable, hint_default_white;
uniform vec4 ink = vec4(1.0);
uniform float exposure = 1.0;
uniform float white = 6.0;
uniform float brightness = 1.0;
uniform float contrast = 1.0;
uniform float saturation = 1.0;
const float KA = 0.0245786, KB = 0.000090537, KC = 0.983729, KD = 0.432951, KE = 0.238081; // engine's ACES fit
const mat3 RRT = mat3(vec3(0.59719, 0.07600, 0.02840), vec3(0.35458, 0.90834, 0.13383), vec3(0.04823, 0.01566, 0.83777));
const mat3 ODT = mat3(vec3(1.60475, -0.10208, -0.00327), vec3(-0.53108, 1.10813, -0.07276), vec3(-0.07367, -0.00605, 1.07602));

vec3 ungrade(vec3 c) {
	c = mix(vec3(dot(c, vec3(0.33333))), c, 1.0 / saturation);
	c = clamp((c - 0.5) / contrast + 0.5, 0.0, 1.0) / brightness;
	c = mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
	float w = white * 1.8;
	vec3 y = clamp(inverse(ODT) * (c * (w * (w + KA) - KB) / (w * (KC * w + KD) + KE)), 0.0, 0.98);
	vec3 b = KA - KD * y; // y = (x(x+KA)-KB) / (x(Cx+KD)+KE), solved for x
	vec3 a = 1.0 - KC * y;
	vec3 x = (-b + sqrt(max(b * b + 4.0 * a * (KB + KE * y), 0.0))) / (2.0 * a);
	return max(inverse(RRT) * x, 0.0) / (1.8 * exposure);
}

void fragment() {
	vec2 dx = dFdx(UV) * 0.25;
	vec2 dy = dFdy(UV) * 0.25;
	vec3 c = texture(picture, UV + dx + dy).rgb + texture(picture, UV + dx - dy).rgb + texture(picture, UV - dx + dy).rgb + texture(picture, UV - dx - dy).rgb;
	ALBEDO = ungrade(c * 0.25 * COLOR.rgb * ink.rgb);
}
