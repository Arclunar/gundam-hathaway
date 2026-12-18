extends RefCounted
## V2-11 (ART-003 §2.10): Xi panorama heading tape and pitch ladder.
## The reference frame (centre line, ^, < >) is fixed to the body and rolls with it; the
## graduations move with the world (compass for heading, horizon for pitch). Drawn every frame.
const INK := Color("#C8CCDC")
const CASING := Color("#0B0E1A")
const PITCH_AZ := 8.0
const PITCH_WINDOW := 20.0

## Heading / pitch of the body forward, with the right-axis fallback at a vertical nose (as hud.gd).
static func attitude(body: Basis) -> Vector2:
	var f := -body.z
	var flat := Vector2(f.x, f.z)
	var heading_vec := f
	if flat.length_squared() < 0.0001: heading_vec = body.x.cross(Vector3.UP)
	return Vector2(fposmod(rad_to_deg(atan2(heading_vec.x, -heading_vec.z)), 360.0), rad_to_deg(asin(clampf(f.y, -1.0, 1.0))))

# Fixed azimuths are shared by both columns. Rotate once per elevation,
# then project the same world-space points as the original ladder.
static var _azimuth: Dictionary = {}

static func _point(cam: Camera3D, basis: Basis, az: float, pitch: Vector2) -> Vector2:
	if not _azimuth.has(az):
		_azimuth[az] = Vector2(sin(deg_to_rad(az)), -cos(deg_to_rad(az)))
	var dir: Vector2 = _azimuth[az]
	var world := cam.global_position + basis * Vector3(dir.x*pitch.x,pitch.y,dir.y*pitch.x) * 900.0
	if cam.is_position_behind(world): return Vector2.INF
	return cam.unproject_position(world)

static func _seg(h, a: Vector2, b: Vector2, alpha: float, width := UILayout.LINE_STRUCT) -> void:
	if not a.is_finite() or not b.is_finite(): return
	h.draw_line(a, b, Color(CASING, 0.40 * alpha), width + 2.0, true)
	h.draw_line(a, b, Color(INK, alpha), width, true)

static var _font_cache: Font
## PERF 12-10：原来每帧 new 一个 SystemFont（字形缓存每帧重建），改为只建一次，字体与字号不变。
static func _font() -> Font:
	if _font_cache == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI"])
		_font_cache = f
	return _font_cache

static func draw(h) -> void:
	if h.perf_off.has("tapes"): return
	if not is_instance_valid(h.player) or not is_instance_valid(h.camera): return
	var body: Basis = h.player.global_basis
	var cam: Camera3D = h.camera
	var att := attitude(body)
	var font := _font()
	var font_px := maxi(int(h.size.y * 0.012), 10)
	# F5 (user 12-07): the short heading tape is gone; heading now reads off the world-fixed long bus (cockpit_panorama).
	# ---- pitch ladder: graduation P at el = P - pitch; negative pitch drawn broken
	var pitch := att.y
	var labels := [] # PERF 12-10：±10° 数字攒到线条画完后一起画，不在线条之间来回切字形纹理
	for side: float in [-1.0, 1.0]:
		var p0 := int(ceil((pitch - PITCH_WINDOW) / 2.0)) * 2
		for p in range(p0, int(pitch + PITCH_WINDOW) + 1, 2):
			var el: float = float(p) - pitch
			if absf(el) > PITCH_WINDOW or absf(p) > 90: continue
			var pitch_vec := Vector2.from_angle(deg_to_rad(el))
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
				var a := _point(cam, body, a_az, pitch_vec)
				var b := _point(cam, body, g0, pitch_vec)
				var c := _point(cam, body, g1, pitch_vec)
				var d := _point(cam, body, b_az, pitch_vec)
				if a.is_finite() and b.is_finite() and c.is_finite() and d.is_finite():
					var segments := PackedVector2Array([a,b,c,d])
					h.draw_multiline(segments, Color(CASING,0.28*fade), width+2.0, true)
					h.draw_multiline(segments, Color(INK,0.7*fade), width, true)
				else:
					_seg(h,a,b,0.7*fade,width)
					_seg(h,c,d,0.7*fade,width)
			else:
				_seg(h, _point(cam, body, a_az, pitch_vec), _point(cam, body, b_az, pitch_vec), 0.7 * fade, width)
			if p % 10 == 0 and p != 0:
				var label_at := _point(cam, body, side * (PITCH_AZ + length + 0.9), pitch_vec)
				if label_at.is_finite(): labels.append([label_at - Vector2(font_px, -font_px * 0.35), "%+d" % p, Color(INK, 0.6 * fade)])
		# Fixed body-nose pointer on the inner side of each column.
		var tip := _point(cam, body, side * (PITCH_AZ - 0.3), Vector2.RIGHT)
		if tip.is_finite():
			var s2 := font_px * 0.5
			_seg(h, tip + Vector2(side * s2, -s2), tip, 0.9)
			_seg(h, tip, tip + Vector2(side * s2, s2), 0.9)
	for l in labels: h.draw_string(font, l[0], l[1], HORIZONTAL_ALIGNMENT_CENTER, font_px * 2, font_px, l[2])
