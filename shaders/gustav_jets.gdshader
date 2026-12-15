shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;
instance uniform vec4 drive;
varying float flare;
varying float side_view;

void vertex() {
	flare = VERTEX.y;
	vec3 root = MODELVIEW_MATRIX[3].xyz;
	vec3 axis = normalize(MODELVIEW_MATRIX[2].xyz-0.29*MODELVIEW_MATRIX[1].xyz);
	vec3 bend = normalize(MODELVIEW_MATRIX[0].xyz)*drive.y + normalize(MODELVIEW_MATRIX[1].xyz)*drive.z;
	float u = UV.y;
	float len = 1.0+17.0*drive.x;
	vec3 right = cross(axis+2.0*u*bend,normalize(-root));
	side_view = smoothstep(0.0,0.35,length(cross(axis,normalize(-root))));
	vec3 p = root + (axis+u*bend)*len*u;
	float width = (0.48+drive.x*0.85)*(1.0+0.65*u);
	p += (UV.x*2.0-1.0)*right/max(length(right),0.0001)*width;
	if (flare > 0.5) {
		p = root+axis*0.16;
		p.xy += (UV*2.0-1.0)*width*1.25;
	}
	POSITION = PROJECTION_MATRIX*vec4(p,1.0);
}

void fragment() {
	float t = UV.y;
	float x = abs(UV.x*2.0-1.0);
	float ripple = 0.94+0.045*sin(42.0*drive.w-23.0*t)+0.015*sin(73.0*drive.w+16.0*t);
	float plume = exp(-4.8*x*x)*(1.0-smoothstep(0.04,1.0,t))*side_view;
	float core = exp(-14.0*x*x)*(1.0-smoothstep(0.03,0.38*ripple,t))*side_view;
	if (flare>0.5) {
		vec2 d = UV*2.0-1.0;
		plume = exp(-4.0*dot(d,d));
		core = exp(-15.0*dot(d,d));
	}
	vec3 ember = mix(vec3(1.5,0.39,0.04),vec3(0.69,0.065,0.008),t);
	ALBEDO = (ember*plume+vec3(3.6,2.85,1.28)*core)*ripple;
	ALPHA = drive.x*smoothstep(0.5,3.0,-VERTEX.z);
}
