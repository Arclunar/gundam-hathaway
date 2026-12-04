extends Node
## CKP-002: one native auxiliary viewport, sharing the authoritative atlas.
var cabin
var hud
var window: Window
var display: TextureRect
var status: Label
var page_buttons: Array[Button] = []
var active := false
var _focused := false
var _saved_controls := false
var _focus_player
var brightness := 1.0
var _main_geometry: Dictionary = {}
var _actions: Array[Button] = []
var _layout := ""
var _layout_timer := 0.0
var _saved_mouse_mode := Input.MOUSE_MODE_VISIBLE

static func lower_screen() -> int:
	var best := DisplayServer.get_primary_screen()
	for i in DisplayServer.get_screen_count():
		if DisplayServer.screen_get_position(i).y > DisplayServer.screen_get_position(best).y: best = i
	return best

func setup(owner_cabin, source) -> void:
	cabin = owner_cabin
	hud = source
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.gui_embed_subwindows = false

func _input(event: InputEvent) -> void:
	if not is_instance_valid(hud.player) or not cabin.supports(hud.player.profile.id): return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F9:
		set_enabled(not active)
		get_viewport().set_input_as_handled()

func set_enabled(enabled: bool) -> void:
	active = enabled
	_layout = _screen_layout()
	if enabled:
		var root := get_tree().root
		if _main_geometry.is_empty(): _main_geometry = {"size":root.size,"position":root.position,"borderless":root.borderless}
		root.borderless = true
		var primary := DisplayServer.get_primary_screen()
		root.position = DisplayServer.screen_get_position(primary)
		root.size = DisplayServer.screen_get_size(primary)
		if not is_instance_valid(window): _build()
		window.show()
		_place_after_dpi_change()
	else:
		if is_instance_valid(window): window.hide()
		_release_focus()
		if not _main_geometry.is_empty():
			get_tree().root.borderless = _main_geometry.borderless
			get_tree().root.size = _main_geometry.size
			get_tree().root.position = _main_geometry.position
			_main_geometry.clear()

func _place_after_dpi_change() -> void:
	# Windows sends WM_DPICHANGED after the native window moves between mixed
	# DPI monitors. Apply Godot's physical screen bounds after that event settles.
	for i in 3: await get_tree().process_frame
	if not active: return
	var screen := lower_screen()
	window.position = DisplayServer.screen_get_position(screen)
	window.size = DisplayServer.screen_get_size(screen)
	print("TOUCH_WINDOW ",window.position," ",window.size," screen=",screen)

func _build() -> void:
	window = Window.new()
	window.title = "XI / Touch console — F9 single screen"
	window.size = Vector2i(1920,1080)
	window.min_size = Vector2i(960,540)
	window.unresizable = false
	window.handle_input_locally = true
	# S0 PoC: with --touch-nofocus the touch window never takes OS focus, so the main window keeps keys.
	window.unfocusable = "--touch-nofocus" in OS.get_cmdline_user_args()
	window.disable_3d = true
	add_child(window)
	var screen := lower_screen()
	window.current_screen = screen
	window.position = DisplayServer.screen_get_position(screen)
	window.size = DisplayServer.screen_get_size(screen)
	window.close_requested.connect(func(): set_enabled(false))
	window.focus_entered.connect(_on_touch_focus_in)
	window.focus_exited.connect(_on_touch_focus_out)
	window.window_input.connect(func(event):
		if event is InputEventMouseButton: print("TOUCH_NATIVE ",event.as_text()," position=",event.position))
	# Separate canvas from the parent gameplay HUD's CanvasLayer. Native Window
	# controls must be registered in their own canvas for GUI hit testing.
	var content := CanvasLayer.new()
	window.add_child(content)
	var bg := ColorRect.new()
	bg.color = Color("080a1b")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,32)
	content.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",32)
	margin.add_child(row)
	display = TextureRect.new()
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := AtlasTexture.new()
	tex.atlas = cabin.surface_view.get_texture()
	var region: Rect2 = cabin.atlas_layout()["center"]
	tex.region = Rect2(region.position*cabin.ATLAS_PIXEL_SCALE, region.size*cabin.ATLAS_PIXEL_SCALE)
	tex.filter_clip = true
	display.texture = tex
	row.add_child(display)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 480
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(scroll)
	var menu := VBoxContainer.new()
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.add_theme_constant_override("separation",14)
	scroll.add_child(menu)
	var title := Label.new()
	title.text = "XI  /  CENTRAL DISPLAY"
	title.add_theme_font_size_override("font_size",21)
	menu.add_child(title)
	for mode in 3:
		var b := _button(menu,["RADAR","SUIT STATE","TERRAIN"][mode],func(): Settings.set_dash_screen_mode(mode))
		page_buttons.append(b)
	_button(menu,"RELOAD",func(): _command("reload"))
	_button(menu,"NEXT WEAPON",func(): _command("switch_weapon"))
	alarm_button = _alarm_key(menu)
	_button(menu,"CENTER VIEW",func(): hud.camera.set_head_look_active(false); hud.camera.head_look = Vector2.ZERO)
	_button(menu,"BRIGHTNESS",func(): brightness = 0.65 if brightness > 0.9 else 1.0; display.modulate = Color(brightness,brightness,brightness))
	_button(menu,"TEXT SIZE",func(): status.add_theme_font_size_override("font_size",32 if status.get_theme_font_size("font_size") < 28 else 24))
	status = Label.new()
	status.add_theme_font_size_override("font_size",24)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu.add_child(status)
	_button(menu,"CLOSE / SINGLE SCREEN",func(): set_enabled(false))

func _button(parent: Control, title: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = 96
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size",28)
	for state in ["normal","hover","pressed","disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("403b68") if state == "pressed" else Color("181a34")
		style.border_color = Color("c3b6ec") if state == "pressed" else Color("69618c")
		style.set_border_width_all(2)
		b.add_theme_stylebox_override(state,style)
	b.pressed.connect(func():
		var last: int = b.get_meta("last_activation",-1000)
		if Time.get_ticks_msec()-last < 180: return
		b.set_meta("last_activation",Time.get_ticks_msec())
		callback.call())
	parent.add_child(b)
	if title in ["RELOAD","NEXT WEAPON"]: _actions.append(b)
	return b

var alarm_button: TextureButton
const MUTE_KEYS := "res://assets/ui/simulation/console/keys/mute_key_%s.png"

## spec R4: SOUND / MUTED (amber) / pressed / disabled key; any phase may press it.
func _alarm_key(parent: Control) -> TextureButton:
	var b := TextureButton.new()
	b.focus_mode = Control.FOCUS_NONE
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.custom_minimum_size = Vector2(140, 104)
	b.texture_pressed = load(MUTE_KEYS % "pressed")
	b.texture_disabled = load(MUTE_KEYS % "disabled")
	b.tooltip_text = "ALARM"
	b.pressed.connect(func():
		var last: int = b.get_meta("last_activation",-1000)
		if Time.get_ticks_msec()-last < 180: return
		b.set_meta("last_activation",Time.get_ticks_msec())
		preload("res://scripts/simulation/console_command.gd").execute(hud, "toggle_alarm_voice")
		_sync_alarm_key())
	parent.add_child(b)
	alarm_button = b
	_sync_alarm_key()
	return b

func _sync_alarm_key() -> void:
	if is_instance_valid(alarm_button): alarm_button.texture_normal = load(MUTE_KEYS % ("muted" if Settings.alarm_muted else "sound"))

func _command(action: String) -> Dictionary:
	if not is_instance_valid(hud.player) or Game.phase != Game.Phase.FIGHT or get_tree().paused:
		return {"ok": false, "action": action, "reason": "not in flight"}
	# Unified entry; never inject global mouse/fire input or write state here.
	var result: Dictionary = preload("res://scripts/simulation/console_command.gd").execute(hud, action)
	if is_instance_valid(status): status.text = "%s: %s" % [action.to_upper(), "OK" if result.ok else "REJECTED (%s)" % result.get("reason", "")]
	return result

func _on_touch_focus_in() -> void:
	print("S0_FOCUS touch IN t=",Time.get_ticks_msec())
	_take_focus()

func _on_touch_focus_out() -> void:
	print("S0_FOCUS touch OUT t=",Time.get_ticks_msec())
	_release_focus()

func _take_focus() -> void:
	if _focused or not is_instance_valid(hud.player): return
	_focused = true
	_focus_player = hud.player
	_saved_controls = hud.player.controls_enabled
	hud.player.controls_enabled = false
	for action in ["fire_primary","fire_secondary","boost","roll_left","roll_right","throttle_up","throttle_down"]:
		Input.action_release(action)
	hud.camera.set_head_look_active(false)
	_saved_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _release_focus() -> void:
	if _focused and is_instance_valid(_focus_player) and Game.phase == Game.Phase.FIGHT:
		_focus_player.controls_enabled = _saved_controls
		Input.mouse_mode = _saved_mouse_mode
	_focused = false
	for action in ["fire_primary","fire_secondary","boost"]: Input.action_release(action)

func _screen_layout() -> String:
	var bounds: Array = []
	for i in DisplayServer.get_screen_count(): bounds.append([DisplayServer.screen_get_position(i),DisplayServer.screen_get_size(i)])
	return str(bounds)

func _process(delta: float) -> void:
	if not active or not is_instance_valid(window): return
	_layout_timer -= delta
	if _layout_timer <= 0:
		_layout_timer = 1.0
		var current := _screen_layout()
		if current != _layout:
			_layout = current
			_place_after_dpi_change()
	if not is_instance_valid(hud.player) or not cabin.supports(hud.player.profile.id):
		set_enabled(false)
		return
	if _focused and hud.player != _focus_player:
		_release_focus()
		_take_focus()
	var p = hud.player
	status.text = "AP %d / %d\nI-F %d\nRFL %d / %d\nMSL %d\nLOCAL DAMAGE: N/A\nPOWER / SENSORS: N/A\n\n%s" % [p.hp,p.max_hp,p.ifield_hp,p.rifle_mag,p.profile.rifle_magazine,p.funnel_count,"PAUSED" if get_tree().paused else "LIVE"]
	if is_instance_valid(hud.lock) and is_instance_valid(hud.lock.target): status.text += "\nTARGET %.1f km" % (p.global_position.distance_to(hud.lock.target.global_position)/1000.0)
	for b in _actions:
		b.disabled = Game.phase != Game.Phase.FIGHT or get_tree().paused or (b.text == "RELOAD" and p.rifle_mag == p.profile.rifle_magazine)
		if b.text == "NEXT WEAPON" and p.has_method("initialize_simulation"):
			b.disabled = true
			b.tooltip_text = "Simulation V0.2: rifle only"
	for i in page_buttons.size(): page_buttons[i].modulate = Color("d5c8ff") if Settings.effective_dash_screen() == i else Color("77758f")

func _exit_tree() -> void:
	_release_focus()
