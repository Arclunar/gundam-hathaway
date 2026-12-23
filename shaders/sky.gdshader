shader_type sky;

// 自定义天空。三个时段共用这一支 shader，只是换 uniform。
//
// 为什么不用 ProceduralSkyMaterial：它画不出星星。
// SKY-001 (2026-12-23): real stars and lunar surface from NASA (assets/sky/CREDITS.md). The Milky Way is a soft
// painted glow, not the NASA photo: its black dust lanes and orange core read as an astrophoto, not a film night.
// The reflection cube map (AT_CUBEMAP_PASS) gets a plain, equally bright version of it.
// One shader for every map: night, day, storm (immersive) and space.

// Twinkle clock, pushed by WorldBuilder (pausable, can be pinned for A/B). It is a global uniform on purpose:
// changing a material parameter every frame would re-render the reflection cube map every frame.
global uniform float sky_clock;

uniform vec3 zenith : source_color = vec3(0.19, 0.40, 0.78);
uniform vec3 horizon : source_color = vec3(0.66, 0.78, 0.92);
uniform vec3 ground : source_color = vec3(0.30, 0.42, 0.52);
uniform float horizon_power : hint_range(0.05, 2.0) = 0.55;
uniform float ground_blend : hint_range(0.01, 1.0) = 0.18;

// 天体（太阳 / 月亮）。方向由 GDScript 写入，不用 LIGHT0_DIRECTION ——
// 那个内建量的方向约定容易搞反，自己传一个"从场景指向天体"的向量最稳。
uniform vec3 disc_dir = vec3(0.0, 0.6, -0.8);
uniform vec3 disc_color : source_color = vec3(1.0, 0.96, 0.88);
uniform float disc_amount : hint_range(0.0, 4.0) = 1.0;
uniform float disc_size : hint_range(0.0005, 0.2) = 0.012;
uniform float disc_halo : hint_range(0.0, 2.0) = 0.35;

uniform float star_amount : hint_range(0.0, 3.0) = 0.0;
uniform float star_brightness : hint_range(0.0, 8.0) = 2.6;

// 0 = vacuum: no twinkle, no extinction, stars below the horizon too.
uniform float atmosphere = 0.0;
uniform float star_coverage : hint_range(0.0, 1.0) = 1.0;
uniform float haze_strength : hint_range(0.0, 1.0) = 0.0;
// Zero by default, so space and the established night sky retain their radiance.
uniform float scatter_strength : hint_range(0.0, 1.0) = 0.0;
uniform float scatter_power : hint_range(1.0, 32.0) = 8.0;
uniform vec3 scatter_color : source_color = vec3(1.0, 0.84, 0.66);

uniform float moon = 0.0; // 1: the disc is the Moon, 0: the Sun
uniform float cirrus : hint_range(0.0, 1.0) = 0.0; // thin high cloud, lit from the disc
uniform float nebula = 0.0; // blue dust band of the Axis / colony maps (cube map: it is part of their ambient light)
uniform float storm_veil : hint_range(0.0, 1.0) = 0.0; // immersive: clouds building up
uniform float sky_flash : hint_range(0.0, 2.0) = 0.0; // immersive: lightning on the cloud deck
uniform sampler2D star_table : filter_nearest, repeat_disable; // 6 cube faces x 128 cells: offset xy, magnitude, warmth
uniform sampler2D moon_map : filter_linear_mipmap, repeat_disable; // near side: normal xy, sqrt albedo
uniform sampler2D cirrus_map : filter_linear_mipmap, repeat_enable;

// World -> celestial (x RA 6h, y north pole, z RA 0h). Seen from 12 S with the galactic centre up: columns are the
// world axes in celestial coordinates, baked by work/sky/SKY-001/sky001_bake_textures.py.
const mat3 CELESTIAL = mat3(vec3(-0.06981, -0.95477, 0.28905), vec3(-0.53824, -0.20791, -0.81674), vec3(0.83989, -0.21259, -0.49938));
// Moon phase: light direction in the frame of the disc (x right, y up, z to the viewer).
const vec3 MOON_LIGHT = vec3(0.56, 0.16, 0.813);

// Galactic north pole and centre, in the celestial frame above.
const vec3 GAL_POLE = vec3(-0.198, 0.456, -0.868);
const vec3 GAL_CENTRE = vec3(-0.873, -0.484, -0.055);

// The Milky Way as film paints it: a broad, cool glow, brighter towards the centre, with soft cloud and a faint rift.
vec3 soft_galaxy(vec3 c, float px) {
	float b = dot(c, GAL_POLE); // sin of galactic latitude
	float l = atan(dot(c, cross(GAL_POLE, GAL_CENTRE)), dot(c, GAL_CENTRE)); // 0 at the centre
	float core = pow(0.5 + 0.5 * cos(l), 2.0);
	float glow = exp(-pow(b / (0.10 + 0.08 * core), 2.0)) * (0.30 + 0.70 * core);
	if (glow < 0.002) { return vec3(0.0); }
	vec2 g = vec2(l / TAU * 4.0, b * 2.2); // 4 whole repeats around: no seam
	float lod = max(log2(1024.0 * px * 2.2), 0.0) + 1.5; // kept blurry on purpose
	float cloud = textureLod(cirrus_map, g, lod).r;
	float fine = textureLod(cirrus_map, g * 3.0 + 0.37, lod).r;
	float rift = exp(-pow((b + 0.015 * sin(l * 3.0)) / (0.025 + 0.02 * core), 2.0)) * smoothstep(-0.2, 0.6, cos(l));
	float body = glow * (0.55 + 0.6 * cloud) * (1.0 - 0.40 * rift * smoothstep(0.3, 0.7, fine));
	return mix(vec3(0.62, 0.74, 1.0), vec3(0.92, 0.90, 0.88), core * 0.5) * body;
}

float hash13(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

// One star per cell; the four nearest cells are enough because a star never spreads past half a cell.
vec3 real_stars(vec3 c, float px, float up) {
	vec3 a = abs(c);
	int ax = a.x > a.y && a.x > a.z ? 0 : (a.y > a.z ? 1 : 2);
	vec3 q = ax == 0 ? c : (ax == 1 ? c.yzx : c.zxy); // main axis first
	float side = q.x < 0.0 ? -1.0 : 1.0;
	int face = ax * 2 + (side < 0.0 ? 1 : 0);
	ivec2 base = ivec2(floor((q.yz / abs(q.x) * 0.5 + 0.5) * 128.0 - 0.5));
	float faintest = mix(5.3, 8.6, star_coverage); // the map decides how many stars it wants
	float low = atmosphere * (1.0 - smoothstep(0.05, 0.75, up));
	vec3 sum = vec3(0.0);
	for (int k = 0; k < 4; k++) {
		ivec2 cell = base + ivec2(k & 1, k >> 1);
		if (min(cell.x, cell.y) < 0 || max(cell.x, cell.y) > 127) { continue; }
		vec4 t = texelFetch(star_table, ivec2(cell.x, face * 128 + cell.y), 0);
		if (t.b < 0.002) { continue; }
		float mag = 8.6 - t.b * 10.2;
		float seen = smoothstep(faintest + 0.3, faintest - 0.5, mag);
		if (seen <= 0.0) { continue; }
		vec3 at = normalize(vec3(side, (vec2(cell) + t.rg) / 128.0 * 2.0 - 1.0));
		float power = pow(10.0, -0.4 * 0.60 * (mag - 2.0)); // film response: compressed, or only Sirius would show
		float width = max(px * 0.72, 0.00040) * (1.0 + 0.22 * min(power, 4.0));
		vec3 off = at - q;
		float r2 = dot(off, off) / (width * width);
		float glow = exp(-r2) + 0.030 * min(power, 3.0) * exp(-r2 * 0.09);
		float seed = fract(float(cell.x) * 0.618 + float(cell.y) * 0.367 + float(face) * 0.21);
		float shimmer = sin(sky_clock * (5.0 + 6.0 * seed) + seed * 90.0) * sin(sky_clock * (2.3 + 3.0 * seed) + seed * 41.0);
		shimmer = 1.0 + atmosphere * mix(0.10, 0.50, low) * shimmer;
		float warm = t.a * 2.0 - 1.0;
		vec3 tint = mix(vec3(0.74, 0.86, 1.0), vec3(1.0, 0.74, 0.48), smoothstep(-0.30, 0.50, warm));
		sum += tint * glow * power * shimmer * seen;
	}
	return sum;
}

// The disc: Moon with relief along the terminator, or a small hard Sun. Returns colour, a = how much it covers.
vec4 disc_surface(vec3 d, vec3 axis, float radius, float px) {
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), axis)); // same handedness as the screen
	vec3 top = cross(axis, right);
	vec2 m = vec2(-dot(d, right), dot(d, top)) / radius;
	float r = length(m);
	float cover = smoothstep(1.0 + px / radius, 1.0 - px / radius, r);
	if (cover <= 0.0) { return vec4(0.0); }
	if (moon < 0.5) { return vec4(disc_color * 9.0 * (0.65 + 0.35 * sqrt(max(1.0 - r * r, 0.0))), cover); }
	float lod = max(log2(512.0 * px / radius), 0.0);
	vec3 t = textureLod(moon_map, vec2(m.x, -m.y) * 0.5 + 0.5, lod).rgb;
	vec3 n = vec3(t.rg * 2.0 - 1.0, 0.0);
	n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.0));
	float mu0 = max(dot(n, MOON_LIGHT), 0.0);
	float mu = sqrt(max(1.0 - r * r, 0.0)) + 0.06;
	float lit = pow(t.b, 2.8) * 2.0 * mu0 / (mu0 + mu); // lunar surface: no limb darkening, a full bright edge
	vec3 tint = mix(vec3(1.0, 0.97, 0.92), disc_color, 0.35);
	return vec4(tint * lit * 0.62 + disc_color * t.b * 0.006, cover); // + earthshine
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = d.y;
	vec3 axis = normalize(disc_dir);
	float veil = 1.0 - storm_veil;

	float t = pow(clamp(up, 0.0, 1.0), horizon_power);
	vec3 col = mix(horizon, zenith, t);
	col = mix(col, ground, smoothstep(0.015, -ground_blend, up));

	// Broad horizon scattering and a soft lunar aureole, without a screen overlay.
	if (atmosphere > 0.5) {
		float horizon_haze = exp(-max(up, 0.0) * 5.5) * smoothstep(-0.10, 0.04, up);
		float lunar_air = pow(max(dot(d, axis), 0.0), 18.0);
		col += horizon * horizon_haze * haze_strength;
		col += disc_color * lunar_air * haze_strength * disc_amount * 0.018;
	}

	// Directional aerial glow; no full-screen color overlay and no extra cloud geometry.
	if (atmosphere > 0.5 && scatter_strength > 0.0) {
		float forward_air = pow(max(dot(d, axis), 0.0), scatter_power);
		float low_air = exp(-abs(up) * 3.0) * smoothstep(-0.05, 0.12, up);
		col += scatter_color * forward_air * low_air * scatter_strength;
	}

	if (AT_CUBEMAP_PASS) {
		// Lighting only. The night scenes were tuned against a star field of dots and a Moon 16 degrees wide: the same
		// light, spread out, so ambient stays put and nothing of the old sky shows in glass or armour.
		col += vec3(0.84, 0.90, 1.0) * mix(0.0014, 0.00053 * star_coverage * smoothstep(-0.03, 0.20, up), atmosphere) * star_amount * star_brightness * veil;
		float broad_moon = 19.0 * (disc_size * 0.85 + disc_halo / 421.0);
		col += disc_color * pow(max(dot(d, axis), 0.0), 18.0) * broad_moon * disc_amount * (1.0 - 0.85 * storm_veil);
		if (nebula > 0.0) {
			float band = exp(-pow(dot(d, normalize(vec3(0.75, -0.28, 0.45))) * 4.2, 2.0));
			float dust = 0.65 + 0.35 * sin(d.x * 43.0 + sin(d.z * 27.0) * 2.4) * sin(d.y * 32.0);
			col += vec3(0.018, 0.065, 0.115) * band * dust * nebula;
		}
	} else {
		float px = length(dFdx(d)) + 0.000001; // size of a pixel in radians
		float above = mix(1.0, smoothstep(-0.01, 0.30, up), atmosphere); // air swallows what is low
		float away = acos(clamp(dot(d, axis), -1.0, 1.0)); // angle from the disc
		float lit_disc = min(disc_amount, 1.6) * (1.0 - 0.85 * storm_veil);

		// Thin cloud: one streaky layer on a flat ceiling, drawn over the stars and lit through from behind.
		float thin = 0.0;
		if (cirrus > 0.0 && up > 0.0) {
			vec2 p = d.xz / (up + 0.16);
			float broad = textureLod(cirrus_map, p * 0.11 + sky_clock * vec2(0.00016, 0.00005), max(log2(1024.0 * px * 0.11 / (up + 0.16)), 0.0)).r;
			float fine = textureLod(cirrus_map, p.yx * 0.37 + sky_clock * vec2(0.00030, 0.0), max(log2(1024.0 * px * 0.37 / (up + 0.16)), 0.0)).r;
			thin = smoothstep(0.50, 0.92, broad * 0.72 + fine * 0.42) * cirrus * smoothstep(0.02, 0.22, up);
		}

		vec3 far = vec3(0.0);
		if (star_amount > 0.001) {
			vec3 c = CELESTIAL * d;
			float moonwash = 1.0 - 0.75 * moon * exp(-away * 3.5); // moonlit air drowns the faint band around the Moon
			far += soft_galaxy(c, px) * 0.032 * smoothstep(0.25, 0.9, star_amount) * star_brightness * moonwash;
			far += real_stars(c, px, up) * star_brightness * 0.42;
			// Airglow: the faint green layer a real night horizon has.
			col += vec3(0.0010, 0.0026, 0.0019) * atmosphere * exp(-pow((up - 0.13) / 0.10, 2.0)) * star_amount;
			far *= min(star_amount, 1.4) * above * veil * (1.0 - 0.80 * min(thin, 1.0));
		}

		if (disc_amount > 0.001) {
			float radius = sqrt(2.0 * disc_size) * mix(0.10, 0.26, moon); // the old disc was 16 degrees wide
			vec4 body = away < radius * 1.2 ? disc_surface(d, axis, radius, px) : vec4(0.0);
			far *= 1.0 - body.a; // no stars in front of the dark limb
			col += body.rgb * body.a * lit_disc * (1.0 - 0.45 * min(thin, 1.0));
			float outside = max(away - radius * 0.6, 0.0);
			float rim = mix(0.55, 0.050, moon);
			vec3 air = disc_color * (exp(-outside * 42.0) * rim + exp(-outside * 9.0) * rim * 0.20) * mix(0.25, 1.0, atmosphere);
			// Corona: thin cloud splits the light into a pale disc with a brown-red edge.
			float ring = outside / (radius * 2.2 + 0.012);
			vec3 corona = mix(vec3(0.85, 0.93, 1.0), vec3(1.0, 0.62, 0.36), smoothstep(0.45, 1.0, ring)) * smoothstep(1.35, 0.35, ring);
			air += corona * disc_color * (thin * 0.16 + storm_veil * 0.055) * mix(1.0, 0.5, atmosphere * (1.0 - moon));
			col += air * (0.6 + disc_halo) * lit_disc * (1.0 - smoothstep(0.0, -0.05, up) * atmosphere);
		}
		col += far;

		if (thin > 0.0) {
			vec3 sheet = mix(horizon, zenith, 0.35) * mix(1.25, 0.7, moon) + disc_color * lit_disc * (0.012 + 0.13 * exp(-away * 3.2)) * mix(2.4, 1.0, moon);
			col = mix(col, sheet, min(thin, 1.0) * 0.75);
		}
	}
	col += (hash13(vec3(FRAGCOORD.xy, 7.0)) - 0.5) * 0.0004; // dither: a dark gradient bands in 8 bit
	col *= 1.0 - 0.35 * storm_veil; // heavy overcast darkens the whole vault
	col += vec3(0.42, 0.48, 0.66) * sky_flash * (0.35 + 0.65 * smoothstep(-0.05, 0.5, up)); // lightning lights the cloud deck

	COLOR = col;
}
