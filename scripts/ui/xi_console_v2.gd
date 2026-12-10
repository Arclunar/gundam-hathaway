extends Control
## V2-15 touch console v2 (ART-003 version A, user-approved). Design space 1920x1080 px;
## the owning Window scales it with content_scale. Spec: assets/ui/simulation/spec.md §3 / §4 / §4b.
## Buttons are transparent hit areas (>= 64 px); this Control draws the art, states and live text.

const DIR := "res://assets/ui/simulation/console/"
const BOTTOM_Y := 1000.0
const SIDE_X := [66.0, 1854.0]
const TOP_KEYS := [Vector2(840, 268), Vector2(960, 282), Vector2(1080, 268)]
const CENTER_AREA := Rect2(690, 300, 540, 520)
const DIAL_L := Vector2(470, 690)
const DIAL_R := Vector2(1450, 690)
const DIAL_RAD := 150.0
const ROW_SIZE := Vector2(236, 72)
const KEY_HIT := Vector2(140, 104)
const KEY_TEX := Vector2(180, 136)
const LAMP_TEX := Vector2(140, 112)
const MAX_ROWS := 6
const RADAR_RANGE_M := 6500.0
const RADAR_R := 200.0

const C_LINE := Color("#DADBDE")
const C_MID := Color("#A3A3A6")
const C_DIM := Color("#6E7396")
const C_PLATE := Color("#3D426D")
const C_OFF := Color("#6A6D8A")
const C_AMBER := Color("#D6B055")
const C_RED := Color("#D10D04")
const C_LABEL := Color("#C8906C")
const C_WHITE := Color("#F7F7F8")
const C_KEY_DARK := Color("#454873")

var keys: Array = []        # {b, pos, label, sub, active, disabled, rejected_ms, armed_ms, font}
var rows: Array = []        # {b, pos, track}
var lamps_left: Array = []  # [label, value, state]
var lamps_right: Array = []
var alarm: Dictionary = {}
var exit_key: Dictionary = {}
var page := 0
var thrust01 := 0.0
var roll_deg := 0.0
var spd_alt := ""
var notice := ""
var notice_ms := -100000
var text_scale := 1.0
var blips: Array = []    # [{bearing deg, dist m, state}] for the native RADAR page
var alarm_muted := false   # fed by xi_touch_console from Settings.alarm_muted
var _tex := {}
var _font: Font


static func bottom_x(i: int) -> float:
	return 148.0 + i * 147.0 if i < 6 else 1772.0 - (11 - i) * 147.0


static func side_y(i: int) -> float:
	return 230.0 + i * 112.0


func _init() -> void:
	size = Vector2(1920, 1080)
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_base_font(ThemeDB.fallback_font)


## Base font = the HUD's working font (a SystemFont rendered as solid blocks in game, see notify_stack.gd).
func set_base_font(f: Font) -> void:
	var v := FontVariation.new()
	v.base_font = f if f != null else ThemeDB.fallback_font
	v.spacing_glyph = 1
	_font = v


func tex(name: String) -> Texture2D:
	if not _tex.has(name): _tex[name] = load(DIR + name)
	return _tex[name]


## Transparent hit button at design rect; art is drawn by this Control.
func hit_button(rect: Rect2, callback: Callable) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.position = rect.position
	b.size = rect.size
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		b.add_theme_stylebox_override(st, empty)
	b.button_down.connect(queue_redraw)
	b.button_up.connect(queue_redraw)
	b.pressed.connect(func():
		var last: int = b.get_meta("last_activation", -1000)
		if Time.get_ticks_msec() - last < 180: return
		b.set_meta("last_activation", Time.get_ticks_msec())
		callback.call())
	add_child(b)
	return b


func add_key(i: int, label: String, sub: String, callback: Callable) -> Dictionary:
	var pos := Vector2(bottom_x(i), BOTTOM_Y)
	var k := {"b": hit_button(Rect2(pos - KEY_HIT / 2, KEY_HIT), callback), "pos": pos, "label": label, "sub": sub,
		"active": false, "disabled": false, "rejected_ms": -100000, "armed_ms": -100000, "font": 19}
	keys.append(k)
	return k


func add_side_key(slot: int, label: String, callback: Callable) -> Dictionary:
	var pos := Vector2(SIDE_X[1] - 34, side_y(slot))
	return {"b": hit_button(Rect2(pos - KEY_HIT / 2, KEY_HIT), callback), "pos": pos, "label": label, "sub": "",
		"active": false, "disabled": false, "rejected_ms": -100000, "armed_ms": -100000, "font": 15}


func add_rows(callback: Callable) -> void:
	for i in MAX_ROWS:
		var pos := CENTER_AREA.position + Vector2(300, 22 + i * 80)
		var r := {"pos": pos, "track": {}}
		r["b"] = hit_button(Rect2(pos, ROW_SIZE), func():
			if not r.track.is_empty(): callback.call(r))
		rows.append(r)


func reject(k: Dictionary, reason: String) -> void:
	k.rejected_ms = Time.get_ticks_msec()
	show_notice("%s: REFUSED — %s" % [k.label, reason.to_upper()])


func show_notice(s: String) -> void:
	notice = s
	notice_ms = Time.get_ticks_msec()
	queue_redraw()


func key_state(k: Dictionary) -> String:
	var now := Time.get_ticks_msec()
	if k.disabled: return "disabled"
	if k.b.button_pressed or k.b.get_draw_mode() == BaseButton.DRAW_PRESSED: return "pressed"
	if now - k.armed_ms < 3000: return "armed"
	var since: int = now - k.rejected_ms
	if since < 400 and (since / 100) % 2 == 0: return "rejected"  # blink twice: 100 on / 100 off
	return "active" if k.active else "normal"


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(tex("console_static@2x.png"), Rect2(Vector2.ZERO, size), false)
	_draw_dial(DIAL_L, (clampf(thrust01, 0.0, 1.0) * 2.0 - 1.0) * 135.0, "%03d" % roundi(thrust01 * 100.0), "THRUST")  # angle = hud.gd dash_dial_angle()
	_draw_dial(DIAL_R, clampf(roll_deg, -135.0, 135.0), "%+.1f" % roll_deg, "ROLL")
	for k in TOP_KEYS.size():  # page indicator mirrors the selected page (non-interactive)
		var c: Vector2 = TOP_KEYS[k]
		var lit := k == page
		var p := PackedVector2Array([c + Vector2(-36, -22), c + Vector2(36, -22), c + Vector2(24, 22), c + Vector2(-24, 22)])
		draw_colored_polygon(p, Color(C_MID, 0.9) if lit else C_PLATE)
		p.append(p[0])
		draw_polyline(p, C_LINE if lit else C_MID, 2.0 if lit else 1.2)
	if spd_alt != "": _text(CENTER_AREA.position + Vector2(8, 30), spd_alt, 20, C_LINE, HORIZONTAL_ALIGNMENT_LEFT)
	if page == 0:
		_draw_radar()
		for r in rows: _draw_row(r)
	for k in keys: _draw_key(k)
	for i in lamps_left.size(): _draw_lamp(Vector2(SIDE_X[0], side_y(i)), lamps_left[i])
	for i in lamps_right.size(): _draw_lamp(Vector2(SIDE_X[1], side_y(i)), lamps_right[i])
	if not alarm.is_empty():
		var st := "pressed" if alarm.b.get_draw_mode() == BaseButton.DRAW_PRESSED else ("muted" if alarm_muted else "sound")
		draw_texture_rect(tex("keys/mute_key_%s@2x.png" % st), Rect2(alarm.pos - KEY_TEX / 2, KEY_TEX), false)
	if not exit_key.is_empty(): _draw_key(exit_key)
	var age := Time.get_ticks_msec() - notice_ms
	if notice != "" and age < 3000:
		_text(Vector2(960, 862), notice, 16, Color(C_RED, clampf((3000 - age) / 500.0, 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 500)


func _text(at: Vector2, s: String, px: float, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER, _weight := 600) -> void:
	var fs := int(round(px * text_scale))
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x := at.x - (w * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else (w if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0))
	draw_string(_font, Vector2(x, at.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _draw_key(k: Dictionary) -> void:
	var st := key_state(k)
	draw_texture_rect(tex("keys/hex_key_%s_blank@2x.png" % st), Rect2(k.pos - KEY_TEX / 2, KEY_TEX), false)
	var col: Color = {"pressed": C_WHITE, "active": C_LINE, "disabled": C_OFF, "armed": C_WHITE}.get(st, C_MID)
	var label: String = k.label
	var sub: String = k.sub
	if st == "armed":
		sub = label
		label = "CONFIRM"
	_text(k.pos + Vector2(0, -4 if sub != "" else 2), label, k.font, col)
	if sub != "": _text(k.pos + Vector2(0, 20), sub, 12, Color(col, 0.8))


func _draw_lamp(c: Vector2, lamp: Array) -> void:
	if lamp.is_empty(): return
	var st: String = lamp[2]
	draw_texture_rect(tex("keys/lamp_%s_blank@2x.png" % st), Rect2(c - LAMP_TEX / 2, LAMP_TEX), false)
	var col: Color = {"active": C_LINE, "disabled": C_KEY_DARK}.get(st, C_MID)
	if lamp[0] != "": _text(c + Vector2(0, -6), lamp[0], 14, col)
	if lamp[1] != "": _text(c + Vector2(0, 16), lamp[1], 15, C_OFF if st == "disabled" else C_AMBER, HORIZONTAL_ALIGNMENT_CENTER, 500)


func _draw_row(r: Dictionary) -> void:
	if r.track.is_empty(): return
	var t: Dictionary = r.track
	var st: String = t.get("state", "normal")
	if r.b.get_draw_mode() == BaseButton.DRAW_PRESSED: st = "pressed"
	draw_texture_rect(tex("list/contact_row_%s_blank@2x.png" % st), Rect2(r.pos - Vector2(10, 10), ROW_SIZE + Vector2(20, 20)), false)
	var txt: Color = {"pressed": C_WHITE, "selected": C_LINE, "locked": C_LINE, "lost": C_OFF}.get(st, C_MID)
	_text(r.pos + Vector2(58, 30), t.get("type", ""), 14, Color(C_LABEL, 0.9), HORIZONTAL_ALIGNMENT_LEFT, 500)
	_text(r.pos + Vector2(58, 54), t.get("name", ""), 17, txt, HORIZONTAL_ALIGNMENT_LEFT)
	_text(r.pos + Vector2(ROW_SIZE.x - 12, 30), t.get("dist", "--"), 18, C_AMBER, HORIZONTAL_ALIGNMENT_RIGHT, 500)
	_text(r.pos + Vector2(ROW_SIZE.x - 12, 44), t.get("unit", "km"), 11, Color(txt, 0.7), HORIZONTAL_ALIGNMENT_RIGHT)
	if t.has("salvo_n"):  # 全弹发射分配顺序徽标（用户 12-10）：琥珀色圆框 + S1/S2…
		var bc: Vector2 = r.pos + Vector2(30, 40)
		draw_arc(bc, 17.0, 0.0, TAU, 24, C_AMBER, 2.0, true)
		_text(bc + Vector2(0, 6), "S%d" % int(t.salvo_n), 14, C_AMBER)
	if t.has("bearing"):  # relative bearing arrow, 0 = nose, right positive (spec §4b)
		var a := deg_to_rad(float(t.bearing) - 90.0)
		var c: Vector2 = r.pos + Vector2(ROW_SIZE.x - 26, 58)
		draw_polyline(PackedVector2Array([c + Vector2(cos(a + 2.5), sin(a + 2.5)) * 7.0, c + Vector2(cos(a), sin(a)) * 9.0,
			c + Vector2(cos(a - 2.5), sin(a - 2.5)) * 7.0]), txt, 1.8)


## RADAR page (mockup A): range arcs, own ship, contacts by relative bearing (up = nose) and distance.
func _draw_radar() -> void:
	var c := CENTER_AREA.position + Vector2(150, CENTER_AREA.size.y * 0.5)
	for fr in [0.33, 0.66]:
		for q in 4:
			var a0: float = q * PI * 0.5 + 0.22
			draw_arc(c, RADAR_R * fr, a0, a0 + 0.55, 9, C_DIM, 1.2)
	draw_polyline(PackedVector2Array([c + Vector2(0, -10), c + Vector2(8, 8), c + Vector2(-8, 8), c + Vector2(0, -10)]), C_LINE, 1.6)
	for bl in blips:
		# full range just outside the outer arc, clear of the list; 24 px floor keeps close contacts off the own-ship mark
		var d: float = lerpf(24.0, RADAR_R * 0.72, clampf(float(bl.dist) / RADAR_RANGE_M, 0.0, 1.0))
		var a := deg_to_rad(float(bl.bearing) - 90.0)
		var q := c + Vector2(cos(a), sin(a)) * d
		var col: Color = C_AMBER if bl.state == "locked" else (C_LINE if bl.state == "selected" else C_MID)
		var tri := PackedVector2Array([q + Vector2(-12, -8), q + Vector2(12, -8), q + Vector2(0, 12), q + Vector2(-12, -8)])
		if bl.state == "locked": draw_colored_polygon(tri.slice(0, 3), Color(C_AMBER, 0.35))
		draw_polyline(tri, col, 1.6)
	_text(Vector2(c.x, CENTER_AREA.end.y - 14), "RADAR %.1f km" % (RADAR_RANGE_M / 1000.0), 15, C_MID)


func _draw_dial(c: Vector2, deg: float, digits: String, label: String) -> void:
	var a := deg_to_rad(deg) - PI * 0.5
	var tip := c + Vector2(cos(a), sin(a)) * (DIAL_RAD - 48.0)
	var n := Vector2(cos(a + PI * 0.5), sin(a + PI * 0.5)) * 6.0
	var poly := PackedVector2Array([tip, c + n, c - n])
	draw_colored_polygon(poly, Color(C_AMBER, 0.5))
	poly.append(tip)
	draw_polyline(poly, C_AMBER, 1.6)
	draw_rect(Rect2(c + Vector2(-50, 20), Vector2(100, 72)), Color("#151937"))  # readout window: needle passes under the digits
	_text(c + Vector2(0, 50), digits, 30, C_AMBER, HORIZONTAL_ALIGNMENT_CENTER, 500)
	_text(c + Vector2(0, 84), label, 12, C_MID)

