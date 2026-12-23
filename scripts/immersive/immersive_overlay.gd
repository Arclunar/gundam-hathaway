extends CanvasLayer
## 12-20 user: immersive battlefield screen layer - lightning flash, rain on the canopy, Minovsky interference and
## status readouts (particle density always, cloud / star shell / resupply when they apply) in the console card stack.
const Notify := preload("res://scripts/ui/notify_stack.gd")
const SHADER := """
shader_type canvas_item;
uniform float flash = 0.0;
uniform float rain = 0.0;
uniform float noise = 0.0;
uniform float clock = 0.0;
uniform float speed = 0.0; // 0 hovering .. 1 fast flight: beads sliding down -> streaks blown outward
uniform sampler2D screen : hint_screen_texture, filter_linear;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// One layer of water on the canopy. Returns (refraction offset xy, highlight, coverage).
vec4 drops(vec2 uv, float cells, float seed, float aspect) {
	vec2 p = uv * vec2(cells * aspect, cells);
	p.y -= clock * mix(0.05, 0.0, speed) * cells * 0.1; // beads creep down slowly
	vec2 id = floor(p);
	vec2 f = fract(p) - 0.5;
	float on = step(0.55, h(id + seed));
	vec2 jit = (vec2(h(id + seed + 1.3), h(id + seed + 2.7)) - 0.5) * 0.5;
	vec2 d = f - jit;
	float r = mix(0.10, 0.26, h(id + seed + 4.1));
	float life = fract(clock * 0.15 + h(id + seed + 5.9)); // beads form, grow, run off
	r *= smoothstep(0.0, 0.2, life) * (1.0 - smoothstep(0.85, 1.0, life));
	d.y *= 1.0 + 0.6 * smoothstep(0.6, 0.9, life); // elongates before it runs
	float m = on * (1.0 - smoothstep(r * 0.7, r, length(d)));
	return vec4(-d * m * 0.04, m * (1.0 - smoothstep(-0.15, 0.0, d.y + d.x * 0.5)), m);
}
void fragment() {
	vec2 uv = UV;
	vec4 c = vec4(0.0);
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 off = vec2(0.0);
	float hi = 0.0;
	float cov = 0.0;
	if (rain > 0.001) {
		// beads: two sizes, each a tiny lens that flips the world behind it
		vec4 a = drops(uv, 9.0, 0.0, aspect);
		vec4 b = drops(uv + 0.37, 17.0, 11.0, aspect);
		float slow = 1.0 - smoothstep(0.25, 0.7, speed);
		off = (a.xy + b.xy * 0.6) * slow;
		hi = (a.z + b.z * 0.6) * slow;
		cov = max(a.w, b.w) * slow;
		// streaks: at speed the airflow drags water from the canopy center outward
		vec2 rc = uv - vec2(0.5, 0.42);
		float ang = atan(rc.y, rc.x);
		float rad = length(rc * vec2(aspect, 1.0));
		float lane = floor(ang * 70.0);
		float run = fract(rad * 3.0 - clock * (1.5 + 3.0 * speed) - h(vec2(lane, 3.0)));
		float s = step(0.6, h(vec2(lane, 1.0))) * (1.0 - smoothstep(0.0, 0.35, abs(fract(ang * 70.0) - 0.5) - 0.1)) * smoothstep(0.0, 0.1, run) * (1.0 - run);
		s *= smoothstep(0.05, 0.25, rad) * smoothstep(0.15, 0.7, speed);
		off += normalize(rc + 1e-4) * s * 0.006;
		hi += s * 0.5;
		cov = max(cov, s);
	}
	off *= rain;
	cov *= rain;
	vec3 bent = texture(screen, SCREEN_UV + off).rgb;
	vec3 here = texture(screen, SCREEN_UV).rgb;
	// water darkens a touch and catches light (and lightning) on its upper rim
	c.rgb += (bent * 0.92 - here) * cov + vec3(0.7, 0.78, 0.9) * hi * rain * (0.12 + flash * 0.8);
	// Minovsky interference: grain and drifting tear lines
	float grain = h(uv * vec2(640.0, 360.0) + floor(clock * 30.0));
	float tear = step(0.985, h(vec2(floor(uv.y * 90.0 + clock * 7.0), floor(clock * 12.0))));
	c.rgb += vec3(0.55, 0.9, 0.7) * (grain * 0.10 + tear * 0.25) * noise;
	// lightning: the whole cockpit washes blue-white for a frame
	c.rgb += vec3(0.78, 0.84, 1.0) * flash * 0.45;
	COLOR = vec4(here + c.rgb, 1.0); // opaque: we redraw the scene with water on it
}
"""
var _rect: ColorRect
var _mat: ShaderMaterial
var top: CanvasLayer
var _card: VBoxContainer
var _console_card: VBoxContainer # the same card on the second screen
var _card_alpha := 0.0
var _caption: Label
var _captions: Array[String] = []
var _caption_left := 0.0
var _flash := 0.0
var _clock := 0.0
var _rain := 0.0
var _noise := 0.0

func _ready() -> void:
	layer = 4
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = Shader.new()
	_mat.shader.code = SHADER
	_rect.material = _mat
	add_child(_rect)
	# 12-21 story: an opening card (title + briefing) and subtitle-style narration captions.
	top = CanvasLayer.new() # over the cockpit frame and the reticles
	top.layer = 112 # weapon reticles are on 110, the score page on 120
	add_child(top)
	_card = _brief_card(top)
	_caption = _text_label(21, Color(0.93, 0.94, 0.96))
	_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_caption.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_caption.position.y -= 150.0
	_caption.modulate.a = 0.0
	top.add_child(_caption)

## Mission briefing / after-action report as a console window: [title, body].
func _brief_card(parent: Node) -> VBoxContainer:
	var card := VBoxContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.custom_minimum_size = Vector2(760, 0)
	card.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(_text_label(34, Color(0.95, 0.86, 0.62)))
	card.add_child(_text_label(19, Color(0.86, 0.9, 0.95)))
	card.get_child(1).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(_text_label(15, Color(0.60, 0.66, 0.86)))
	card.modulate.a = 0.0
	card.add_theme_constant_override("separation", 14)
	card.draw.connect(func(): # 12-22 user: the console's tapered hexagon as the window
		Notify.facet(card, card.size * 0.5, card.size * 0.5 + Vector2(150, 70), Vector3(0.95, 0.80, 0.22), 1.0, 1.6))
	parent.add_child(card)
	return card

## Dual screen: the card is on the console, else on the main screen.
func _notification(what: int) -> void: # not over the pause menu
	if top != null and what in [NOTIFICATION_PAUSED, NOTIFICATION_UNPAUSED]: top.visible = what == NOTIFICATION_UNPAUSED

func _show_card() -> void:
	var hud = _hud
	var console = hud.mission_console() if is_instance_valid(hud) else null
	if console != null and _card_alpha > 0.0 and not is_instance_valid(_console_card):
		var layer_ := CanvasLayer.new()
		layer_.layer = 10
		console.window.add_child(layer_)
		_console_card = _brief_card(layer_)
		_console_card.gui_input.connect(func(e: InputEvent): if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: close_card())
		console.window.window_input.connect(func(e: InputEvent): if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_L: toggle_card())
	if _card_alpha > 0.0 and task.is_valid():
		var now: Array = task.call()
		if not now.is_empty(): _card_text = now # progress and distance stay current while the card is open
	for c in [_card, _console_card]:
		if not is_instance_valid(c): continue
		c.get_child(0).text = _card_text[0]
		c.get_child(1).text = _card_text[1]
		c.get_child(2).text = "L  关闭" if c == _card else "点按此处或按 L 关闭"
		c.modulate.a = _card_alpha if (c == _console_card) == (console != null) else 0.0
		if c == _console_card: c.mouse_filter = Control.MOUSE_FILTER_STOP if _card_open and console != null else Control.MOUSE_FILTER_IGNORE

func _text_label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	return l

func briefing(title: String, body: String) -> void:
	_card_text = [title, body]
	_card_open = true
	var t := _card_fade()
	t.tween_interval(1.0)
	t.tween_property(self, "_card_alpha", 1.0, 1.2)
	t.tween_interval(9.0)
	t.tween_callback(func(): _card_open = false)
	t.tween_property(self, "_card_alpha", 0.0, 2.0)

## L key: the player closes the card early or brings it back; opened by hand it stays until closed.
func toggle_card() -> void:
	if _card_open: close_card()
	elif _card_text[0] != "":
		_card_open = true
		_card_fade().tween_property(self, "_card_alpha", 1.0, 0.2)

func close_card() -> void:
	_card_open = false
	_card_fade().tween_property(self, "_card_alpha", 0.0, 0.2)

func _card_fade() -> Tween:
	if _card_tween != null: _card_tween.kill()
	_card_tween = create_tween()
	return _card_tween

var task := Callable() # -> [title, body] of the running mission, [] once it is over (the report stays)
var _card_open := false
var _card_tween: Tween

var _card_text := ["", ""]
func caption(text: String) -> void:
	if _captions.size() < (4 if _chapters.is_empty() else 1): _captions.append(text)

## Story chapters: never dropped, shown before the passing remarks, long enough to read.
var _chapters: Array = []
var _caption_len := 5.5
func chapter(lines: Array) -> void: _chapters.append_array(lines)
func reading() -> bool: return _caption_left > 0.0 or not _chapters.is_empty()

func flash(amount: float) -> void:
	_flash = maxf(_flash, amount)

func _process(delta: float) -> void:
	_show_card()
	_clock += delta
	_flash = move_toward(_flash, 0.0, delta * 3.5)
	_mat.set_shader_parameter("flash", _flash)
	_mat.set_shader_parameter("clock", _clock)
	_rect.visible = _flash > 0.001 or _rain > 0.001 or _noise > 0.001 # no screen copy when there is nothing to draw
	_caption_left -= delta
	if _caption_left <= 0.0 and not (_chapters.is_empty() and _captions.is_empty()):
		var from: Array = _captions if _chapters.is_empty() else _chapters
		_caption.text = from.pop_front()
		_caption_len = clampf(_caption.text.length() * 0.13 + 1.5, 5.5, 9.0)
		_caption_left = _caption_len
	_caption.modulate.a = clampf(minf(_caption_left, _caption_len - _caption_left) / 0.6, 0.0, 1.0) if _caption_left > 0.0 else 0.0

## Called by the environment every physics tick.
var _hud
func status(env) -> void:
	_hud = env.tb.hud
	var p: Node3D = env.tb.player
	var first_person: bool = Settings.first_person
	var speed: float = p.velocity.length() if is_instance_valid(p) else 0.0
	# water on the canopy only in the cockpit view; beads when slow, outward streaks at speed
	_rain = smoothstep(0.4, 0.85, env.storm) * (1.0 if first_person else 0.0) * (1.0 if is_instance_valid(p) and p.global_position.y < 2800.0 else 0.0)
	_noise = smoothstep(0.15, 1.0, env.player_density)
	_mat.set_shader_parameter("rain", _rain)
	_mat.set_shader_parameter("speed", smoothstep(60.0, 350.0, speed))
	_mat.set_shader_parameter("noise", _noise)
	var hud = env.tb.hud
	if not is_instance_valid(hud) or not is_instance_valid(p): return
	var n = hud.notify
	var density: float = env.player_density
	n.hold("minovsky", n.Kind.HIT if density > 0.66 else (n.Kind.SLOW if density > 0.33 else n.Kind.INFO),
		"米诺夫斯基粒子  %d%%" % roundi(density * 100.0), "探测距离 %.1f km" % (env.detect_range(p.global_position) / 1000.0), density)
	_state(n, "im_cloud", env.player_in_cloud, n.Kind.SLOW, "云中", "目视与雷达锁定中断")
	_state(n, "im_lit", env.is_lit(p), n.Kind.HIT, "被照明", "位置暴露")
	var left: float = env.fleet.SUPPLY_HOLD_S - env.fleet.supply_progress if env.fleet != null and env.fleet.supply_progress > 0.0 else 0.0
	_state(n, "im_supply", left > 0.0, n.Kind.INFO, "补给中", "%.1f s" % left)
	var filled: bool = env.fleet != null and env.fleet.supply_cooldown > env.fleet.SUPPLY_COOLDOWN_S - 4.0
	if filled and not _filled: n.push("im_supplied", n.Kind.INFO, "补给完成")
	_filled = filled

var _filled := false
func _state(n, key: String, on: bool, kind: int, title: String, detail: String) -> void:
	if on: n.hold(key, kind, title, detail)
	else: n.release(key)
