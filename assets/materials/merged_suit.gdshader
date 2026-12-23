shader_type spatial;
// One mesh for a whole suit / board: every part keeps its own picture (one layer each) and its own paint.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx; // suits painted by FX.toonify swap these for toon (immersive_suit_lod.gd)
uniform sampler2DArray parts : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float metallic = 0.07;
uniform float specular = 0.13;
uniform vec2 rim = vec2(0.0); // strength, tint
varying flat float layer;
void vertex() { layer = UV2.x; }
void fragment() {
	ALBEDO = texture(parts, vec3(UV, layer)).rgb * COLOR.rgb * COLOR.rgb * 8.0; // paint factors go above 1: stored as sqrt(x / 8)
	ROUGHNESS = COLOR.a;
	METALLIC = metallic;
	SPECULAR = specular;
	RIM = rim.x;
	RIM_TINT = rim.y;
}
