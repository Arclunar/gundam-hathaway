shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform sampler2D background : hint_screen_texture, filter_linear, repeat_disable;
instance uniform float age;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
}
void fragment() {
	vec2 p = UV*2.0-1.0;
	float r = length(p);
	float ring = exp(-pow(abs(r-0.12-0.82*sqrt(age))*27.0,2.0));
	vec2 ripple = sin(p.yx*vec2(43.0,32.0)+age*vec2(21.0,15.0));
	float heat = (1.0-smoothstep(0.22,0.78,r));
	float a = (1.0-age)*(ring+heat*0.52);
	vec2 offset = (p*ring*0.012+ripple*heat*0.005)*(1.0-age);
	ALBEDO = texture(background, clamp(SCREEN_UV+offset,vec2(0.001),vec2(0.999))).rgb + ring*vec3(0.018,0.012,0.006);
	ALPHA = clamp(a,0.0,1.0);
}
