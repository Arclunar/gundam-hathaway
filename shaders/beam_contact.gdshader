shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;
instance uniform vec2 pulse;

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX,1.0)).xyz;
	vec3 side = cross(mat3(MODELVIEW_MATRIX)*NORMAL,-p);
	float pixel = 2.0 * abs(p.z) / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]);
	float taper = 1.0-0.64*UV.y;
	float width = max(clamp(2.2*pixel,0.48,1.35)*taper, min(5.0,pixel*(2.0-0.95*UV.y)));
	p += side/max(length(side),0.0001) * (2.0*UV.x-1.0) * width;
	POSITION = PROJECTION_MATRIX * vec4(p,1.0);
}

void fragment() {
	float x = abs(UV.x*2.0-1.0);
	float u = pulse.x;
	float front = smoothstep(UV.y,UV.y+0.09,0.12+u*6.5);
	float trail = smoothstep(u*1.55-0.68,u*1.55-0.18,UV.y);
	float fade = (1.0-smoothstep(0.32,1.0,u)) * (1.0-smoothstep(0.82,1.0,UV.y));
	vec3 tint = mix(vec3(0.08,1.0,0.78),vec3(1.0,0.12,0.65),pulse.y);
	ALBEDO = tint * (0.6*exp(-5.0*x*x)) + (tint+vec3(1.4))*exp(-74.0*x*x);
	ALPHA = front*trail*fade*smoothstep(0.4,3.0,-VERTEX.z);
}
