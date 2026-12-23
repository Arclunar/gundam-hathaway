shader_type spatial;
// 12-22 user: coastal city ground (one quad for the whole city). The street plan comes from
// scripts/immersive/immersive_city_plan.gd: curving streets of different widths, merged blocks, a boulevard, a coast
// road, a river with bridges, parks / plazas / paved lots, fields outside the city, sand along the curved shore,
// concrete in the port; street lights and moving traffic; one draw call. Near the camera: PBR asphalt / concrete / grass
// (Poly Haven CC0, already in the project), kerbs, zebra crossings, paving, drains, wet reflections of the lamps.
render_mode cull_back;
#include "res://shaders/immersive_city_plan.gdshaderinc"
uniform sampler2D plan : filter_nearest, repeat_disable;      // r = width of the x-line street, g = z-line, b = lot kind, a = random
uniform sampler2D shore_tex : filter_linear, repeat_disable;
uniform vec2 plan_origin;
uniform float block = 240.0;
uniform float shore_x = 4950.0;
uniform float beach_w = 150.0;
uniform vec4 port_rect = vec4(2300.0, -3600.0, 4600.0, -1500.0); // x0, z0, x1, z1
uniform float night = 1.0;        // street lights on
uniform float blackout = 0.0;     // story twist: city power cut
uniform float lamp_step = 60.0;   // street lamp spacing - must match immersive_city.gd LAMP_STEP
uniform sampler2D asphalt_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pave_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pave_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wpos;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n2(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}

float thin_px(float px) { return 1.0 - smoothstep(0.8, 3.0, px); }

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

// One street. across = signed metres from the centre line, s = metres along it, ls = the same measured the way the
// lamps were placed, id = street number, w = width, bodies = 1 where real car models are drawn.
// x = street-lamp light, y = headlights, z = tail lights, w = lane marks.
vec4 street(vec2 p, vec2 heading, float across, float s, float ls, int id, float w, float px, float bodies) {
	float side = abs(across);
	if (w < 1.0 || side > w * 0.5 + 16.0) return vec4(0.0);
	vec2 l = vec2(side - w * 0.5 + 2.5, mod(ls, lamp_step) - lamp_step * 0.5);
	float pool = exp(-dot(l, l) / 230.0) * (1.0 - smoothstep(4.0, 16.0, side - w * 0.5));
	int dir = across > 0.0 ? 1 : -1;
	float fdir = float(dir);
	float lanes = lane_count(w);
	float lane_w = lane_width(w);
	float lane = floor(side / lane_w);
	float q = s - TIME * fdir * car_speed(id, int(lane));
	int car = int(floor(q / CAR_STEP));
	float there = lane < lanes - 0.5 && side < w * 0.5 && car_there(car, id, int(lane), dir, car_share(p, heading * fdir, id, w)) ? 1.0 : 0.0;
	vec2 c = vec2(side - (lane + 0.5) * lane_w, mod(q, CAR_STEP) - CAR_STEP * 0.5 - car_offset(car, id, int(lane)));
	float wide = 1.0 + px; // widen with distance so the stream stays visible instead of flickering
	float lamp = exp(-(c.x * c.x / (1.6 * wide) + c.y * c.y / (3.0 * wide))) / wide * (1.0 - bodies);
	float ahead = c.y * fdir - 2.2;
	float cone = 0.7 + max(ahead, 0.0) * 0.16;
	float beam = exp(-pow(abs(abs(c.x) - 0.6) / cone, 2.0)) * smoothstep(0.0, 2.5, ahead) * exp(-max(ahead, 0.0) / 9.0) * (1.0 - smoothstep(12.0, 20.0, ahead)) * 0.16;
	float glow = exp(-(c.x * c.x / 1.5 + pow(c.y * fdir + 3.1, 2.0) / 1.6)) * 0.10 * bodies; // tail lights on the wet road
	float under = (1.0 - smoothstep(0.6, 1.15, abs(c.x))) * (1.0 - smoothstep(1.7, 2.6, abs(c.y))) * bodies; // contact shadow
	float marks = step(abs(side - 0.22), 0.07) + (lanes > 1.5 ? step(abs(mod(side + lane_w * 0.5, lane_w) - lane_w * 0.5), 0.08) * step(lane_w * 0.5, side) * step(side, lane_w * (lanes - 0.5)) * step(0.5, fract(s / 9.0)) : 0.0)
		+ step(abs(side - lane_w * lanes), 0.06) * 0.7;
	return vec4(pool, there * (dir > 0 ? lamp * 1.6 + beam : beam), there * ((dir > 0 ? 0.0 : lamp * 1.2) + glow), marks - 8.0 * there * under);
}

// Lamp heads of one street seen from above: sharp spots, used for the mirror image on the wet road.
float heads(float across, float ls, float w) {
	vec2 l = vec2(abs(across) - w * 0.5 + 2.5, mod(ls, lamp_step) - lamp_step * 0.5);
	return exp(-dot(l, l) / 3.5);
}
// Rain rings: normal offset.
vec2 ripple(vec2 p, float seed) {
	vec2 i = floor(p);
	vec2 f = fract(p) - 0.5;
	float t = fract(TIME * 1.3 + h(i + seed));
	f -= (vec2(h(i + seed + 3.0), h(i + seed + 7.0)) - 0.5) * 0.5;
	float d = length(f);
	return f / max(d, 0.01) * sin((d - t * 0.42) * 60.0) * smoothstep(0.07, 0.0, abs(d - t * 0.42)) * (1.0 - t);
}

void fragment() {
	vec2 p = wpos.xz;
	float shore = texture(shore_tex, vec2(p.x / shore_x * 0.5 + 0.5, 0.5)).r;
	float to_shore = shore - p.y;
	if (to_shore < 0.0) discard;
	float px = length(fwidth(p));
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	float fine = 1.0 - smoothstep(0.08, 0.45, px); // close-up detail
	vec2 q = (city_warp(p) - plan_origin) / block; // grid space
	ivec2 cell = ivec2(floor(q));
	vec2 line = floor(q + 0.5);
	vec2 g = (q - line) * block; // signed distance to the nearest grid line, per axis
	vec4 here = texelFetch(plan, cell, 0);
	float wx = texelFetch(plan, ivec2(int(line.x), cell.y), 0).r;
	float wz = texelFetch(plan, ivec2(cell.x, int(line.y)), 0).g;
	bool woods = here.b > 3.5;
	float urban = step(0.5, max(woods ? 0.0 : here.b, max(step(20.0, wx), step(20.0, wz))));
	vec4 r = vec4(abs(g.x) - wx * 0.5, abs(g.y) - wz * 0.5, 1e4, 1e4); // distance to each street's kerb
	if (wx < 1.0) r.x = 1e4;
	if (wz < 1.0) r.y = 1e4;
	vec2 ab = BLVD_B - BLVD_A;
	float ab_len = length(ab);
	vec2 ad = ab / ab_len;
	float bs = dot(p - BLVD_A, ad);
	float ba = dot(p - BLVD_A, vec2(-ad.y, ad.x));
	if (bs > 0.0 && bs < ab_len) r.z = abs(ba) - BLVD_W * 0.5;
	float ca = to_shore - COAST_ROAD;
	if (p.x < COAST_END) r.w = abs(ca) - COAST_W * 0.5;
	vec2 pw = p + vec2(floor(n2(p * 0.004) * 5.0), floor(n2(p.yx * 0.005 + 7.0) * 6.0)) * 60.0 - 150.0; // stepped, uneven yard boundary
	float port = step(port_rect.x, p.x) * step(pw.x, port_rect.z - 60.0) * step(port_rect.y + 100.0, pw.y);
	bool seaside = to_shore < COAST_ROAD - COAST_W * 0.5 && p.x < COAST_END; // nothing but the coast road crosses the promenade
	if (seaside) r.xyz = vec3(1e4);
	if (port > 0.5) { // only the avenues run into the yards, and stop short of the quay
		if (wx < 39.0 || to_shore < 430.0) r.x = 1e4;
		if (wz < 39.0 || to_shore < 430.0) r.y = 1e4;
		r.zw = vec2(1e4);
	}
	float kerb = min(min(r.x, r.y), min(r.z, r.w));
	float on_road = step(kerb, 0.0);
	float walk = step(kerb, 7.5) * (1.0 - on_road) * urban;

	float grain = n2(p * 0.35) * 0.5 + n2(p * 2.1) * 0.5;
	grain = mix(grain, 0.5, smoothstep(0.5, 3.0, px));
	float broad = n2(p * 0.021);
	// lots: paved yards split by alleys, parks with paths and a pond, plazas, fields outside the city
	vec2 in_lot = (fract(q) - 0.5) * block;
	vec3 paved = mix(vec3(0.075, 0.075, 0.072), vec3(0.15, 0.145, 0.13), grain * 0.6 + broad * 0.4);
	float alley = min(abs(in_lot.x + (here.a - 0.5) * 60.0), abs(in_lot.y + (fract(here.a * 7.0) - 0.5) * 60.0));
	paved *= mix(1.0, 0.55, step(alley, 4.0));
	paved = mix(paved, vec3(0.03, 0.05, 0.022), step(0.62, n2(p * 0.045 + 40.0)) * step(4.0, alley)); // yards and gardens
	vec3 grass = mix(vec3(0.022, 0.042, 0.018), vec3(0.05, 0.078, 0.03), broad * 0.6 + grain * 0.4);
	float path = min(abs(length(in_lot) - 62.0), abs(in_lot.x * 0.7 + in_lot.y * 0.7 + 18.0 * sin(in_lot.x * 0.05)));
	vec3 park = mix(grass, vec3(0.16, 0.14, 0.10), 1.0 - smoothstep(1.6, 2.6, path));
	float pond = 1.0 - smoothstep(0.9, 1.0, length((in_lot - vec2(18.0, -14.0)) / vec2(38.0, 24.0)) + 0.25 * (broad - 0.5));
	float tile = step(0.06, min(fract(in_lot.x / 7.0), fract(in_lot.y / 7.0)));
	vec3 plaza = vec3(0.17, 0.16, 0.15) * mix(0.8, 0.7 + 0.3 * tile, 1.0 - smoothstep(0.3, 1.2, px)) * (0.85 + 0.3 * step(length(in_lot), 34.0));
	vec2 fq = q * 2.6 + vec2(floor(q.y * 1.3) * 0.37, 0.0);
	vec3 field = mix(vec3(0.028, 0.042, 0.02), vec3(0.07, 0.062, 0.035), h(floor(fq)) * 0.8 + 0.2 * grain);
	vec2 hedge = abs(fract(fq) - 0.5);
	field = mix(field, vec3(0.014, 0.022, 0.012), step(0.485, max(hedge.x, hedge.y)));
	vec2 rim = min(p - vec2(-4800.0, -8400.0), vec2(4800.0 - p.x, 1e4)); // fields melt into the hills around the city
	field = mix(vec3(0.03, 0.045, 0.025), field, smoothstep(0.0, 700.0, min(rim.x, min(rim.y, 4800.0 - p.x)) + 300.0 * (broad - 0.5)));
	float trail = abs(in_lot.x * 0.6 + in_lot.y * 0.8 + 30.0 * sin(p.x * 0.013 + p.y * 0.009));
	vec3 wood = mix(vec3(0.016, 0.024, 0.012), vec3(0.045, 0.045, 0.025), broad * 0.5 + grain * 0.5);
	wood = mix(wood, vec3(0.10, 0.085, 0.06), (1.0 - smoothstep(1.2, 2.2, trail)) * thin_px(px));
	vec3 lot = woods ? wood : here.b < 0.5 ? field : (here.b < 1.5 ? paved : (here.b < 2.5 ? park : plaza));
	float water = here.b > 1.5 && here.b < 2.5 ? pond : 0.0;

	vec3 asphalt = vec3(0.035, 0.037, 0.04) * (0.8 + 0.4 * grain);
	vec3 c = mix(lot, asphalt, on_road);
	c = mix(c, vec3(0.2, 0.2, 0.19), walk);
	bool by_x = r.x < r.y;
	vec2 sq = by_x ? vec2(r.x, q.y * block) : vec2(r.y, q.x * block); // metres behind the kerb, metres along
	vec3 bump = vec3(0.0, 0.0, 1.0);
	float lots = (1.0 - on_road) * (1.0 - walk);
	float soft = lots * (woods ? step(2.2, trail) : here.b > 1.5 && here.b < 2.5 ? step(2.0, path) : (here.b < 0.5 ? 1.0 : (here.b < 1.5 ? step(0.62, n2(p * 0.045 + 40.0)) * step(4.0, alley) : 0.0)));
	if (fine > 0.0) {
		if (on_road > 0.5) {
			vec3 t = textureGrad(asphalt_d, p / 3.1, dx / 3.1, dy / 3.1).rgb;
			float big = textureGrad(asphalt_d, p.yx / 17.0, dx.yx / 17.0, dy.yx / 17.0).g;
			vec2 patch_id = floor(p / vec2(7.0, 11.0));
			vec2 patch_f = fract(p / vec2(7.0, 11.0));
			float tar = step(0.9, h(patch_id)) * step(0.12, patch_f.x) * step(patch_f.x, 0.5 + 0.4 * h(patch_id + 2.0)) * step(0.2, patch_f.y) * step(patch_f.y, 0.75);
			c = mix(c, t * (0.35 + 0.9 * big) * mix(0.24, 0.20, tar), fine);
			c = mix(c, c * clamp(1.0 + (dot(t, vec3(0.333)) - 0.22) * 3.0, 0.45, 1.8), fine);
			bump = textureGrad(asphalt_n, p / 3.1, dx / 3.1, dy / 3.1).xyz * 2.0 - 1.0;
			c *= mix(1.0, 0.45, smoothstep(-0.55, -0.35, kerb) * fine); // gutter
			vec2 drain = vec2(kerb + 0.33, mod(sq.y, 24.0) - 12.0);
			c *= 1.0 - 0.85 * fine * step(abs(drain.x), 0.24) * step(abs(drain.y), 0.4) * step(0.45, fract(drain.y * 9.0));
			vec2 hole = vec2(kerb + 4.2, mod(sq.y + 60.0 * h(line), 48.0) - 24.0);
			float ring = length(hole);
			c = mix(c, vec3(0.05) * (0.6 + 0.6 * step(0.5, fract(hole.x * 9.0)) * step(0.5, fract(hole.y * 9.0))), fine * step(ring, 0.36));
			c *= 1.0 - 0.6 * fine * step(abs(ring - 0.38), 0.03);
		} else {
			vec3 t = textureGrad(pave_d, p / 2.6, dx / 2.6, dy / 2.6).rgb;
			vec3 g_t = textureGrad(grass_d, p / 2.8, dx / 2.8, dy / 2.8).rgb;
			bump = textureGrad(pave_n, p / 2.6, dx / 2.6, dy / 2.6).xyz * 2.0 - 1.0;
			float luma = dot(t, vec3(0.333)) * 3.2;
			c = mix(c, c * (0.35 + 0.65 * luma), fine);
			c = mix(c, g_t * vec3(0.30, 0.36, 0.26) * (0.5 + broad), fine * soft);
			if (walk > 0.5) {
				vec2 slab_f = vec2(sq.x, sq.y + 0.6 * mod(floor(sq.x / 1.2), 2.0)) / 1.2;
				vec2 joint = abs(fract(slab_f) - 0.5);
				c *= mix(1.0, (0.78 + 0.4 * h(floor(slab_f))) * (1.0 - 0.6 * step(0.485, max(joint.x, joint.y))), fine);
				vec2 stud = fract(vec2(sq.x, sq.y) * 5.0) - 0.5;
				float guide = step(abs(sq.x - 1.7), 0.3); // tactile paving
				c = mix(c, vec3(0.34, 0.24, 0.05) * (0.65 + 0.5 * step(length(stud), 0.3)) * (0.7 + 0.5 * luma), guide * fine * 0.8);
				vec2 pit = abs(vec2(sq.x - 6.0, mod(sq.y + 30.0, 60.0) - 30.0)); // tree pits
				float pm = max(pit.x, pit.y);
				c = mix(c, vec3(0.035, 0.027, 0.018), fine * step(pm, 0.85));
				c = mix(c, vec3(0.05), fine * step(0.85, pm) * step(pm, 1.0));
				c = mix(c, vec3(0.30, 0.295, 0.28), fine * step(sq.x, 0.32)); // kerb stone
				c *= 1.0 - 0.6 * fine * step(sq.x, 0.32) * step(0.48, abs(fract(sq.y) - 0.5));
			} else if (here.b > 0.5 && here.b < 1.5 && soft < 0.5) { // parking bays along the alleys
				float ax = abs(in_lot.x + (here.a - 0.5) * 60.0);
				float az = abs(in_lot.y + (fract(here.a * 7.0) - 0.5) * 60.0);
				float bay = ax < az ? step(4.0, ax) * step(ax, 9.0) * step(0.47, abs(fract(in_lot.y / 2.7) - 0.5)) : step(4.0, az) * step(az, 9.0) * step(0.47, abs(fract(in_lot.x / 2.7) - 0.5));
				c = mix(c, vec3(0.34), fine * bay * 0.7 * smoothstep(0.25, 0.5, luma));
			}
		}
	}
	// river with stone embankments; streets that reach it cross on bridges
	float rd = river_dist(p);
	float river = step(rd, RIVER_W) * (1.0 - port);
	float quay = step(rd, RIVER_W + 12.0) * (1.0 - river) * (1.0 - on_road) * (1.0 - port);
	c = mix(c, vec3(0.17, 0.165, 0.15) * (0.85 + 0.3 * grain), quay);
	water = max(water * (1.0 - on_road) * (1.0 - walk), river * (1.0 - on_road));
	float ld = city_lake(p) + 5.0 * (n2(p * 0.05) - 0.5);
	c = mix(c, mix(vec3(0.05, 0.045, 0.03), vec3(0.11, 0.10, 0.07), grain), (1.0 - smoothstep(4.0, 13.0, ld)) * (1.0 - on_road)); // bank
	c = mix(c, vec3(0.16, 0.14, 0.11), (1.0 - smoothstep(1.4, 2.2, abs(ld - 22.0))) * thin_px(px) * (1.0 - on_road)); // path around it
	float lake = 1.0 - smoothstep(-0.6, 0.6, ld);
	water = max(water, lake);
	float bridge = river * on_road * step(-1.6, kerb); // parapet
	c = mix(c, vec3(0.3, 0.29, 0.27), bridge);
	vec2 slab = floor(p / vec2(75.0, 120.0)); // the yard: concrete bays of different age, crane rails along the quay
	vec3 yard = vec3(0.12, 0.12, 0.115) * (0.6 + 0.6 * h(slab)) * (0.85 + 0.3 * grain);
	yard *= 1.0 - 0.5 * (step(abs(to_shore - 20.0), 0.6) + step(abs(to_shore - 44.0), 0.6));
	c = mix(c, yard, port * (1.0 - on_road));
	// beach west of the cape, paved promenade east of it
	float sandy = 1.0 - smoothstep(-900.0, -500.0, p.x + 120.0 * (broad - 0.5));
	float strip = (1.0 - port) * (seaside ? 1.0 : 0.0) * (1.0 - river);
	float beach = strip * sandy * (1.0 - smoothstep(beach_w * 0.85, beach_w, to_shore + 14.0 * (broad - 0.5)));
	vec3 sand = mix(vec3(0.33, 0.29, 0.21), vec3(0.15, 0.13, 0.10), 1.0 - smoothstep(0.0, 34.0, to_shore + 16.0 * broad));
	c = mix(c, vec3(0.18, 0.17, 0.155) * (0.8 + 0.3 * tile * step(px, 0.8)), strip * (1.0 - beach) * (1.0 - on_road));
	c = mix(c, sand * (0.85 + 0.3 * grain), beach);

	float eye = distance(wpos, CAMERA_POSITION_WORLD);
	float bodies = 1.0 - smoothstep(CAR_RANGE - 45.0, CAR_RANGE - 15.0, eye);
	vec4 sx = street(p, vec2(0.0, 1.0), g.x, p.y, q.y * block, int(line.x), wx, px, bodies);
	vec4 sz = street(p, vec2(1.0, 0.0), g.y, p.x, q.x * block, int(line.y) + 50, wz, px, bodies);
	vec4 sb = r.z < 1e3 ? street(p, ad, ba, bs, bs + 10.0, 101, BLVD_W, px, bodies) : vec4(0.0);
	vec4 sc = r.w < 1e3 ? street(p, vec2(1.0, 0.0), ca, p.x, p.x, 103, COAST_W, px, bodies) : vec4(0.0);
	sc.x *= step(ca, 0.0); // lamps on the sea side only
	sx *= step(r.x, 1e3); sz *= step(r.y, 1e3);
	// lane marks and traffic only on the street that owns this spot: no lines through a crossing
	float crossing = step(1.5, step(r.x, 0.0) + step(r.y, 0.0) + step(r.z, 0.0) + step(r.w, 0.0));
	vec4 lights = sx * step(r.x, 0.0) + sz * step(r.y, 0.0) + sb * step(r.z, 0.0) + sc * step(r.w, 0.0);
	float thin = 1.0 - smoothstep(0.4, 1.5, px); // marks thinner than a pixel fade out
	float shade = clamp(-lights.w * 0.125, 0.0, 1.0);
	float junction = 0.0; // metres of road before a crossing: zebra, stop line, no lane marks
	float zebra = 0.0;
	if (wx > 15.0 && wz > 15.0 && r.z > 0.0 && r.w > 0.0 && seaside == false && port < 0.5) {
		float d = r.x < 0.0 ? r.y : (r.y < 0.0 ? r.x : 1e3);
		float a = r.x < 0.0 ? g.x : g.y;
		float b = r.x < 0.0 ? g.y : g.x;
		junction = step(d, 8.2);
		zebra = step(2.6, d) * step(d, 6.2) * step(0.5, fract(a / 1.1)) + step(abs(d - 7.8), 0.2) * step(a * b, 0.0);
	}
	float worn = mix(1.0, 0.45 + 0.75 * smoothstep(0.25, 0.6, n2(p * 1.7) * 0.6 + n2(p * 9.0) * 0.4), fine);
	float paint = clamp(lights.w, 0.0, 1.0) * (1.0 - junction) + min(zebra, 1.0) * on_road;
	c = mix(c, vec3(0.50, 0.48, 0.43), min(paint, 1.0) * worn * (1.0 - crossing) * thin * urban * 0.85);
	c *= 1.0 - 0.8 * shade * (1.0 - crossing);
	// rain: puddles that mirror the lightning and the lamps
	float puddle = on_road * smoothstep(0.45, 0.85, n2(p * 0.07) * 0.65 + n2(p * 0.23 + 5.0) * 0.35) * 0.8;
	c = mix(c * (1.0 - 0.5 * puddle), vec3(0.006, 0.012, 0.022), water);
	ALBEDO = c;
	float wet = max(on_road, walk * 0.75) * (0.55 + 0.45 * broad); // the whole street shines in the rain
	ROUGHNESS = mix(mix(mix(0.9, 0.34, wet), 0.05, puddle), 0.08, water);
	vec3 n = vec3(bump.x, 0.0, -bump.y) * fine * 0.75 * (1.0 - puddle) * (1.0 - water);
	if (px < 0.05) n.xz += (ripple(p * 2.1, 0.0) + ripple(p * 3.3 + 4.0, 5.0)) * 0.09 * (0.25 + puddle) * wet * (1.0 - px / 0.05);
	if (water > 0.5 && px < 6.0) { // small waves, enough to break the mirror
		vec2 wv = vec2(n2(p * 0.22 + TIME * 0.5) - n2(p * 0.22 + vec2(1.3, 0.0) + TIME * 0.5), n2(p.yx * 0.27 - TIME * 0.45) - n2(p.yx * 0.27 + vec2(1.3, 0.0) - TIME * 0.45));
		n.xz += wv * 0.10 * (1.0 - smoothstep(2.0, 6.0, px));
	}
	n.y = 1.0;
	n = normalize(n);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	SPECULAR = 0.4;
	float power = night * (1.0 - blackout) * (1.0 - state_at(p).g);
	float pools = max(max(sx.x, sz.x) * urban, max(sb.x, sc.x)) * (1.0 - water);
	vec3 e = vec3(1.0, 0.55, 0.22) * pools * power * (0.02 + 1.6 * c.r + 0.06 * puddle);
	// mirror image of the lamps: the reflected ray is followed up to lamp height for a fan of tilts (a rough wet
	// surface smears it into the long vertical streaks of a night street)
	if (px < 1.2 && power > 0.0 && wet + puddle > 0.05 && water < 0.5) {
		vec3 view = normalize(wpos - CAMERA_POSITION_WORLD);
		vec3 rr = reflect(view, normalize(vec3(n.x * 0.35, 1.0, n.z * 0.35)));
		float fres = 0.05 + 0.95 * pow(1.0 - clamp(-view.y, 0.0, 1.0), 4.0);
		float sum = 0.0;
		for (int i = 0; i < 8; i++) {
			float tilt = mix(0.6, 1.9, (float(i) + 0.8 * h(floor(FRAGCOORD.xy))) / 8.0);
			vec2 at = p + rr.xz / max(rr.y * tilt, 0.02) * 9.0;
			vec2 aq = (city_warp(at) - plan_origin) / block;
			vec2 ag = (aq - line) * block;
			float hit = 0.0;
			if (wx > 15.0 && r.x < 1e3) hit += heads(ag.x, aq.y * block, wx);
			if (wz > 15.0 && r.y < 1e3) hit += heads(ag.y, aq.x * block, wz);
			if (r.z < 1e3) hit += heads(dot(at - BLVD_A, vec2(-ad.y, ad.x)), dot(at - BLVD_A, ad) + 10.0, BLVD_W);
			if (r.w < 1e3) hit += heads(min(shore - at.y - COAST_ROAD, 0.0), at.x, COAST_W);
			sum += hit;
		}
		e += vec3(1.0, 0.58, 0.26) * sum * fres * power * urban * mix(0.22 * wet, 0.7, puddle);
	}
	// lamps along the embankment, and their broken reflections on the water
	float el = mod(p.y, 40.0) - 20.0;
	e *= 1.0 + clamp((n.x + n.z) * 2.4, -0.6, 1.2); // the grain of the surface catches the low light
	e += vec3(1.0, 0.62, 0.3) * quay * exp(-(el * el + pow(rd - RIVER_W - 6.0, 2.0)) / 70.0) * power * 0.12 * urban;
	float shimmer = smoothstep(0.55, 0.8, n2(vec2(p.x * 0.05, p.y * 0.5) + vec2(0.0, TIME * 0.7)));
	e += vec3(1.0, 0.55, 0.25) * river * (1.0 - on_road) * smoothstep(20.0, RIVER_W, rd) * exp(-el * el / 60.0) * shimmer * power * 0.10;
	if (ld < 60.0) { // lakes: lamps on the path, their streaks on the water, a pale sheen of sky
		vec2 lq = p.x > -900.0 ? (p - vec2(350.0, -7300.0)) / vec2(780.0, 480.0) : (p - vec2(-1300.0, -3650.0)) / vec2(330.0, 210.0);
		float around = atan(lq.y, lq.x) * (p.x > -900.0 ? 640.0 : 270.0);
		float ll = mod(around, 46.0) - 23.0;
		e += vec3(1.0, 0.62, 0.3) * exp(-(ll * ll + (ld - 22.0) * (ld - 22.0)) / 60.0) * power * 0.35;
		float broken = smoothstep(0.45, 0.8, n2(vec2(around * 0.12, ld * 0.6) + vec2(0.0, TIME * 0.6)));
		e += vec3(1.0, 0.55, 0.25) * lake * exp(ld / 26.0) * exp(-ll * ll / 30.0) * broken * power * 0.16;
		float graze = 1.0 - abs(normalize(CAMERA_POSITION_WORLD - wpos).y);
		e += vec3(0.020, 0.034, 0.062) * lake * (0.25 + graze * graze) * (0.75 + 0.5 * n2(p * vec2(0.012, 0.05) + TIME * 0.05));
	}
	vec2 mast = floor(p / 170.0); // floodlight masts over the yard: scattered, some dark
	vec2 fl = p - (mast + 0.25 + 0.5 * vec2(h(mast), h(mast + 3.0))) * 170.0;
	e += mix(vec3(0.8, 0.9, 1.0), vec3(1.0, 0.75, 0.45), step(0.5, h(mast + 8.0))) * port * power * step(0.35, h(mast + 5.0)) * exp(-dot(fl, fl) / 1100.0) * 0.07;
	float cars = night * (1.0 - 0.6 * crossing) * mix(0.4, 1.0, urban); // cars keep their own lights in a blackout
	e += (vec3(1.0, 0.92, 0.75) * lights.y + vec3(1.0, 0.06, 0.03) * lights.z) * cars;
	EMISSION = e;
}
