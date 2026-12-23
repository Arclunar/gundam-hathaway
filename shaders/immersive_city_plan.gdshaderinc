// Street plan of the coastal city, shared with scripts/immersive/immersive_city_plan.gd (keep both in step):
// the street grid lives in a warped space (curving streets), a river crosses it, one boulevard cuts it diagonally.
vec2 city_warp(vec2 p) {
	return p + vec2(150.0 * sin(p.y * 0.00115 + 0.6) + 60.0 * sin(p.y * 0.0031 + p.x * 0.0009) + 22.0 * sin(p.x * 0.0095),
		130.0 * sin(p.x * 0.00105 + 1.9) + 55.0 * sin(p.x * 0.0027 - p.y * 0.0011 + 0.7) + 22.0 * sin(p.y * 0.0103));
}
float river_x(float z) { return 1650.0 + 420.0 * sin(z * 0.0007 + 1.0) + 130.0 * sin(z * 0.0021); }
float river_dist(vec2 p) { // metres from the centre line
	float e = 10.0;
	float slope = (river_x(p.y + e) - river_x(p.y - e)) / (2.0 * e);
	return abs(p.x - river_x(p.y)) / sqrt(1.0 + slope * slope);
}
const float RIVER_W = 62.0; // half width
const vec2 BLVD_A = vec2(-4000.0, -7900.0);
const vec2 BLVD_B = vec2(2600.0, -2700.0);
const float BLVD_W = 42.0;
const float COAST_ROAD = 190.0; // centre line, metres inland of the shore
const float COAST_W = 26.0;
const float COAST_END = 2230.0; // x: the port begins
float city_lake1(vec2 p, vec2 c, vec2 r) {
	float small = min(r.x, r.y);
	return (length((p - c) / r) - 1.0) * small + small * (0.10 * sin(p.x * 3.0 / small + p.y * 2.0 / small) + 0.06 * sin(p.y * 6.0 / small - p.x * 2.4 / small));
}
float city_lake(vec2 p) { // metres to the shore, negative on the water (= Plan.lake_dist)
	return min(city_lake1(p, vec2(350.0, -7300.0), vec2(780.0, 480.0)), city_lake1(p, vec2(-1300.0, -3650.0), vec2(330.0, 210.0)));
}

// --- what the fight does to the city (immersive_city_response.gd): r = danger, g = power out, one texel per block
uniform sampler2D city_state : filter_linear, repeat_disable, hint_default_black;
uniform float city_alarm = 0.0; // 0..1 after the air-raid alarm
vec2 state_at(vec2 p) { return textureLod(city_state, (p - vec2(-5280.0, -8880.0)) / vec2(10560.0, 8160.0), 0.0).rg; }

// --- traffic: thin at this hour, denser on the avenues and downtown, in platoons with gaps; nobody drives into the
// fighting, those who are in it leave, after the alarm the city empties outward. The same numbers place the car bodies (immersive_city_props.gdshader) and their light on the road
const float CAR_STEP = 46.0;
const float CAR_RANGE = 240.0; // car bodies inside, painted light dots beyond
uint city_mix(uint v) { v ^= v >> 16u; v *= 0x7feb352du; v ^= v >> 15u; v *= 0x846ca68bu; return v ^ (v >> 16u); }
float city_hash(ivec3 k) { return float(city_mix(uint(k.x) + city_mix(uint(k.y) + city_mix(uint(k.z) + 77u))) & 0xffffffu) / 16777216.0; } // integers: same result in both shaders
float lane_count(float w) { return max(1.0, floor(w / 12.0)); }
float lane_width(float w) { return w * 0.5 / (lane_count(w) + 0.35); } // the 0.35 is the parking strip
float car_speed(int id, int lane) { return 10.0 + 6.0 * city_hash(ivec3(id, lane, 5)); }
float car_offset(int car, int id, int lane) { return (city_hash(ivec3(car, id, lane + 60)) - 0.5) * 16.0; } // no even spacing
float car_share(vec2 p, vec2 heading, int id, float w) {
	vec2 core = p - vec2(400.0, -4300.0);
	float v = (w > 25.0 ? 0.42 : 0.10) * (0.15 + 0.85 * city_hash(ivec3(id, 3, 11))) * (0.4 + 1.5 * exp(-dot(core, core) / 2.9e6)) * (w < 15.0 ? 0.35 : 1.0);
	float here = state_at(p).r;
	float ahead = state_at(p + heading * 170.0).r;
	v *= (1.0 - smoothstep(0.25, 0.7, here)) * (1.0 - smoothstep(0.06, 0.25, ahead - here)) * (1.0 + 2.5 * smoothstep(0.05, 0.25, here - ahead));
	return v * mix(1.0, dot(heading, core) > 0.0 ? 0.65 : 0.1, city_alarm);
}
bool car_there(int car, int id, int lane, int dir, float share) {
	int street = id * 16 + lane * 2 + (dir > 0 ? 1 : 0);
	int platoon = int(floor(float(car) / 5.0));
	return city_hash(ivec3(car, street, 9)) < share * (0.15 + 1.9 * city_hash(ivec3(platoon, street, 21)));
}
