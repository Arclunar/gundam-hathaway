shader_type spatial;
// 12-22 user: street furniture and vehicles of the coastal city (meshes: tools/bake_city_props.gd - see there for
// the vertex data). traffic = true: every instance is one slot of the moving traffic around the camera; its place is
// worked out here from the same formulas the ground shader uses for the headlight pools. No CPU work per car.
// shortcut: cars do not stop at red lights, streams pass through each other at crossings; needs a real simulation.
render_mode cull_disabled;
#include "res://shaders/immersive_city_plan.gdshaderinc"
uniform bool traffic = false;
uniform int body = 0; // traffic: which share of the cars this mesh draws (0 car, 1 van, 2 bus)
uniform sampler2D plan : filter_nearest, repeat_disable;
uniform sampler2D shore_tex : filter_linear, repeat_disable;
uniform vec2 plan_origin;
uniform float power = 1.0; // street electricity
uniform vec4 livery = vec4(0.0); // a > 0: one paint for all, lights on (emergency vehicles)
varying float grid; // power left here
varying vec3 paint;
varying float lamp_light;
varying flat int kind;

float shore_at(float x) { return textureLod(shore_tex, vec2(x / 4950.0 * 0.5 + 0.5, 0.5), 0.0).r; }
// World place of a point on street `id` (axis 0/1 grid, 2 boulevard, 3 coast road).
vec2 on_street(int axis, int line, float across, float s) {
	if (axis == 2) { vec2 ad = normalize(BLVD_B - BLVD_A); return BLVD_A + ad * s + vec2(-ad.y, ad.x) * across; }
	if (axis == 3) return vec2(s, shore_at(s) - COAST_ROAD - across);
	vec2 p = vec2(s);
	float want = (axis == 0 ? plan_origin.x : plan_origin.y) + float(line) * 240.0 + across;
	if (axis == 0) p.x = want; else p.y = want;
	for (int i = 0; i < 5; i++) {
		vec2 off = city_warp(p) - p;
		if (axis == 0) p.x = want - off.x; else p.y = want - off.y;
	}
	return p;
}

vec3 coat(float r) { // what drives around: white, silver, grey, black, some colour
	if (r < 0.30) return vec3(0.62, 0.62, 0.60);
	if (r < 0.48) return vec3(0.30, 0.31, 0.33);
	if (r < 0.62) return vec3(0.07, 0.075, 0.085);
	if (r < 0.76) return vec3(0.012, 0.012, 0.014);
	if (r < 0.86) return vec3(0.30, 0.015, 0.012);
	if (r < 0.94) return vec3(0.015, 0.05, 0.20);
	return vec3(0.55, 0.30, 0.02);
}

void vertex() {
	kind = int(UV2.y + 0.5);
	lamp_light = 0.0;
	grid = power * (1.0 - state_at(MODEL_MATRIX[3].xz).g);
	float r = fract(float(city_mix(uint(INSTANCE_ID) + uint(abs(MODEL_MATRIX[3].x) * 10.0)) & 0xffffu) / 65536.0);
	if (traffic) {
		// INSTANCE_CUSTOM: axis, street offset, lane + 8 * (dir > 0), slot
		int axis = int(INSTANCE_CUSTOM.x + 0.5);
		int lane = int(INSTANCE_CUSTOM.z + 0.5) & 7;
		int dir = INSTANCE_CUSTOM.z > 7.5 ? 1 : -1;
		vec2 cam = CAMERA_POSITION_WORLD.xz;
		vec2 cq = (city_warp(cam) - plan_origin) / 240.0;
		int line = int(floor(axis == 0 ? cq.x : cq.y)) + int(INSTANCE_CUSTOM.y) - 1;
		int id = axis == 0 ? line : (axis == 1 ? line + 50 : (axis == 2 ? 101 : 103));
		vec2 ad = normalize(BLVD_B - BLVD_A);
		float cs = axis == 0 ? cam.y : (axis == 2 ? dot(cam - BLVD_A, ad) : cam.x);
		float run = TIME * float(dir) * car_speed(id, lane);
		int car = int(floor((cs - run) / CAR_STEP)) + int(INSTANCE_CUSTOM.w);
		float s = (float(car) + 0.5) * CAR_STEP + run + car_offset(car, id, lane);
		float share = city_hash(ivec3(car, id, lane + 40));
		int mine = share < 0.74 ? 0 : (share < 0.93 || lane > 0 ? 1 : 2);
		bool ok = mine == body && (axis > 1 || lane == 0 || line % 4 == 0) && abs(s - cs) < CAR_RANGE; // only avenues have more lanes
		vec2 p = vec2(0.0);
		vec2 q = vec2(0.0);
		float w = axis == 2 ? BLVD_W : COAST_W;
		if (ok && axis < 2) { // the street's width here, from the plan
			p = on_street(axis, line, 0.0, s);
			vec3 seen = (VIEW_MATRIX * vec4(p.x, 5.0, p.y, 1.0)).xyz;
			ok = seen.z < 40.0 && length(seen) < CAR_RANGE + 25.0; // behind the camera
		}
		if (ok && axis < 2) {
			q = (city_warp(p) - plan_origin) / 240.0;
			ivec2 at = axis == 0 ? ivec2(line, int(floor(q.y))) : ivec2(int(floor(q.x)), line);
			vec4 cell = texelFetch(plan, clamp(at, ivec2(0), ivec2(43, 33)), 0);
			w = axis == 0 ? cell.r : cell.g;
			float to_shore = shore_at(p.x) - p.y;
			ok = w > 15.0 && (p.x < COAST_END ? to_shore > COAST_ROAD : p.y < -3600.0);
		}
		if (axis == 2) ok = ok && s > 0.0 && s < distance(BLVD_A, BLVD_B);
		if (axis == 3) ok = ok && s < COAST_END && s > -4800.0;
		ok = ok && float(lane) < lane_count(w) - 0.5;
		if (ok) {
			if (axis > 1) p = on_street(axis, line, 0.0, s);
			vec2 heading = (axis == 0 ? vec2(0.0, 1.0) : (axis == 2 ? ad : vec2(1.0, 0.0))) * float(dir);
			ok = car_there(car, id, lane, dir, car_share(p, heading, id, w));
		}
		if (ok) {
			float across = float(dir) * (float(lane) + 0.5) * lane_width(w);
			vec2 f;
			if (axis < 2) { // from the centre line sideways with the slope of the warp (two Newton steps)
				float want = (axis == 0 ? plan_origin.x : plan_origin.y) + float(line) * 240.0 + across;
				vec2 side = axis == 0 ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
				vec2 w0 = city_warp(p);
				float k = dot(city_warp(p + side) - w0, side);
				p += side * (want - dot(w0, side)) / k;
				w0 = city_warp(p);
				p += side * (want - dot(w0, side)) / k;
				f = side.yx - side * dot(city_warp(p + side.yx) - city_warp(p), side) / k;
			} else {
				vec2 a = on_street(axis, line, across, s - 1.4);
				vec2 b = on_street(axis, line, across, s + 1.4);
				p = (a + b) * 0.5;
				f = b - a;
			}
			ok = distance(vec3(p.x, 5.0, p.y), CAMERA_POSITION_WORLD) < CAR_RANGE;
			f = normalize(f) * float(dir);
			vec3 fwd = vec3(f.x, 0.0, f.y);
			vec3 right = vec3(f.y, 0.0, -f.x);
			VERTEX = vec3(p.x, 5.0, p.y) + right * VERTEX.x + vec3(0.0, VERTEX.y, 0.0) + fwd * VERTEX.z;
			NORMAL = right * NORMAL.x + vec3(0.0, NORMAL.y, 0.0) + fwd * NORMAL.z;
			float ls = axis == 0 ? q.y * 240.0 : (axis == 1 ? q.x * 240.0 : (axis == 2 ? s + 10.0 : s));
			lamp_light = exp(-pow(mod(ls, 60.0) - 30.0, 2.0) / 230.0);
			grid = power * (1.0 - state_at(p).g);
		}
		if (!ok) VERTEX = vec3(0.0, -1.0e5, 0.0) / 0.0; // not a number: the triangle is dropped
		r = city_hash(ivec3(car, id, lane + 90));
	} else lamp_light = 0.35;
	paint = coat(r);
	if (body == 2) paint = mix(vec3(0.5, 0.5, 0.48), vec3(0.02, 0.18, 0.12), step(0.5, r));
	if (livery.a > 0.0) paint = livery.rgb;
}

void fragment() {
	ALBEDO = mix(COLOR.rgb, paint, UV2.x);
	ROUGHNESS = UV.x;
	METALLIC = UV.y;
	CLEARCOAT = UV2.x * 0.6;
	CLEARCOAT_ROUGHNESS = 0.08;
	float glow = 0.0;
	if (kind == 1) glow = 5.0 * grid;
	else if (kind == 5) glow = 1.1 * grid;
	else if (kind == 4) glow = traffic || livery.a > 0.0 ? (COLOR.g > 0.5 && COLOR.b > 0.5 ? 9.0 : 8.0) : 0.02; // parked cars are dark
	else if (kind == 2 || kind == 3) glow = (fract(TIME / 26.0) < 0.5) == (kind == 2) ? 4.0 * grid : 0.02;
	vec3 up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec3 warm = vec3(1.0, 0.56, 0.24) * (0.10 + 0.55 * max(up.y, 0.0)) * lamp_light * grid;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * step(UV.x, 0.3); // glass and paint mirror the lit street
	EMISSION = rim * (vec3(0.05, 0.06, 0.10) + vec3(0.30, 0.17, 0.08) * lamp_light * grid) + COLOR.rgb * glow + warm * (ALBEDO * 0.8 + 0.05 * UV2.x);
}
