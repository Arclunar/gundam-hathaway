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
var contact_page:=0
var contact_pages:=1
var more_contacts:Button
var rows: Array = []        # {b, pos, track}
var lamps_left: Array = []  # [label, value, state]
var lamps_right: Array = []
var alarm: Dictionary = {}
var exit_key: Dictionary = {}
var film := false:
	set(enabled):
		if enabled == film: return
		film = enabled
		if enabled and not is_instance_valid(housing):
			housing = preload("res://scripts/ui/xi_console_housing.gd").build(self)
			# Cache the opaque glass at native resolution, below the housing and live HUD.
			# Retaining draw commands alone still submits every tick mark each frame.
			_glass_cache = SubViewport.new()
			_glass_cache.disable_3d = true
			_glass_cache.gui_disable_input = true
			_glass_cache.size = housing.size
			_glass_cache.render_target_update_mode = SubViewport.UPDATE_ONCE
			add_child(_glass_cache)
			_plate = Control.new()
			_plate.scale = Vector2(housing.size)/size
			_plate.draw.connect(_paint_plate)
			_glass_cache.add_child(_plate)
			_glass_back = Control.new()
			_glass_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_glass_back.show_behind_parent = true
			_glass_back.draw.connect(_draw_glass_back)
			add_child(_glass_back)
			move_child(_glass_back,0)
			resized.connect(_glass_back.queue_redraw)
			_readouts = Control.new()
			_readouts.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_readouts.draw.connect(_draw_readouts.bind(_readouts))
			add_child(_readouts)
			_keycaps = Control.new()
			_keycaps.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_keycaps.draw.connect(_draw_keycaps)
			add_child(_keycaps)
			_message = Control.new()
			_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_message.draw.connect(_transmission)
			add_child(_message)
		if is_instance_valid(_message): _message.visible = film and signal_level > 0.01
		if is_instance_valid(_keycaps): _keycaps.visible = film
		if is_instance_valid(_readouts): _readouts.visible = film
		_panel_snapshot.clear()
		_readout_snapshot.clear()
		if is_instance_valid(_glass_back): _glass_back.visible = film
		_place_controls()
		queue_redraw()
var housing: SubViewport
var _glass_cache: SubViewport
var _plate: Control
var _radar_ticks := PackedVector2Array()
var _glass_back: Control
var _back_page := -1
var _keycaps: Control
var _key_snapshot: Array = []
var _readouts: Control
var _panel_snapshot: Array = []
var _readout_snapshot: Array = []
var _message: Control
var _message_snapshot: Array = []
var _dial_ticks := {}
var _digit_shapes := {}

func fit_glass() -> void:
	if not film or not is_instance_valid(housing): return
	var pixels:=Vector2i((size*scale).round())
	if pixels.x>0 and pixels.y>0 and housing.size!=pixels:
		housing.size=pixels
		_glass_cache.size=pixels
		_plate.scale=Vector2(pixels)/size
		_glass_cache.render_target_update_mode=SubViewport.UPDATE_ONCE
		_plate.queue_redraw()
		housing.render_target_update_mode=SubViewport.UPDATE_ONCE
		_glass_back.queue_redraw()

var page := 0
var thrust01 := 0.0
var roll_deg := 0.0
var spd_alt := ""
var film_altitude := 0.0
var channel := ""
var transmission := ""
var signal_level := 0.0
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
	more_contacts=hit_button(Rect2(1174,774,128,64),func(): contact_page=(contact_page+1)%contact_pages)
	more_contacts.visible=false


func reject(k: Dictionary, reason: String) -> void:
	k.rejected_ms = Time.get_ticks_msec()
	show_notice("%s: REFUSED — %s" % [k.label, reason.to_upper()])


func show_notice(s: String) -> void:
	notice = s
	notice_ms = Time.get_ticks_msec()
	queue_redraw()


func key_state(k: Dictionary, now: int = Time.get_ticks_msec()) -> String:
	if k.disabled: return "disabled"
	if k.b.button_pressed or k.b.get_draw_mode() == BaseButton.DRAW_PRESSED: return "pressed"
	if now - k.armed_ms < 3000: return "armed"
	var since: int = now - k.rejected_ms
	if since < 400 and (since / 100) % 2 == 0: return "rejected"  # blink twice: 100 on / 100 off
	return "active" if k.active else "normal"


func _process(_dt: float) -> void:
	if film:
		if page != _back_page:
			_back_page = page
			_glass_back.queue_redraw()
		# The keys only depend on their visual state. Include timed flashes,
		# physical pixel scale and the current font, not just button events.
		var snapshot := [scale, text_scale, _font, alarm_muted]
		var now := Time.get_ticks_msec()
		var count := keys.size()
		for i in count + 2:
			var k: Dictionary = keys[i] if i < count else (alarm if i == count else exit_key)
			if k.is_empty(): continue
			snapshot.append(k.pos)
			snapshot.append(k.label)
			snapshot.append(k.sub)
			snapshot.append(key_state(k, now))
		if snapshot != _key_snapshot:
			_key_snapshot = snapshot
			_keycaps.queue_redraw()
		# The radar and contact rows are replaced at sensor cadence. Retain
		# their draw commands between changes, including the notice timeout.
		var acquiring := is_instance_valid(optic) and optic.feeds().any(func(feed): return feed.track_id > 0)
		_readouts.visible = not acquiring
		if not acquiring:
			var readings := [spd_alt, film_altitude, thrust01, roll_deg, scale, text_scale, _font]
			if readings != _readout_snapshot:
				_readout_snapshot = readings
				_readouts.queue_redraw()
		# Opacity animates on a separate canvas item. Leave the radar and
		# glyph geometry intact while the message is fading.
		var speaking := signal_level > 0.01
		_message.visible = speaking
		if speaking:
			_message.modulate.a = clampf(signal_level,0.0,1.0)
			var content := [channel, transmission, scale, text_scale, _font]
			if content != _message_snapshot:
				_message_snapshot = content
				_message.queue_redraw()
		var panel := [scale, text_scale, _font, page, lamps_left, lamps_right, contact_page, contact_pages,
			blips, acquiring, speaking, notice, Time.get_ticks_msec()-notice_ms < 3000]
		for r in rows:
			panel.append([r.pos, r.track, r.b.get_draw_mode()])
		if not acquiring and panel == _panel_snapshot: return
		_panel_snapshot = panel
	queue_redraw()

func _draw_keycaps() -> void:
	for k in keys + [alarm,exit_key]:
		if not k.is_empty(): _glass_key(k)


func _draw() -> void:
	if film:
		_film_panel()
		return
	else:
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
	for i in lamps_right.size():
		var lamp_at:=Vector2(SIDE_X[1], side_y(i))
		_draw_lamp(lamp_at, lamps_right[i])
	if not alarm.is_empty():
		var st := "pressed" if alarm.b.get_draw_mode() == BaseButton.DRAW_PRESSED else ("muted" if alarm_muted else "sound")
		draw_texture_rect(tex("keys/mute_key_%s@2x.png" % st), Rect2(alarm.pos - KEY_TEX / 2, KEY_TEX), false)
	if not exit_key.is_empty(): _draw_key(exit_key)
	var age := Time.get_ticks_msec() - notice_ms
	if notice != "" and age < 3000:
		_text(Vector2(960, 862), notice, 16, Color(C_RED, clampf((3000 - age) / 500.0, 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 500)


func _text(at: Vector2, s: String, px: float, col: Color, align := HORIZONTAL_ALIGNMENT_CENTER, _weight := 600) -> void:
	_paint_text(self, at, s, px, col, align)

func _paint_text(canvas:Control, at:Vector2, s:String, px:float, col:Color, align:=HORIZONTAL_ALIGNMENT_CENTER) -> void:
	# Request glyphs at device resolution rather than stretching small bitmaps.
	var factor:=scale.x if film and scale.x>0 else 1.0
	var fs := int(round(px * text_scale * factor))
	var w := 0.0 if align == HORIZONTAL_ALIGNMENT_LEFT else _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x := at.x*factor - (w * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else (w if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0))
	if film:
		canvas.draw_set_transform(Vector2.ZERO,0,Vector2.ONE/factor)
		canvas.draw_string(_font,Vector2(roundf(x),roundf(at.y*factor)),s,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,col)
		canvas.draw_set_transform(Vector2.ZERO)
	else:
		canvas.draw_string(_font, Vector2(x, at.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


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
	if film:
		_film_row(r,st)
		return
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
			c + Vector2(cos(a - 2.5), sin(a - 2.5)) * 7.0]), txt, 1.8,true)


## RADAR page (mockup A): range arcs, own ship, contacts by relative bearing (up = nose) and distance.
func _radar_face(canvas:Control, c:Vector2) -> void:
	for fr in [0.33, 0.66]:
		for q in 4:
			var a0: float = q * PI * 0.5 + 0.22
			canvas.draw_arc(c, (169.0 if film else RADAR_R) * fr, a0, a0 + 0.55, 27, C_DIM, 1.2,true)
	canvas.draw_polyline(PackedVector2Array([c + Vector2(0, -10), c + Vector2(8, 8), c + Vector2(-8, 8), c + Vector2(0, -10) ]), C_LINE, 1.6,true)

func _draw_radar() -> void:
	var c := RADAR_CENTER-Vector2(0,32) if film else CENTER_AREA.position + Vector2(150, CENTER_AREA.size.y * 0.5)
	if not film: _radar_face(self,c)
	for bl in blips:
		# full range just outside the outer arc, clear of the list; 24 px floor keeps close contacts off the own-ship mark
		var d: float = lerpf(24.0, 120.0 if film else RADAR_R * 0.72, clampf(float(bl.dist) / RADAR_RANGE_M, 0.0, 1.0))
		var a := deg_to_rad(float(bl.bearing) - 90.0)
		var q := c + Vector2(cos(a), sin(a)) * d
		var col: Color = C_AMBER if bl.state == "locked" else (C_LINE if bl.state == "selected" else C_MID)
		var tri := PackedVector2Array([q + Vector2(-12, -8), q + Vector2(12, -8), q + Vector2(0, 12), q + Vector2(-12, -8)])
		if bl.state == "locked": draw_colored_polygon(tri.slice(0, 3), Color(C_AMBER, 0.35))
		draw_polyline(tri, col, 1.6,true)
	_text(Vector2(c.x, 714 if film else CENTER_AREA.end.y - 14), "RADAR %.1f km" % (RADAR_RANGE_M / 1000.0), 15, C_MID)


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


# F9 glass is authored at its film aspect. Keep hit boxes and ink in the
# same design coordinates. Restore the original layout on a mode change.
func _place_controls() -> void:
	for i in rows.size():
		var row:Dictionary=rows[i]
		row.pos=Vector2(CONTACT_CENTER.x-FILM_ROW.x*0.5,390+i*FILM_ROW.y) if film else CENTER_AREA.position+Vector2(300,22+i*80)
		row.b.size=FILM_ROW if film else ROW_SIZE
		row.b.position=row.pos
	for k:Dictionary in keys+[alarm,exit_key]:
		if k.is_empty(): continue
		if not k.has("home"): k.home=k.pos
		var p:Vector2=k.home
		var hit:=KEY_HIT
		if film:
			if p.y==BOTTOM_Y:
				var i:=keys.find(k)
				p=Vector2(159+141*i+(51 if i>=6 else 0),976)
				hit=Vector2(138,91)
			else:
				p=Vector2(1769,130+(p.y-side_y(1))*79.0/112.0)
				hit=Vector2(136,76)
		k.pos=p
		k.b.size=hit
		k.b.position=p-hit*0.5

func _glass_key(k:Dictionary) -> void:
	var pos:Vector2=k.pos
	var state:=key_state(k)
	var hue:Color={"active":Color("b3c6ff"),"armed":Color("ffbd83"),"pressed":Color.WHITE,
		"disabled":Color("65628a"),"rejected":Color("ff745e")}.get(state,Color("b3b7df"))
	if pos.y>930:
		_keycaps.draw_colored_polygon([pos+Vector2(-74,-26),pos+Vector2(74,-26),pos+Vector2(74,26),pos+Vector2(-74,26)],Color("191932"))
	var rim:=Glass.tapered_hexagon(pos,Vector2(65,31),Glass.KEY_CUT)
	rim.append(rim[0])
	_keycaps.draw_colored_polygon(rim.slice(0,6),Color("424574e0") if state in ["pressed","active"] else Color("10132cc0"))
	for side in [-1,1]:
		var d:=Vector2(side,0)
		_keycaps.draw_polyline([pos+d*49+Vector2(0,-26),pos+d*59+Vector2(0,-10),pos+d*40+Vector2(0,26)],Color(hue,0.38),1.4,true)
	_keycaps.draw_colored_polygon(Glass.tapered_hexagon(pos,Vector2(55,14),Vector3(0.89,0.80,0.34)),Color(hue,0.085))
	_keycaps.draw_line(pos+Vector2(-27,-26),pos+Vector2(27,-26),Color(hue,0.34),1.2,true)
	_keycaps.draw_polyline(rim,Color(hue,0.8 if state!="normal" else 0.34),1.6,true)
	for side in [-1,1]:
		var heel:=pos+Vector2(54*side,-10)
		_keycaps.draw_line(heel-Vector2(2*side,6),heel+Vector2(2*side,0),Color(hue,0.67),2.2,true)
		_keycaps.draw_line(heel+Vector2(2*side,0),heel+Vector2(-2*side,6),Color(hue,0.67),2.2,true)
	_keycaps.draw_line(pos+Vector2(-29,25),pos+Vector2(29,25),Color(hue,0.32),1.35,true)
	var title:String="CONFIRM" if state=="armed" else k.label
	var hint:String=k.sub
	if k==alarm: hint="MUTE" if alarm_muted else "ON"
	var px:=19
	while px>10 and _font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(px*text_scale*scale.x)).x>94*scale.x:
		px-=1
	_paint_text(_keycaps,pos+Vector2(0,5 if hint=="" else -1),title,px,hue)
	if hint!="": _paint_text(_keycaps,pos+Vector2(0,17),hint,13,Color(hue,0.96))

func _instrument(canvas:Control, at:Vector2,ratio:float,legend:String,reading:String) -> void:
	# Live needles sit inside the etched concentric rings.
	canvas.draw_circle(at,52,Color("090b1c"),true,-1.0,true)
	canvas.draw_arc(at,49,0,TAU,112,Color("34334e"),0.85,true)
	# Keep the live scale and pointer inside the three fixed caps.
	canvas.draw_arc(at,54,0,TAU,128,Color("605172"),1.7,true)
	var theta:=lerpf(-3.85,0.71,clampf(ratio,0,1))
	canvas.draw_arc(at,57,-3.85,theta,56,Color("bd839b"),2.65,true)
	if not _dial_ticks.has(at):
		var ticks:=PackedVector2Array()
		for i in 31:
			var d:=Vector2.from_angle(-3.85+i*4.56/30)
			ticks.append(at+d*60)
			ticks.append(at+d*(65 if i%5==0 else 62))
		_dial_ticks[at] = ticks
	canvas.draw_multiline(_dial_ticks[at],Color("9783a7"),1.2,true)
	var d:=Vector2.from_angle(theta)
	var p:=at+d*55
	var tangent:=d.orthogonal()*3.45
	canvas.draw_colored_polygon([p-d*5,p+tangent+d*5,p+d*10,p-tangent+d*5],Color("ffbd86"))
	canvas.draw_line(p-d*4,p+d*8,Color("ffedc8"),1.25,true)
	_paint_text(canvas,at+Vector2(0,-14),legend,12,Color("a49dc9"))
	_paint_text(canvas,at+Vector2(0,15),reading,22,Color("edb18e"))

# X-mirrored only. Each cut is (top width, bottom width, height of
# the widest point), expressed as fractions of the frame's bounding box.
const Glass := preload("res://scripts/ui/xi_console_glass.gd")
const CARD_CUT := Vector3(0.61,0.435,0.25)
const WELL_CUT := Vector3(0.67,0.54,0.25)
const ALERT_CUT := CARD_CUT
const STRIP_CUT := Vector3(0.78,0.64,0.30)
const RADAR_CENTER := Vector2(682,568)
const CONTACT_CENTER := Vector2(1238,568)
const LOWER_HALF := Vector2(252,212)
const UPPER_HALF := Vector2(234,92)
const POPUP_CENTER := Vector2(960,332)
const POPUP_HALF := Vector2(178,96)
const FILM_ROW := Vector2(236,64)
const ContactOptic := preload("res://scripts/ui/xi_contact_optic.gd")
var optic: ContactOptic

func _facet(center:Vector2, half:Vector2, cut:Vector3, tint:Color, opacity:=1.0, feed:Texture2D=null, canvas:Control=null) -> void:
	if canvas == null: canvas = self
	var rim:=Glass.tapered_hexagon(center,half,cut)
	var inset:=Glass.tapered_hexagon(center,half-Vector2(7,6),cut)
	canvas.draw_colored_polygon(rim,tint)
	if feed!=null:
		var uv:=PackedVector2Array()
		for pt in inset: uv.append(Vector2(0.5,0.5)+(pt-center)/(half-Vector2(7,6))*0.5)
		canvas.draw_colored_polygon(inset,Color(1,1,1,opacity),uv,feed)
	rim.append(rim[0])
	inset.append(inset[0])
	canvas.draw_polyline(rim,Color(0.43,0.46,0.68,opacity*0.78),1.7,true)
	canvas.draw_polyline(inset,Color(0.27,0.30,0.5,opacity*0.95),1.4,true)
	# Highlight both upper facets, keeping the tapered silhouette.
	for i in [0,3]:
		var b:=inset[1 if i==0 else 2]
		var glint:=[inset[i].lerp(b,0.16),b,b+Vector2((1 if i==0 else -1)*half.x*0.23,0)]
		canvas.draw_polyline(glint,Color(0.36,0.32,0.62,opacity*0.38),9,true)
		canvas.draw_polyline(glint,Color(0.54,0.52,0.85,opacity*0.74),3,true)

# Space is reserved independently of page, list order, messages and slot count.
# Double both axes in design pixels. Cover the radar and upper readouts
# temporarily, leaving the touch list, paging, side and bottom keys exposed.
const OPTIC_CENTERS := [Vector2(742,572),Vector2(489,217),Vector2(1431,217)]
const OPTIC_HALF := [POPUP_HALF*2.0,Vector2(264,144),Vector2(264,144)]
func _draw_acquisition(feed:ContactOptic,slot:int) -> void:
	var a:=minf(smoothstep(0.0,0.14,feed.age),smoothstep(0.0,0.22,feed.duration-feed.age))
	var center:Vector2 = OPTIC_CENTERS[slot]
	var half:Vector2 = OPTIC_HALF[slot]
	_facet(center,half,ALERT_CUT,Color(0.03,0.04,0.10,0.98*a),a,feed.get_texture())
	# A pair of tinted title seals leaves the center of the camera unobstructed.
	var ink:=Color(0.80,0.87,1.0,a)
	var rose:=Color(1.0,0.54,0.56,a)
	var range_text:="%.2f km"%(feed.distance/1000.0) if feed.distance>=1000 else "%d m"%roundi(feed.distance)
	for side in [-1,1]:
		var origin:=center+Vector2(0,side*(half.y-31))
		var band:=Glass.tapered_hexagon(origin,Vector2(half.x*0.55,19),Vector3(0.88,0.76,0.30))
		draw_colored_polygon(band,Color(0.025,0.033,0.088,0.90*a))
		var label:="%s   /   T%02d"%["HOLD" if feed.held else "NEW",feed.track_id] if side<0 else feed.caption+"   "+range_text
		var px:=19
		while px>12 and _font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(px*text_scale*scale.x)).x>half.x*scale.x:
			px-=1
		_text(origin+Vector2(0,7),label,px,rose if side<0 else ink)
		var x:float=side*lerpf(half.x*0.48,half.x*feed.bracket,smoothstep(0,0.34,feed.age))
		for sy in [-1,1]:
			var corner:=center+Vector2(x,sy*absf(x)*0.76)
			var marks:=[corner-Vector2(side*22,0),corner,corner-Vector2(0,sy*16)]
			draw_polyline(marks,Color(0.03,0.04,0.12,0.75*a),3.8,true)
			draw_polyline(marks,ink,1.5,true)
		for i in range(-2,3):
			var v:=center+Vector2(side*half.x*0.72,i*9)
			draw_line(v,v+Vector2(side*(17 if i==0 else 8),0),ink,1.4,true)

func _film_row(r:Dictionary, st:String) -> void:
	var t:Dictionary=r.track
	var c:Vector2=r.pos+FILM_ROW*0.5
	var live:bool=is_instance_valid(optic) and optic.shows(t.id)
	var lit:=st in ["locked","selected","pressed"]
	var rim:=Glass.tapered_hexagon(c,Vector2(117,29),Vector3(0.87,0.75,0.31))
	draw_colored_polygon(rim,Color("343861") if lit else Color("181c37"))
	rim.append(rim[0])
	draw_polyline(rim,Color("ed929d") if live else (Color("c6ab92") if lit else Color("4a5076")),1.6,true)
	var badge:=c-Vector2(87,0)
	var tag:="S%d"%int(t.salvo_n) if t.has("salvo_n") else "%02d"%int(t.id)
	var col:=C_AMBER if t.has("salvo_n") else Color("adb8e0")
	draw_arc(badge,15,0,TAU,8,col,1.35,true)
	_text(badge+Vector2(0,5),tag,12,col)
	_text(c+Vector2(-62,-6),t.type,11,Color("ddab85"),HORIZONTAL_ALIGNMENT_LEFT)
	var name_text:String=t.name
	var font_px:=15
	while font_px>10 and _font.get_string_size(name_text,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(font_px*text_scale)).x>140:
		font_px-=1
	_text(c+Vector2(-62,15),name_text,font_px,C_LINE if lit else Color("acb8dc"),HORIZONTAL_ALIGNMENT_LEFT)
	_text(c+Vector2(94,-3),t.dist+" "+t.unit,13,C_AMBER,HORIZONTAL_ALIGNMENT_RIGHT)
	if t.has("bearing"):
		var dir:=Vector2.from_angle(deg_to_rad(t.bearing-90))
		var at:=c+Vector2(89,10)
		draw_polyline([at-dir*5+dir.orthogonal()*4,at+dir*7,at-dir*5-dir.orthogonal()*4],C_LINE,1.8,true)

func _paint_plate() -> void:
	_plate.draw_rect(Rect2(Vector2.ZERO,size),Color("040510"))
	Glass.paint(_plate)

func _draw_glass_back() -> void:
	_glass_back.draw_texture_rect(_glass_cache.get_texture(),Rect2(Vector2.ZERO,size),false)
	_glass_back.draw_texture_rect(housing.get_texture(),Rect2(Vector2.ZERO,size),false)
	# Retain the fixed facets and graduations independently of sensor data.
	for i in 2:
		var p:=Vector2(489+942*i,246)
		_facet(p,UPPER_HALF,WELL_CUT,Color("0c102af5"),1.0,null,_glass_back)
		for side in [-1,1]:
			for k in 3:
				var start:=p+Vector2(side*148,-9+9*k)
				_glass_back.draw_line(start,start+Vector2(side*(32 if k==1 else 21),0),Color("494f79"),1.75,true)
			_glass_back.draw_line(p+Vector2(side*103,60),p+Vector2(side*36,60),Color("485078"),1.4,true)
	if page==0:
		var c:=RADAR_CENTER-Vector2(0,32)
		_facet(RADAR_CENTER,LOWER_HALF,CARD_CUT,Color("090c20d0"),1.0,null,_glass_back)
		_facet(CONTACT_CENTER,LOWER_HALF,CARD_CUT,Color("090c20d0"),1.0,null,_glass_back)
		for side in [-1,1]:
			for j in 24:
				var start:=Vector2(960+side*508,366+j*7)
				_glass_back.draw_line(start,start+Vector2(side*(12 if j%4==0 else 6),0),Color("65719c88"),1,true)
		for j in 12:
			var dir:=Vector2.from_angle(j*TAU/12)
			_glass_back.draw_line(c+dir*22,c+dir*116,Color("6676aa47"),1,true)
			if j%3==0:
				for k in 8:
					var tick:=c+dir*(22+k*12)
					_glass_back.draw_line(tick-dir.orthogonal()*3,tick+dir.orthogonal()*3,Color("8288b7"),1,true)
		for q in 4:
			_glass_back.draw_arc(c,133,q*PI/2+0.14,q*PI/2+1.43,36,Color("383e64"),1.2,true)
		if _radar_ticks.is_empty():
			for i in 72:
				var dir:=Vector2.from_angle(i*TAU/72)
				_radar_ticks.append(c+dir*121)
				_radar_ticks.append(c+dir*(130 if i%6==0 else 124))
		_glass_back.draw_multiline(_radar_ticks,Color("73719b"),1.5,true)
		_radar_face(_glass_back,c)

func _film_panel() -> void:
	_text(Vector2(960,146),"PANORAMIC MONITOR",10,Color("919dcc"))
	# Upper two data wells, keyed to the calibrated frame.

	var feeds: Array = optic.feeds() if is_instance_valid(optic) else []
	var ids := PackedStringArray()
	for feed in feeds:
		if feed.track_id>0: ids.append("T%02d"%feed.track_id)
	var acquiring := not ids.is_empty()
	var data:=spd_alt.split("   ")
	for i in mini(2,data.size()):
		var p:=Vector2(489+942*i,246)
		var bits:=data[i].split(" ",false)
		_text(p+Vector2(0,-45),bits[0],16,Color("a5abda"))
		_text(p+Vector2(0,65),"KM/H" if i==0 else "M",14,Color("839ed2"))
	for i in 3:
		draw_circle(Vector2(882+i*78,234 if i==1 else 202),3.4,Color("bbcafa") if page==i else Color("393859"),true,-1,true)
	for i in lamps_left.size():
		var at:=Vector2(151,125+79*i)
		var l:Array=lamps_left[i]
		_text(at,l[0],13,C_MID)
		_text(at+Vector2(0,20),l[1],15,Color("d3b399"))
	_text(Vector2(1769,520),"OPTIC",13,C_MID)
	_text(Vector2(1769,540)," ".join(ids) if acquiring else "IDLE",12 if ids.size()>1 else 15,Color("f995a3") if acquiring else C_DIM)
	if page==0:
		_draw_radar()
		_text(CONTACT_CENTER-Vector2(0,187),"CONTACTS   %02d"%blips.size(),13,Color("98a3d2"))
		for i in rows.size():
			var r:Dictionary=rows[i]
			if r.track.is_empty():
				var at:Vector2=r.pos+FILM_ROW*0.5
				for side in [-1,1]:
					draw_line(at+Vector2(side*18,0),at+Vector2(side*94,0),Color("252b47"),1.0,true)
				draw_circle(at,2,Color("4e5073"))
			else: _draw_row(r)
		if contact_pages>1:
			var tab:=Glass.tapered_hexagon(Vector2(1238,806),Vector2(64,26),STRIP_CUT)
			draw_colored_polygon(tab,Color("181d3b"))
			tab.append(tab[0])
			draw_polyline(tab,Color("646f9e"),1.6,true)
			_text(Vector2(1238,812),"%d / %d  >"%[contact_page+1,contact_pages],16,C_LINE)
	if acquiring:
		# Acquisitions fade over the wells, so draw in original layer order.
		_draw_readouts(self)
		for i in feeds.size():
			if feeds[i].track_id>0: _draw_acquisition(feeds[i],i)
	elif page==0 and signal_level<=0.01 and (rows.is_empty() or rows[0].track.is_empty()):
		_facet(POPUP_CENTER,POPUP_HALF,ALERT_CUT,Color("0c1023f2"))
		_text(POPUP_CENTER+Vector2(0,6),"NO CONTACT",18,Color("949dc1"))
	if notice=="" or Time.get_ticks_msec()-notice_ms>=3000:
		for i in 3:
			_text(Vector2(805+155*i,895),lamps_right[i][0]+"   N/A",12,Color("777696"))
	for i in 6:
		draw_rect(Rect2(812-i,1041-i,296+2*i,8+i*2),Color(1.0,0.025,0.06,0.62 if i==0 else 0.07))
	var age:=Time.get_ticks_msec()-notice_ms
	if notice!="" and age<3000:
		var note_at:=Vector2(960,886)
		_facet(note_at,Vector2(370,24),Vector3(0.95,0.89,0.34),Color("090a1afa"))
		_text(note_at+Vector2(0,6),notice,16,Color("ff9484"))


func _draw_readouts(canvas: Control) -> void:
	var data := spd_alt.split("   ")
	for i in mini(2, data.size()):
		var reading := data[i].split(" ",false)[-1] if i == 0 else "%.1f" % film_altitude
		_segment_display(canvas,Vector2(489+942*i,251),reading)
	_instrument(canvas,Vector2(398,665),thrust01,"THRUST","%03d"%roundi(thrust01*100))
	_instrument(canvas,Vector2(1522,665),0.5+roll_deg/270.0,"ROLL","%+.1f"%roll_deg)

# Seven separate emitters per digit, slanted like the moving instrument.
const SEGMENTS := [63,6,91,79,102,109,125,7,127,111]
func _segment_display(canvas:Control, center:Vector2, reading:String) -> void:
	var pitch:=minf(47*text_scale,215.0/(reading.length()-0.6*reading.count(".")))
	var at:=center-Vector2((reading.length()-1-0.6*reading.count("."))*pitch*0.5,0)
	# The two text scales and reading lengths give a small finite set of pitches.
	if not _digit_shapes.has(pitch):
		var nodes := [Vector2(-0.24,-0.7),Vector2(0.42,-0.7),Vector2(0.33,0),
			Vector2(0.24,0.7),Vector2(-0.42,0.7),Vector2(-0.33,0)]
		var shapes := []
		for j in 7:
			var a:Vector2=nodes[2 if j==6 else j]*pitch
			var b:Vector2=nodes[5 if j==6 else (j+1)%6]*pitch
			var axis:=a.direction_to(b)
			var normal:=axis.orthogonal()*2.55
			var trim:=axis*4.0
			shapes.append([PackedVector2Array([a+axis,a+trim+normal,b-trim+normal,b-axis,b-trim-normal,a+trim-normal]),a+trim,b-trim])
		_digit_shapes[pitch] = shapes
	var segments: Array = _digit_shapes[pitch]
	for ch in reading:
		if ch==".":
			at.x-=pitch*0.3
			canvas.draw_set_transform(at)
			canvas.draw_circle(Vector2(0,pitch*0.64),3.5,Color("a5b7ef"))
			at.x-=pitch*0.3
		else:
			canvas.draw_set_transform(at)
			var mask:int=64 if ch=="-" else SEGMENTS[int(ch)]
			for j in 7:
				var segment: Array = segments[j]
				var lit:=bool(mask&(1<<j))
				canvas.draw_colored_polygon(segment[0],Color("86a5d8") if lit else Color("202442"))
				if lit:
					canvas.draw_line(segment[1],segment[2],Color("e0edff"),0.86,true)
		at.x+=pitch
	canvas.draw_set_transform(Vector2.ZERO)

# Leave the upper rail exposed. Taper the lower corners inside the gap
# between the radar and contact wells at y=356.
const MESSAGE_CENTER := Vector2(960,226)
const MESSAGE_HALF := Vector2(244,132)
const MESSAGE_CUT := Vector3(0.74,0.54,0.27)

func _transmission() -> void:
	var c := MESSAGE_CENTER
	_facet(c,MESSAGE_HALF,MESSAGE_CUT,Color("090d22"),1.0,null,_message)
	var mark := c-Vector2(0,76)
	var rim := Color("67729f")
	var ink := Color("a7baf1")
	# Paired chevrons continue the centreline of the console.
	for side in [-1,1]:
		var x := Vector2(side,0)
		_message.draw_line(mark+x*34,mark+x*123,rim,1.4,true)
		for j in 3:
			var p := mark+x*(132+8*j)
			_message.draw_line(p-Vector2(3*side,4),p+Vector2(3*side,4),rim,1.4,true)
	for j in 2:
		var tip := mark+Vector2(0,j*11)
		_message.draw_polyline([tip+Vector2(-17,-12),tip,tip+Vector2(17,-12)],ink if j==0 else rim,2.5,true)
	var detail := not transmission.strip_edges().is_empty()
	var paired := detail and not channel.is_empty()
	if not channel.is_empty():
		_message_line(channel,-18.0 if paired else 6.0,19,376.0,Color("b8caff"))
	if paired:
		_message.draw_line(c-Vector2(144,0),c+Vector2(144,0),Color("414976"),1.0,true)
	if detail:
		var half := transmission.length()/2
		if paired and _font.get_string_size(transmission,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x>326.0: # long mission text: two lines
			_message_line(transmission.left(half),30.0,19,340.0,Color("e0e7ff"))
			_message_line(transmission.substr(half),58.0,19,310.0,Color("e0e7ff"))
		else: _message_line(transmission,38.0 if paired else 7.0,22,326.0,Color("e0e7ff"))
	_message.draw_line(c+Vector2(-86,86),c+Vector2(86,86),ink,2.0,true)

func _message_line(line:String, y:float, px:int, width:float, ink:Color) -> void:
	var factor := maxf(scale.x,0.001)
	var fs := roundi(px*text_scale*factor)
	# Measure in the same device pixels as _paint_text, including large text.
	while px>14 and _font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>width*factor:
		px -= 1
		fs = roundi(px*text_scale*factor)
	if _font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>width*factor:
		var lo := 0
		var hi := line.length()
		while hi-lo>1:
			var mid := (lo+hi)>>1
			if _font.get_string_size(line.left(mid)+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x>width*factor: hi=mid
			else: lo=mid
		line = line.left(lo)+"…"
	_paint_text(_message,MESSAGE_CENTER+Vector2(0,y),line,px,ink)
