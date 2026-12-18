shader_type spatial;
render_mode blend_premul_alpha, unshaded, fog_disabled, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;

uniform sampler2D clouds : filter_linear, repeat_disable;
uniform sampler2D history : filter_linear, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec2 full_size;
uniform mat3 previous_rotation;
uniform float weight;

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.0, 1.0);
}
void fragment() {
	// The native-resolution pass handles every ray ending at opaque geometry.
	if (any(notEqual(VIEWPORT_SIZE,full_size)) || textureLod(scene_depth,SCREEN_UV,0.0).r > 0.000001) { discard; }
	vec4 col = textureLod(clouds,SCREEN_UV,0.0);
	if (weight>0.0) {
		vec3 dir = (INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.0-1.0,0.0,1.0)).xyz;
		vec4 prev = PROJECTION_MATRIX * vec4(previous_rotation*dir,0.0);
		vec2 uv = prev.xy/prev.w*0.5+0.5;
		if (prev.w>0.0 && all(greaterThan(uv,vec2(0.0))) && all(lessThan(uv,vec2(1.0)))) {
			vec4 old = textureLod(history,uv,0.0);
			col = mix(col,old,weight*(1.0-smoothstep(0.005,0.04,abs(old.a-col.a))));
		}
	}
	ALBEDO=col.rgb;
	ALPHA=col.a;
}
