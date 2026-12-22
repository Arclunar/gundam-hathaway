// Night light on the coastal-city facades, shared by the near overlay and the distant stand-ins so both show the
// same lit windows: world-space pane grid (whole office floors tend to be on together), warm street light on the
// lowest floors, fire glow inside damaged floors. Panes smaller than a few pixels merge into larger ones, then into an average (no sparkle).
instance uniform float lit : instance_index(0) = 1.0;
instance uniform float seed : instance_index(1) = 0.0;
instance uniform float burn : instance_index(2) = 0.0;
instance uniform float yaw : instance_index(3) = 0.0; // of the building: panes follow its own walls
uniform float floor_h = 3.6;
uniform float pane_w = 2.8;
uniform float ground_y = 5.0;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

// A room behind the glass: the view ray is followed to the first wall of a box w x hh x deep. at = metres in the
// pane's cell, d = ray in (along, up, into the wall). Returns the brightness of what it hits.
vec3 room(vec2 at, vec3 d, float w, float hh, float deep, float r) {
	d.z = max(d.z, 0.02);
	float tx = ((d.x > 0.0 ? w : 0.0) - at.x) / (abs(d.x) < 1e-4 ? 1e-4 : d.x);
	float ty = ((d.y > 0.0 ? hh : 0.0) - at.y) / (abs(d.y) < 1e-4 ? 1e-4 : d.y);
	float tz = deep / d.z;
	float t = min(min(tx, ty), tz);
	vec3 p = vec3(at, 0.0) + d * t;
	vec3 wall = mix(vec3(0.62, 0.56, 0.48), vec3(0.46, 0.54, 0.60), fract(r * 9.7)) * (0.75 + 0.4 * fract(r * 23.0));
	float lamp = 1.35 - 0.16 * length(p - vec3(w * 0.5, hh, deep * 0.5));
	if (t == ty) {
		if (d.y > 0.0) return wall * 0.8 + 2.2 * step(abs(p.x - w * 0.5), w * 0.22) * step(abs(p.z - deep * 0.45), deep * 0.13); // ceiling lamp
		return vec3(0.24, 0.17, 0.11) * lamp;
	}
	if (t == tz) {
		float frame = step(abs(p.x / w - 0.25 - 0.5 * fract(r * 5.3)), 0.13) * step(abs(p.y - hh * 0.56), hh * 0.14); // picture / screen
		float item = h(vec2(floor(p.x * 1.4), r * 91.0));
		float furn = step(p.y, 0.45 + 1.1 * item * step(0.35, item));
		return mix(mix(wall, vec3(0.25, 0.4, 0.55), frame * 0.7), vec3(0.13, 0.09, 0.07), furn * 0.85) * lamp;
	}
	return wall * 0.72 * lamp;
}

// Ground floor: shop windows with goods, a lit sign above each, dark shutters in between.
vec3 shops(vec2 at, vec3 d, float px) {
	float id = floor(at.x / 8.4);
	float r = h(vec2(id, seed + 0.5));
	vec2 f = vec2(at.x - id * 8.4, at.y);
	vec3 hue = 0.5 + 0.5 * cos(6.2832 * (vec3(0.0, 0.33, 0.67) + h(vec2(id, seed + 7.0))));
	hue = mix(vec3(1.0, 0.85, 0.6), hue, 0.75);
	if (r < 0.3 || f.x < 0.4 || f.x > 8.0) return vec3(0.0);
	vec3 c = vec3(0.0);
	if (f.y > 0.35 && f.y < 2.9) {
		float bar = step(0.05, abs(mod(f.x + 0.2, 1.9) - 0.95) * -1.0 + 0.95);
		c = room(vec2(f.x - 0.4, f.y), d, 7.6, 3.2, 5.0, r) * bar * 0.55;
		c *= 0.8 + 0.5 * step(0.5, h(floor(vec2(f.x * 1.7, f.y * 2.2)) + id));
	} else if (f.y > 3.1 && f.y < 3.95) { // sign: strokes of light on a coloured box
		vec2 g = vec2(f.x * 1.7, (f.y - 3.1) / 0.85);
		float stroke = step(0.42, h(floor(vec2(g.x * 5.0, g.y * 5.0)) + id * 3.0)) * step(0.16, fract(g.x)) * step(0.18, g.y) * step(g.y, 0.82) * step(1.0, f.x) * step(f.x, 7.0);
		c = hue * (0.35 + 1.5 * mix(stroke, 0.4, smoothstep(0.04, 0.15, px)));
	}
	return c;
}

// view = camera -> surface, world space
vec3 city_light(vec3 wpos, vec3 wnrm, vec3 view, float time) {
	float vertical = 1.0 - smoothstep(0.25, 0.5, abs(wnrm.y));
	if (vertical <= 0.0) return vec3(0.0);
	float cy = cos(yaw); float sy = sin(yaw);
	vec2 lp = vec2(cy * wpos.x - sy * wpos.z, sy * wpos.x + cy * wpos.z);
	vec2 ln = vec2(cy * wnrm.x - sy * wnrm.z, sy * wnrm.x + cy * wnrm.z);
	vec2 lv = vec2(cy * view.x - sy * view.z, sy * view.x + cy * view.z);
	bool face_x = abs(ln.x) > abs(ln.y);
	float along = face_x ? lp.y : lp.x;
	vec3 ray = vec3(face_x ? lv.y : lv.x, view.y, -(face_x ? lv.x * sign(ln.x) : lv.y * sign(ln.y)));
	float up = wpos.y - ground_y;
	vec2 cell = vec2(along / pane_w, (up - 4.0) / floor_h);
	vec2 fw = fwidth(cell);
	float px = max(fw.x, fw.y);
	cell /= exp2(ceil(log2(max(px * 1.6, 1.0)))); // distant panes merge in powers of two: always a few pixels wide
	float far = smoothstep(2.0, 6.0, px);
	vec2 id = floor(cell);
	vec2 f = fract(cell);
	float pane = step(0.18, f.x) * step(f.x, 0.82) * step(0.25, f.y) * step(f.y, 0.8) * step(0.0, id.y);
	float r = h(id + seed * 17.0);
	float row = h(vec2(id.y, seed * 3.1));
	float on = step(0.68, r * 0.6 + row * 0.4);
	vec3 tint = mix(vec3(1.0, 0.70, 0.38), vec3(0.72, 0.84, 1.0), step(0.6, h(vec2(seed, 2.0)))); // homes warm, offices cool
	float level = 0.35 + 0.65 * h(id + 3.0);
	vec3 c = tint * mix(pane * on * level, 0.09, far) * lit * 0.8;
	float near = 1.0 - smoothstep(0.05, 0.16, px);
	if (near > 0.0) { // what the street light picks out of the wall: glass, frames, sills, a joint at every floor
		vec2 pf = (f - vec2(0.18, 0.25)) / vec2(0.64, 0.55);
		vec2 out_ = max(abs(pf - 0.5) - 0.5, 0.0) * vec2(pane_w * 0.64, floor_h * 0.55);
		float edge = max(out_.x, out_.y);
		float above = step(0.0, id.y);
		float street = 0.35 + 0.65 * exp(-max(up, 0.0) / 22.0);
		float frame = step(0.001, edge) * step(edge, 0.09);
		float sill = step(0.0, pf.x + 0.06) * step(pf.x, 1.06) * step(-0.12, pf.y) * step(pf.y, -0.03);
		float joint = step(abs(f.y - 0.06), 0.018);
		vec3 warm = mix(vec3(0.030, 0.040, 0.062), vec3(0.17, 0.095, 0.042), street * step(0.01, lit));
		float sheen = pow(1.0 - clamp(ray.z, 0.0, 1.0), 2.0);
		c += (warm * (0.45 * frame + 0.8 * sill + 0.28 * joint) + vec3(0.012, 0.018, 0.030) * (0.5 + 2.0 * sheen) * pane * (1.0 - on * lit) * (0.6 + 0.8 * r)) * above * near;
	}
	if (near > 0.0 && lit > 0.0) {
		if (pane * on > 0.0) { // rooms, curtains, window bars
			vec2 pf = (f - vec2(0.18, 0.25)) / vec2(0.64, 0.55);
			vec3 inner = room(f * vec2(pane_w, floor_h), ray, pane_w, floor_h, 4.2, r) * 0.95;
			float drawn = step(0.55, h(id + 21.0)) * (0.25 + 0.75 * h(id + 23.0)); // how far the curtains are closed
			float cloth = step(abs(pf.x - 0.5) * -2.0 + 1.0, drawn);
			inner = mix(inner, vec3(0.62, 0.55, 0.46) * (0.75 + 0.25 * sin(pf.x * 60.0 + r * 9.0)), cloth);
			float bars = step(0.022, abs(pf.x - 0.5)) * step(0.03, min(pf.x, 1.0 - pf.x)) * step(0.03, min(pf.y, 1.0 - pf.y)) * step(0.02, abs(pf.y - 0.72));
			c = mix(c, tint * inner * bars * level * lit, near);
		}
		if (up < 4.0 && up > 0.0) c += shops(vec2(along, up), ray, px * pane_w) * lit * near;
	}
	float hgt = max(up, 0.0);
	c += vec3(1.0, 0.52, 0.2) * mix(0.075, 0.05, near) * exp(-hgt / 14.0) * lit; // sodium street light washing up the facade
	float fire = burn * step(0.4, row) * (0.6 + 0.4 * sin(time * 9.0 + r * 30.0));
	c += vec3(1.0, 0.38, 0.1) * fire * 1.6 * mix(pane, 0.35, far);
	return c * vertical;
}
