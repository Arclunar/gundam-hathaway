shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform sampler2D atlas : filter_linear, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
// frame, heat, opacity, angle
instance uniform vec4 phase;
instance uniform vec4 style; // soft intersection range, mirror, smoke tint, gain

instance uniform vec4 wake_a; // world start, maximum displacement radius
instance uniform vec4 wake_b; // world end, signed opening (negative for pink)
instance uniform vec2 wake_time; // seconds since opening and since last contact
instance uniform vec4 wake_a2;
instance uniform vec4 wake_b2;
instance uniform vec2 wake_time2;
instance uniform vec4 wake_a3;
instance uniform vec4 wake_b3;
instance uniform vec2 wake_time3;
varying vec3 cut_start;
varying vec3 cut_axis;
varying vec3 cut_start2;
varying vec3 cut_axis2;
varying vec3 cut_start3;
varying vec3 cut_axis3;
varying float span;
varying float camera_fade;
varying flat vec2 rotation_cs;

void clip_wake(vec4 start, vec4 end_point, vec3 center, float width_m, mat4 view,
		out vec3 origin_v, out vec3 direction_v) {
	origin_v = vec3(0.0);
	direction_v = vec3(0.0);
	if (start.w > 0.0) {
		// Keep both endpoints in view space. Projecting a near-camera endpoint
		// onto the card can turn a short cut into a screen-wide streak.
		vec3 path = end_point.xyz-start.xyz;
		float len = max(length(path),0.0001);
		vec3 axis = path/len;
		vec3 offset = center-start.xyz;
		float mid = dot(offset,axis);
		vec3 perpendicular = offset-axis*mid;
		float half_len = sqrt(max(0.0,0.25*width_m*width_m-dot(perpendicular,perpendicular)));
		float lo = clamp(mid-half_len,0.0,len);
		float hi = clamp(mid+half_len,0.0,len);
		if (hi > lo) {
			vec3 a = (view*vec4(start.xyz+axis*lo,1.0)).xyz;
			vec3 b = (view*vec4(start.xyz+axis*hi,1.0)).xyz;
			origin_v = a;
			direction_v = b-a;
		}
	}
}

void vertex() {
	rotation_cs = vec2(cos(phase.w), sin(phase.w));
	span = length(MODEL_MATRIX[0].xyz);
	vec3 origin_v, direction_v;
	clip_wake(wake_a,wake_b,MODEL_MATRIX[3].xyz,span,VIEW_MATRIX,origin_v,direction_v);
	cut_start = origin_v;
	cut_axis = direction_v;
	clip_wake(wake_a2,wake_b2,MODEL_MATRIX[3].xyz,span,VIEW_MATRIX,origin_v,direction_v);
	cut_start2 = origin_v;
	cut_axis2 = direction_v;
	clip_wake(wake_a3,wake_b3,MODEL_MATRIX[3].xyz,span,VIEW_MATRIX,origin_v,direction_v);
	cut_start3 = origin_v;
	cut_axis3 = direction_v;
	// Camera-facing unit basis: VERTEX.xy applies the world span exactly once.
	// Keeping the model basis here would rotate the card and square its scale.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	// A billboard crosses the near plane all at once. Fade in view space
	// before clipping, independently for each camera (including replay).
	vec4 near_view = INV_PROJECTION_MATRIX * vec4(0.0,0.0,1.0,1.0);
	float near_z = -near_view.z / near_view.w;
	float clearance = -MODELVIEW_MATRIX[3].z - near_z;
	camera_fade = smoothstep(0.0,max(0.28*span,0.5),clearance);
	VERTEX.xy *= span;
}

vec4 tile(vec2 uv, float idx) {
	return texture(atlas, (vec2(mod(idx, 5.0), floor(idx / 5.0)) + uv) * 0.2);
}

void displace(vec3 origin_v, vec3 direction_v, float full_radius, float strength, float age,
		vec3 position_view, vec3 ray, float width_m, vec2 uv_centered, inout vec2 offset_uv, inout float hole) {
	float len = length(direction_v);
	if (abs(strength) > 0.00001 && len > 0.001 && width_m > 0.001) {
		vec3 axis = direction_v/len;
		float alignment = dot(axis,ray);
		vec3 rel = position_view-origin_v;
		// Bias nearly parallel rays toward the layer centre to avoid unstable depths.
		float depth = dot(axis*alignment-ray,rel)/(1.08-alignment*alignment);
		float half_depth = 0.30*width_m;
		depth = clamp(depth,-min(half_depth,length(position_view)),half_depth);
		float along = clamp(dot(rel+ray*depth,axis),0.0,len);
		vec3 to_cut = rel-axis*along;
		depth = clamp(-dot(to_cut,ray),-min(half_depth,length(position_view)),half_depth);
		vec3 radial = to_cut+ray*depth;
		float amount = abs(strength);
		// Contract the opening as the displaced smoke rolls back. Attenuate
		// distortion and transparency together, including the last pixels.
		float radius = max(0.001,full_radius*sqrt(amount));
		float r = length(radial)/radius;
		if (r < 2.6) {
			// Side views retain foreground and background smoke. Only a view
			// along a long channel sees through most of the cloud.
			float axial = smoothstep(0.66,0.99,abs(alignment));
			float weight = amount*mix(0.24,0.93,axial)*smoothstep(0.0,2.0*radius,len);
			weight *= 1.0-smoothstep(0.45,1.0,abs(depth)/half_depth);
			weight *= smoothstep(0.0,0.45*radius,length(position_view)+depth);
			float eddy = 2.6*log(1.0+age);
			vec2 p = uv_centered*width_m/radius;
			vec2 curl = sin(p.yx*vec2(2.2,3.1)+p*1.35+vec2(eddy,-eddy));
			curl += 0.42*sin(p*5.7-p.yx*2.8+eddy*1.4);
			vec2 flow = radial.xy*vec2(1.0,-1.0)/radius+0.22*curl;
			float h = max(0.0,r+0.18*dot(curl,vec2(0.8,0.6)));
			float roll = weight*(1.0-smoothstep(0.42,2.1,h));
			// Continuous through the centre so opposite sides don't sample
			// unrelated texels at the seam.
			offset_uv -= (flow*0.49+vec2(-flow.y,flow.x)*0.23)*roll*radius/width_m;
			hole = max(hole,weight*(1.0-smoothstep(0.08,1.44,h)));
		}
	}
}

void fragment() {
	if (camera_fade <= 0.0 || phase.z <= 0.0) { discard; }
	float c = rotation_cs.x, s = rotation_cs.y;
	vec2 local = UV - 0.5;
	float hole = 0.0;
	if (wake_a.w > 0.0) {
		vec3 ray = PROJECTION_MATRIX[2][3] != 0.0 ? normalize(VERTEX) : vec3(0.0,0.0,-1.0);
		vec2 offset_uv = vec2(0.0);
		displace(cut_start,cut_axis,wake_a.w,wake_b.w,wake_time.x,VERTEX,ray,span,local,offset_uv,hole);
		if (wake_a2.w > 0.0) {
			displace(cut_start2,cut_axis2,wake_a2.w,wake_b2.w,wake_time2.x,VERTEX,ray,span,local,offset_uv,hole);
			if (wake_a3.w > 0.0) {
				displace(cut_start3,cut_axis3,wake_a3.w,wake_b3.w,wake_time3.x,VERTEX,ray,span,local,offset_uv,hole);
			}
		}
		local += offset_uv;
	}
	vec2 uv = mat2(vec2(c,s), vec2(-s,c)) * local;
	uv.x *= style.y;
	uv += 0.5;
	if (any(greaterThan(abs(uv - 0.5), vec2(0.497)))) { discard; }
	float i = floor(phase.x);
	vec4 v = tile(uv,i);
	if (i < 24.0 && fract(phase.x) > 0.0) { v = mix(v, tile(uv,i+1.0), fract(phase.x)); }
	if (v.a < 0.007) { discard; }
	float hot = smoothstep(0.026,0.39,v.r) * phase.y;
	vec3 ash = mix(vec3(0.012,0.010,0.012),vec3(0.115,0.103,0.095),v.g);
	ash *= mix(vec3(1.0),vec3(1.55,1.14,0.82),style.z);
	ALBEDO = ash;
	if (hot > 0.0) {
		float white = smoothstep(0.42,0.90,v.r + v.b*0.18);
		vec3 fire = mix(vec3(0.84,0.054,0.004),vec3(2.3,0.57,0.012),smoothstep(0.13,0.52,v.r));
		fire += white * vec3(2.4,3.0,1.8);
		ALBEDO = mix(ash,fire*style.w,hot);
	}
	v.a *= 1.0-hole;
	float d = texture(scene_depth, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.0-1.0,d,1.0);
	float gap = VERTEX.z - scene.z / max(scene.w,0.000001);
	ALPHA = v.a * phase.z * camera_fade * smoothstep(0.0, style.x, gap);
}
