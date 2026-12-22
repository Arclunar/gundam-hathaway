shader_type spatial;
// 12-21 user: a distant rain shaft hanging under a storm cell (open cylinder, sea to cloud base). Scrolling
// streak noise, denser near the core of the shaft and toward the sea, faded at the top, bottom and silhouette edge.
// One material shared by every curtain; lit by lightning.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform float clock = 0.0;
uniform float strength = 0.0;
uniform float flash = 0.0;
uniform vec3 color : source_color = vec3(0.16, 0.18, 0.23);
uniform vec2 wind = vec2(0.12, 0.0);

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV;
	float streak = n(vec2(uv.x * 220.0 + uv.y * wind.x * 40.0, uv.y * 3.0 + clock * 1.6));
	streak = smoothstep(0.35, 0.9, streak);
	float body = n(vec2(uv.x * 9.0, uv.y * 1.5 - clock * 0.08)) * 0.6 + 0.4;
	float vertical = smoothstep(0.0, 0.12, uv.y) * smoothstep(1.0, 0.55, uv.y); // uv.y 0 = cloud base, 1 = sea
	float edge = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.5) * 0.6 + 0.4; // thicker where we look through more rain
	float a = (0.25 + 0.75 * streak) * body * vertical * edge * strength;
	ALBEDO = color * (1.0 + flash * 4.0);
	ALPHA = clamp(a * 0.55, 0.0, 0.8);
}
