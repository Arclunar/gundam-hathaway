shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform sampler2D atlas : filter_linear, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
// frame, heat, opacity, angle
instance uniform vec4 phase;
instance uniform vec4 style; // soft intersection range, mirror, smoke tint, gain

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
}

vec4 tile(vec2 uv, float idx) {
	return texture(atlas, (vec2(mod(idx, 5.0), floor(idx / 5.0)) + uv) * 0.2);
}

void fragment() {
	float c = cos(phase.w), s = sin(phase.w);
	vec2 uv = mat2(vec2(c,s), vec2(-s,c)) * (UV - 0.5);
	uv.x *= style.y;
	uv += 0.5;
	if (any(greaterThan(abs(uv - 0.5), vec2(0.497)))) { discard; }
	float i = floor(phase.x);
	vec4 v = mix(tile(uv,i), tile(uv,min(i+1.0,24.0)), fract(phase.x));
	if (v.a < 0.007) { discard; }
	float hot = smoothstep(0.026,0.39,v.r) * phase.y;
	float white = smoothstep(0.42,0.90,v.r + v.b*0.18);
	vec3 ash = mix(vec3(0.012,0.010,0.012),vec3(0.115,0.103,0.095),v.g);
	ash *= mix(vec3(1.0),vec3(1.55,1.14,0.82),style.z);
	vec3 fire = mix(vec3(0.84,0.054,0.004), vec3(2.3,0.57,0.012), smoothstep(0.13,0.52,v.r));
	fire += white * vec3(2.4,3.0,1.8);
	ALBEDO = mix(ash,fire*style.w,hot);
	float d = texture(scene_depth, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.0-1.0,d,1.0);
	float gap = VERTEX.z - scene.z / max(scene.w,0.000001);
	ALPHA = v.a * phase.z * smoothstep(0.0, style.x, gap);
}
