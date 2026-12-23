shader_type spatial;
// 12-23 user: rooftop equipment of the coastal city (scripts/immersive/immersive_city_roofs.gd). COLOR = paint,
// UV2.x = kind (0 plain, 1 lit sign, 2 door lamp, 3 blinking aviation light), UV2.y = random per prop.
// Signs: UV in metres from the bottom-left corner, COLOR.rg = size / 32 m; a dark-bordered panel with a neon frame and two lines of blocky glyphs (no real text).
// lit: two shared materials (on / off) swapped by Building.set_light - no instance uniform, the city already fills
// the instance-uniform buffer ("Too many instances using shader instance variables").
uniform float lit = 1.0;
varying flat int kind;
varying float rnd;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec3 hue(float r) { return 0.5 + 0.5 * cos(6.2832 * (vec3(0.0, 0.33, 0.67) + r)); }

void vertex() {
	kind = int(UV2.x + 0.5);
	rnd = UV2.y;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.85;
	vec3 e = vec3(0.0);
	if (kind == 1) {
		// one or two lines of big blocky glyphs (no real text); neon on a dark board, or a backlit light box
		vec2 m = UV;
		vec2 size = COLOR.rg * 32.0;
		float lines = size.y > 4.5 && h(vec2(rnd, 9.0)) < 0.6 ? 2.0 : 1.0;
		float gh = (size.y - 0.8) / lines; // glyph height
		vec2 g = vec2((m.x - 0.4) / (gh * 0.92), (m.y - 0.4) / gh);
		vec2 id = floor(g);
		vec2 f = fract(g);
		vec2 s = floor(vec2(f.x * 4.0, f.y * 5.0));
		float stroke = step(0.5, h(s + id * 7.3 + rnd * 31.0)) * step(0.1, f.x) * step(f.x, 0.9) * step(0.08, f.y) * step(f.y, 0.92);
		float inside = step(0.4, m.x) * step(m.x, size.x - 0.4) * step(0.4, m.y) * step(m.y, size.y - 0.4) * step(id.x + 1.0, (size.x - 0.8) / (gh * 0.92));
		float glyphs = stroke * inside * (1.0 - step(0.85, h(id + rnd * 5.0)));
		vec2 in_ = min(m, size - m); // metres to the nearest edge
		float tube = step(abs(min(in_.x, in_.y) - 0.18), 0.06);
		vec2 dm = fwidth(m);
		float far_ = smoothstep(0.1, 0.35, max(dm.x, dm.y)); // glyphs a few pixels big: their average
		vec3 c = mix(hue(rnd), vec3(1.0, 0.95, 0.85), step(0.75, h(vec2(rnd, 3.0))));
		vec3 neon = hue(rnd + 0.5) * 0.06 + c * mix(glyphs * 2.4 + tube * 1.5, 0.8, far_);
		vec3 board = mix(vec3(1.0, 0.97, 0.9), hue(rnd + 0.2), 0.15) * 0.45;
		vec3 ink = mix(vec3(0.9, 0.08, 0.05), vec3(0.05, 0.18, 0.75), step(0.5, h(vec2(rnd, 23.0)))) * 0.35; // red or blue lettering
		vec3 box = mix(mix(board, ink, glyphs), mix(board, ink, 0.3), far_);
		float flick = 1.0 - 0.6 * step(0.88, rnd) * step(0.93, h(vec2(floor(TIME * 12.0), rnd))); // one sign in eight stutters
		e = mix(neon, box, step(0.62, h(vec2(rnd, 17.0)))) * flick;
		ALBEDO = vec3(0.02);
	} else if (kind == 2) {
		e = vec3(1.0, 0.72, 0.42) * 3.0;
	} else if (kind == 3) {
		e = vec3(1.0, 0.05, 0.03) * 6.0 * step(0.55, fract(TIME * 0.75 + rnd));
	}
	// fill: the walls get the city's light from immersive_city_light; boxes in moonlight alone go black on the shaded side
	float up = NORMAL.y; // view space, near enough for a soft term
	e += ALBEDO * mix(vec3(0.05, 0.035, 0.025), vec3(0.035, 0.045, 0.07), 0.5 + 0.5 * up) * float(kind == 0);
	EMISSION = e * lit;
}
