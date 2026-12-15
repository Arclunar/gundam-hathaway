extends ColorRect
## Session-only testbed controls. Runs while the simulation is paused.
signal resume_requested
signal pilot_requested(enabled: bool)
var _pilot: Button

var _resume: Button
var _lighting: Button
var _cel: Button
var _closeups: Button
const ICE := Color("a7dafe")
const MUTED := Color("96a9c7")

func _ready() -> void:
	name = "TestPauseMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color("030713c9")
	hide()
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	panel.custom_minimum_size.x = 538
	var frame := _style(Color("0c1426fa"), Color("435676"))
	frame.border_width_top = 3
	frame.set_content_margin_all(32)
	panel.add_theme_stylebox_override("panel", frame)
	var items := VBoxContainer.new()
	items.add_theme_constant_override("separation", 12)
	panel.add_child(items)
	items.add_child(_label("FLIGHT TEST    /    试飞设置", 15, ICE))
	items.add_child(_label("已暂停", 32, Color.WHITE))
	items.add_child(HSeparator.new())
	_lighting = _row(items, "动态光照", "仅自身时，玩家和敌机各自只照亮自己的机体")
	_lighting.pressed.connect(_cycle_lighting)
	_cel = _row(items, "三渲二", "为 3D 画面添加轮廓线和分层明暗")
	_cel.toggled.connect(Settings.set_cel_shading)
	_pilot = _row(items, "AI 接管", "K  随时切换自动战斗与手动驾驶")
	_pilot.toggled.connect(func(on: bool): pilot_requested.emit(on))
	_closeups = _row(items, "新敌特写", "在中控台显示新发现敌机的放大画面")
	_closeups.toggled.connect(func(on: bool): Settings.contact_closeups = on)
	items.add_child(HSeparator.new())
	_resume = Button.new()
	_resume.text = "继续游戏     Esc"
	_resume.custom_minimum_size.y = 52
	_resume.add_theme_font_size_override("font_size", 20)
	_resume.add_theme_stylebox_override("normal", _style(Color("1d405d"), Color("5984ad")))
	_resume.add_theme_stylebox_override("hover", _style(Color("275574"), ICE))
	_resume.pressed.connect(func(): resume_requested.emit())
	items.add_child(_resume)
	var hint := _label("F7  重置本局          F12  计分板          F10  退出", 15, MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	items.add_child(hint)

func enable_sortie_return(callback: Callable) -> void:
	var back := Button.new()
	back.text = "结束本局，返回出击页"
	back.custom_minimum_size.y = 42
	back.add_theme_font_size_override("font_size", 17)
	back.pressed.connect(callback, CONNECT_DEFERRED)
	var items := _resume.get_parent()
	items.add_child(back)
	items.move_child(back, _resume.get_index() + 1)

func _cycle_lighting() -> void:
	match Settings.effect_lighting:
		Settings.EffectLighting.OFF: Settings.effect_lighting = Settings.EffectLighting.SELF_ONLY
		Settings.EffectLighting.SELF_ONLY: Settings.effect_lighting = Settings.EffectLighting.FULL
		_: Settings.effect_lighting = Settings.EffectLighting.OFF
	_refresh_lighting()

func _refresh_lighting() -> void:
	_lighting.set_pressed_no_signal(Settings.effect_lighting != Settings.EffectLighting.OFF)
	_lighting.text = ["关闭", "仅自身", "完整"][Settings.effect_lighting]

func open(piloting := false, available := true) -> void:
	_pilot.disabled = not available
	_pilot.set_pressed_no_signal(piloting)
	_pilot.text = "开启" if piloting else "关闭"
	_refresh_lighting()
	_cel.set_pressed_no_signal(Settings.cel_shading)
	_cel.text = "开启" if Settings.cel_shading else "关闭"
	_closeups.button_pressed = Settings.contact_closeups
	show()
	_resume.grab_focus()

func _row(items: VBoxContainer, title: String, description: String) -> Button:
	var row := HBoxContainer.new()
	items.add_child(row)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	text.add_child(_label(title, 21, Color.WHITE))
	text.add_child(_label(description, 15, MUTED))
	var button := Button.new()
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(100, 42)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 18)
	var off := _style(Color("151e31"), Color("45516a"))
	var on := _style(Color("164051"), Color("64d6dc"))
	button.add_theme_stylebox_override("normal", off)
	button.add_theme_stylebox_override("pressed", on)
	button.add_theme_stylebox_override("hover", _style(Color("23314c"), ICE))
	button.add_theme_stylebox_override("hover_pressed", _style(Color("245767"), ICE))
	button.text = "关闭"
	button.toggled.connect(func(active: bool): button.text = "开启" if active else "关闭")
	row.add_child(button)
	return button

func _label(value: String, points: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", tint)
	return label

func _style(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	return style
