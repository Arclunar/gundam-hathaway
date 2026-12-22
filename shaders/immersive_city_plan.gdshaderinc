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

// --- traffic: the same numbers place the car bodies (immersive_city_props.gdshader) and their light on the road
const float CAR_STEP = 46.0;
const float CAR_RANGE = 240.0; // car bodies inside, painted light dots beyond
uint city_mix(uint v) { v ^= v >> 16u; v *= 0x7feb352du; v ^= v >> 15u; v *= 0x846ca68bu; return v ^ (v >> 16u); }
float city_hash(ivec3 k) { return float(city_mix(uint(k.x) + city_mix(uint(k.y) + city_mix(uint(k.z) + 77u))) & 0xffffffu) / 16777216.0; } // integers: same result in both shaders
float lane_count(float w) { return max(1.0, floor(w / 12.0)); }
float lane_width(float w) { return w * 0.5 / (lane_count(w) + 0.35); } // the 0.35 is the parking strip
float car_speed(int id, int lane) { return 10.0 + 6.0 * city_hash(ivec3(id, lane, 5)); }
bool car_there(int car, int id, int lane, int dir) { return city_hash(ivec3(car, id * 16 + lane * 2 + (dir > 0 ? 1 : 0), 9)) > 0.45; }
