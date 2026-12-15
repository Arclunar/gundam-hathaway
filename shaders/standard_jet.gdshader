shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
varying float head;
void vertex() {
	vec3 origin = MODELVIEW_MATRIX[3].xyz;
	vec3 axis = normalize(MODELVIEW_MATRIX[2].xyz);
	float pixel = 2.0*abs(origin.z)/(VIEWPORT_SIZE.y*PROJECTION_MATRIX[1][1]);
	vec3 view = normalize(-origin);
	vec3 side = cross(axis,view);
	float projection = length(side);
	side = projection > 0.001 ? side/projection : vec3(1.,0.,0.);
	vec3 up = normalize(cross(view,side));
	// Maintain a compact, soft marker when the plume points at the camera.
	head = max(1.0-smoothstep(0.03,0.28,projection),smoothstep(100.,390.,length(origin)));
	float width = max(0.36, pixel*6.0);
	vec3 jet = axis*max(3.4,pixel*16.)*(UV.y-0.12);
	vec3 glint = up*(UV.y-0.5)*2.4*width;
	vec3 pos = origin + mix(jet,glint,head) + side*(UV.x*2.-1.)*width;
	POSITION = PROJECTION_MATRIX * vec4(pos,1.);
}
void fragment() {
	float t = UV.y;
	float x = UV.x*2.0-1.0;
	float y = max(0.,(t-0.12)/0.88);
	float w = 0.43-0.32*y;
	float jitter = sin(y*21.0-TIME*39.0)*y*0.07;
	float u = (x+jitter)/w;
	float env = smoothstep(0.,0.12,t)*(1.0-y)*(1.0-y);
	vec3 jet = (vec3(1.65,0.39,0.055)*exp(-u*u)+vec3(2.6,2.05,1.2)*exp(-7.*u*u))*env;
	vec2 p = vec2(x,2.*t-1.);
	float d = dot(p,p);
	vec3 glint = vec3(1.,0.38,0.07)*exp(-5.*d)+vec3(2.6,1.85,0.8)*exp(-39.*d);
	glint += vec3(0.75,0.25,0.045)*exp(-120.*p.y*p.y-3.*p.x*p.x);
	ALBEDO = mix(jet,glint,head);
}
