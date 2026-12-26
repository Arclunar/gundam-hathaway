shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
// The missile's fire at a constant size on the eye, like Sprite3D.fixed_size. That one takes a headset's shifted eye for
// an orthographic camera (PROJECTION_MATRIX[3][3] is not 0) and shrinks to nothing. Swapped in by vr_rig.gd.
uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX *= -MODELVIEW_MATRIX[3].z;
}
void fragment() {
	vec4 c = texture(picture, UV) * COLOR;
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
