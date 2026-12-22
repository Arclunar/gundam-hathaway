extends ColorRect
## Session-only testbed controls. Runs while the simulation is paused.
signal resume_requested
signal pilot_requested(enabled: bool)
var _pilot: Button
var _resolution: OptionButton
var _quality: OptionButton
var _original_size: Vector2i
var _original_mode: Window.ContentScaleMode
var _original_aspect: Window.ContentScaleAspect
const DISPLAY_PREF := "user://flight_display.cfg"
const SIZES := [Vector2i.ZERO, Vector2i(1280,720), Vector2i(1600,900), Vector2i(1920,1080),
	Vector2i(2560,1440), Vector2i(3200,1800), Vector2i(3840,2019), Vector2i(3840,2160)]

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
	center.resized.connect(_fit_menu.bind(center))
	_fit_menu(center)
	var columns := HBoxContainer.new() # mission on the left, an equal blank on the right keeps the menu centred
	columns.add_theme_constant_override("separation", 24)
	center.add_child(columns)
	_mission = PanelContainer.new()
	var side := _style(Color("0c1426fa"), Color("435676"))
	side.border_width_top = 3
	side.set_content_margin_all(28)
	_mission.add_theme_stylebox_override("panel", side)
	_mission.custom_minimum_size.x = 400
	_mission.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	columns.add_child(_mission)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 12)
	_mission.add_child(lines)
	lines.add_child(_label("MISSION    /    当前任务", 15, ICE))
	for look in [[24, Color("f2dba0")], [20, Color.WHITE], [16, MUTED], [15, MUTED]]:
		var l := _label("", look[0], look[1])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lines.add_child(l)
	var panel := PanelContainer.new()
	columns.add_child(panel)
	_mission_blank = Control.new()
	_mission_blank.custom_minimum_size.x = 400
	columns.add_child(_mission_blank)
	set_mission("", "", "")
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
	_build_resolution(items)
	_quality = _option_row(items, "画质档位", "调整 3D 渲染比例、阴影与特效，仅本局生效")
	for title in ["性能优先 · 动态", "平衡 · 85%", "高画质 · 100%"]:
		_quality.add_item(title)
	_quality.select(Settings.quality_preset)
	_quality.item_selected.connect(Settings.set_quality_preset)
	_lighting = _row(items, "动态光照", "仅自身时，玩家和敌机各自只照亮自己的机体")
	_lighting.pressed.connect(_cycle_lighting)
	_cel = _row(items, "三渲二", "为 3D 画面添加轮廓线和分层明暗")
	_cel.toggled.connect(Settings.set_cel_shading)
	_pilot = _row(items, "AI 接管", "K  随时切换自动战斗与手动驾驶")
	_pilot.toggled.connect(func(on: bool): pilot_requested.emit(on))
	_closeups = _row(items, "新敌特写", "在中控台显示新发现敌机的放大画面")
	_closeups.toggled.connect(func(on: bool): Settings.contact_closeups = on)
	_drive_volume = _option_row(items, "佩涅罗佩米飞音量", "其他佩涅罗佩（敌机）米诺夫斯基飞行声的外部音量")
	for v in DRIVE_STEPS: _drive_volume.add_item("关闭" if v == 0.0 else "%d%%" % roundi(v * 100.0))
	_drive_volume.item_selected.connect(func(i: int): Settings.set_penelope_drive_volume(DRIVE_STEPS[i]))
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

var _mission: PanelContainer
var _mission_blank: Control
## Immersive modes: operation name, what to do now, background. Empty title = no mission panel.
func set_mission(title: String, now: String, background: String) -> void:
	_mission.visible = title != ""
	_mission_blank.visible = title != ""
	var i := 1
	for text in [title, now, background, "L  飞行中打开 / 关闭任务摘要"]:
		_mission.get_child(0).get_child(i).text = text
		i += 1

func _fit_menu(center: CenterContainer) -> void:
	# A fixed viewport uses render pixels as UI units, including on 4K displays.
	center.pivot_offset = center.size * 0.5
	center.scale = Vector2.ONE * minf(center.size.x / 1600.0, center.size.y / 900.0)

func _option_row(items: VBoxContainer, title: String, hint: String) -> OptionButton:
	var row := HBoxContainer.new()
	items.add_child(row)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	text.add_child(_label(title, 21, Color.WHITE))
	text.add_child(_label(hint, 15, MUTED))
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(190, 42)
	option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	option.add_theme_font_size_override("font_size", 17)
	option.add_theme_stylebox_override("normal", _style(Color("151e31"), Color("45516a")))
	option.add_theme_stylebox_override("hover", _style(Color("23314c"), ICE))
	row.add_child(option)
	return option

func _build_resolution(items: VBoxContainer) -> void:
	var main := get_tree().root
	_original_size = main.content_scale_size
	_original_mode = main.content_scale_mode
	_original_aspect = main.content_scale_aspect
	_resolution = _option_row(items, "主屏分辨率", "固定档位在最大化和全屏时保持不变")
	for size: Vector2i in SIZES:
		_resolution.add_item("跟随窗口" if size == Vector2i.ZERO else "%d × %d" % [size.x, size.y])
	_resolution.item_selected.connect(_select_resolution)
	var cfg := ConfigFile.new()
	if not Settings.automated and cfg.load(DISPLAY_PREF) == OK:
		var index := SIZES.find(cfg.get_value("display", "size", Vector2i.ZERO))
		if index > 0:
			_resolution.select(index)
			_apply_resolution(main, SIZES[index])

func _select_resolution(index: int) -> void:
	var size: Vector2i = SIZES[index]
	_apply_resolution(get_tree().root, size)
	if Settings.automated: return
	var cfg := ConfigFile.new()
	cfg.set_value("display", "size", size)
	if cfg.save(DISPLAY_PREF) != OK: push_warning("无法保存试飞分辨率")

func _apply_resolution(main: Window, size: Vector2i) -> void:
	# Scale the completed main viewport, never the native window or the F9 console.
	if size == Vector2i.ZERO:
		main.content_scale_mode = _original_mode
		main.content_scale_aspect = _original_aspect
		main.content_scale_size = _original_size
	else:
		main.content_scale_size = size
		main.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		main.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT

func _exit_tree() -> void:
	if is_instance_valid(_resolution):
		_apply_resolution(get_tree().root, Vector2i.ZERO)

func enable_sortie_return(callback: Callable) -> void:
	var back := Button.new()
	back.text = "结束本局，返回出击页"
	back.custom_minimum_size.y = 42
	back.add_theme_font_size_override("font_size", 17)
	back.pressed.connect(callback, CONNECT_DEFERRED)
	var items := _resume.get_parent()
	items.add_child(back)
	items.move_child(back, _resume.get_index() + 1)

## 12-19 user: during playback, pick another recording (newest first) and play it.
func enable_replay_picker(paths: Array, current: String, callback: Callable) -> void:
	if paths.is_empty(): return
	var items := _resume.get_parent()
	var pick := _option_row(items, "回放其他录像", "选择后重新载入并播放（最新在前）")
	for p in paths: pick.add_item(str(p).get_file().get_basename())
	pick.select(maxi(0, paths.map(func(p): return str(p).get_file()).find(current.get_file())))
	items.move_child(pick.get_parent(), _resume.get_index())
	var play := Button.new()
	play.text = "播放所选录像"
	play.custom_minimum_size.y = 42
	play.add_theme_font_size_override("font_size", 17)
	play.pressed.connect(func(): callback.call(paths[pick.selected]), CONNECT_DEFERRED)
	items.add_child(play)
	items.move_child(play, _resume.get_index())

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
	_quality.select(Settings.quality_preset)
	_pilot.disabled = not available
	_pilot.set_pressed_no_signal(piloting)
	_pilot.text = "开启" if piloting else "关闭"
	_refresh_lighting()
	_cel.set_pressed_no_signal(Settings.cel_shading)
	_cel.text = "开启" if Settings.cel_shading else "关闭"
	_closeups.button_pressed = Settings.contact_closeups
	_drive_volume.select(_nearest_step(Settings.penelope_drive_volume))
	show()
	_resume.grab_focus()

const DRIVE_STEPS := [0.0, 0.25, 0.5, 0.75, 1.0, 1.5, 2.0]
var _drive_volume: OptionButton
func _nearest_step(v: float) -> int:
	var best := 0
	for i in DRIVE_STEPS.size():
		if absf(DRIVE_STEPS[i] - v) < absf(DRIVE_STEPS[best] - v): best = i
	return best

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
