extends RefCounted
## V2-11 (ART-003 §2.10): Xi panorama heading tape and pitch ladder.
## The reference frame (centre line, ^, < >) is fixed to the body and rolls with it; the
## graduations move with the world (compass for heading, horizon for pitch). Drawn every frame.
const INK := Color("#C8CCDC")
const CASING := Color("#0B0E1A")
const HEADING_EL := 14.0
const HEADING_WINDOW := 12.0
const PITCH_AZ := 8.0
const PITCH_WINDOW := 20.0

## Heading / pitch of the body forward, with the right-axis fallback at a vertical nose (as hud.gd).
static func attitude(body: Basis) -> Vector2:
	var f := -body.z
	var flat := Vector2(f.x, f.z)
	var heading_vec := f
	if flat.length_squared() < 0.0001: heading_vec = body.x.cross(Vector3.UP)
	return Vector2(fposmod(rad_to_deg(atan2(heading_vec.x, -heading_vec.z)), 360.0), rad_to_deg(asin(clampf(f.y, -1.0, 1.0))))

## Body-fixed direction (az right+, el up+ degrees) projected to the screen.
static func _point(h, az: float, el: float) -> Vector2:
	var local := Basis(Vector3.UP, -deg_to_rad(az)) * Basis(Vector3.RIGHT, deg_to_rad(el)) * Vector3.FORWARD
	var world: Vector3 = h.camera.global_position + h.player.global_basis * local * 900.0
	if h.camera.is_position_behind(world): return Vector2.INF
	return h.camera.unproject_position(world)

static func _seg(h, a: Vector2, b: Vector2, alpha: float, width := UILayout.LINE_STRUCT) -> void:
	if not a.is_finite() or not b.is_finite(): return
	h.draw_line(a, b, Color(CASING, 0.40 * alpha), width + 2.0, true)
	h.draw_line(a, b, Color(INK, alpha), width, true)

static func _font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI"])
	return f

static func draw(h) -> void:
	if not is_instance_valid(h.player) or not is_instance_valid(h.camera): return
	var att := attitude(h.player.global_basis)
	var font := _font()
	var font_px := maxi(int(h.size.y * 0.012), 10)
	# ---- heading tape: tick k drawn at az = k - heading, wraps 0/360
	var heading := att.x
	for k in range(int(floor(heading - HEADING_WINDOW)), int(ceil(heading + HEADING_WINDOW)) + 1):
		var az: float = wrapf(float(k) - heading, -180.0, 180.0)
		if absf(az) > HEADING_WINDOW: continue
		var fade := clampf((HEADING_WINDOW - absf(az)) / 3.0, 0.0, 1.0)
		var deg := posmod(k, 360)
		var long := deg % 5 == 0
		_seg(h, _point(h, az, HEADING_EL), _point(h, az, HEADING_EL + (0.68 if long else 0.36)), 0.75 * fade)
		if deg % 10 == 0:
			var label: String = {0: "N", 90: "E", 180: "S", 270: "W"}.get(deg, "%03d" % deg)
			var p := _point(h, az, HEADING_EL + 1.04)
			if p.is_finite(): h.draw_string(font, p - Vector2(font_px * 0.9, 0), label, HORIZONTAL_ALIGNMENT_CENTER, font_px * 1.8, font_px, Color(INK, 0.6 * fade))
	_seg(h, _point(h, 0.0, 17.0), _point(h, 0.0, 13.2), 0.7)
	var caret := _point(h, 0.0, HEADING_EL - 0.5)
	if caret.is_finite():
		var s := font_px * 0.45
		_seg(h, caret + Vector2(-s, s), caret, 0.9)
		_seg(h, caret, caret + Vector2(s, s), 0.9)
	# ---- pitch ladder: graduation P at el = P - pitch; negative pitch drawn broken
	var pitch := att.y
	for side: float in [-1.0, 1.0]:
		var p0 := int(ceil((pitch - PITCH_WINDOW) / 2.0)) * 2
		for p in range(p0, int(pitch + PITCH_WINDOW) + 1, 2):
			var el: float = float(p) - pitch
			if absf(el) > PITCH_WINDOW or absf(p) > 90: continue
			var fade := clampf((PITCH_WINDOW - absf(el)) / 4.0, 0.0, 1.0)
			var inner := 0.4 if p == 0 else 0.0
			var length := 3.0 if p == 0 else (1.8 if p % 10 == 0 else 1.12)
			var a_az := side * (PITCH_AZ + inner)
			var b_az := side * (PITCH_AZ + inner + length)
			var width := UILayout.LINE_STRUCT * (1.4 if p == 0 else 1.0)
			if p < 0:
				# Broken line: gap at 42% of the length, 18% long.
				var g0 := a_az + (b_az - a_az) * 0.42
				var g1 := a_az + (b_az - a_az) * 0.60
				_seg(h, _point(h, a_az, el), _point(h, g0, el), 0.7 * fade, width)
				_seg(h, _point(h, g1, el), _point(h, b_az, el), 0.7 * fade, width)
			else:
				_seg(h, _point(h, a_az, el), _point(h, b_az, el), 0.7 * fade, width)
			if p % 10 == 0 and p != 0:
				var label_at := _point(h, side * (PITCH_AZ + length + 0.9), el)
				if label_at.is_finite(): h.draw_string(font, label_at - Vector2(font_px, -font_px * 0.35), "%+d" % p, HORIZONTAL_ALIGNMENT_CENTER, font_px * 2, font_px, Color(INK, 0.6 * fade))
		# Fixed body-nose pointer on the inner side of each column.
		var tip := _point(h, side * (PITCH_AZ - 0.3), 0.0)
		if tip.is_finite():
			var s2 := font_px * 0.5
			_seg(h, tip + Vector2(side * s2, -s2), tip, 0.9)
			_seg(h, tip, tip + Vector2(side * s2, s2), 0.9)
