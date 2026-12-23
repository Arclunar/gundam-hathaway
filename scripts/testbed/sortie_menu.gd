extends Control
## The sortie screen returns the same arguments used by direct launch and movie playback.
signal depart(args: PackedStringArray)
const V := preload("res://scripts/ui/menu_visuals.gd")
const Config := preload("res://scripts/testbed/combat_launch_config.gd")
const PAGES := ["选择自机", "敌机编组", "作战环境", "作战规则", "试飞设置"]
const PLAYERS := ["XI", "PENELOPE", "GUSTAV00", "MESSER_M01", "MESSER_F01", "MESSER_CMD", "ARIZEUS"]
## 12-20 user: one entry for Xi / Penelope / Gustav tests - the custom-launcher options live here too.
const RULES := ["难度", "测试模式", "第二种敌机", "第二种数量", "自动录制"]
const DIFFICULTIES := ["EASY", "NORMAL", "HARD", "SUPER_HARD"]
const DIFFICULTY_CN := ["简单", "中等", "困难", "超级困难"]
const SETTINGS := ["画质预设", "三渲二", "动态光照", "新敌特写", "音效音量", "引擎音量", "警报音量"]
const BUSES := [Settings.BUS_SFX, Settings.BUS_ENGINE, Settings.BUS_ALARM]
const GOLD := V.FOCUS
const DIM := Color("93a7b8")
const INK := Color("080f18")
const PAGE := Rect2(588, 160, 932, 640)
const START := Rect2(80, 652, 441, 74)
const EXIT := Rect2(80, 747, 441, 51)
var catalog := Config.options()
var profiles := {}
var maps: Array[MapDef] = []
static var pilot := 0
static var opponent := 0
static var count := 2
static var environment := 0
static var difficulty := 1
static var normal_mode := false
static var opponent2 := -1 # -1 = none
static var count2 := 1
static var record := false
var immersive := false # 12-20: opened by launch_immersive (title only; the flag itself is kept by the testbed)
var immersive_city := false # 12-22: coastal city story mode: the story brings the enemies, the map is fixed
var pages := [0, 1, 2, 3, 4] # indices into PAGES / RULES on offer
var rules := [0, 1, 2, 3, 4]
var page := 0
var cursor := 0
var inside := false
var starting := false
var font := SystemFont.new()
var logo: Texture2D
var hover := -1

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Settings.apply_audio()
	DisplayServer.window_set_title("闪光的哈萨维  /  模拟试飞")
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "sans-serif"])
	logo = MainMenu.title_texture()
	for entry in catalog.suits:
		profiles[entry.code] = SuitProfile.by_id(SuitProfile.Id[entry.code])
	for entry in catalog.maps:
		maps.append(MapDef.by_id(MapDef.Id[entry.code]))
	if immersive_city:
		pages = [0, 3, 4]
		rules = [0, 1, 4]
	resized.connect(queue_redraw)

func _rows() -> int:
	return [PLAYERS.size(), catalog.suits.size() + 1, maps.size(), rules.size(), SETTINGS.size()][page]

func _row(i: int) -> Rect2:
	var h := minf(92.0, (322.0 if page == 0 else 534.0) / _rows()) # the pilot page keeps room for the info below
	return Rect2(PAGE.position.x + 29, 246 + h * i, PAGE.size.x - 58, h - 7)

func _nav(i: int) -> Rect2:
	return Rect2(80, 276 + i * 77, 441, 64)

func _select_page(i: int) -> void:
	page = i
	cursor = [pilot, opponent + 1 if count else 0, environment, 0, 0][page]
	inside = false
	hover = -1
	queue_redraw()

func _step_page(d: int) -> void: _select_page(pages[posmod(pages.find(page) + d, pages.size())])

func _values() -> Array:
	var values := [["性能优先", "平衡", "高画质", "自定义"][Settings.quality_preset],
		"开启" if Settings.cel_shading else "关闭",
		["关闭", "仅自身", "完整"][Settings.effect_lighting],
		"开启" if Settings.contact_closeups else "关闭"]
	for bus in BUSES: values.append("%d%%" % roundi(Settings.volume(bus) * 100))
	return values

func _rule_values() -> Array:
	return [DIFFICULTY_CN[difficulty], "正常（受伤、有限弹药）" if normal_mode else "无敌（无限弹药）",
		profiles[catalog.suits[opponent2].code].display_name if opponent2 >= 0 else "不加",
		"%d 台" % count2 if opponent2 >= 0 else "—", "开启" if record else "关闭"]

func _choose(direction: int) -> void:
	Audio.play_ui("ui_select")
	match page:
		0: pilot = cursor
		1:
			if cursor == 0:
				count = clampi(count + direction, 0, int(catalog.max_enemies))
			else:
				opponent = cursor - 1
				count = maxi(1, count)
		2: environment = cursor
		3:
			match rules[cursor]:
				0: difficulty = posmod(difficulty + direction, DIFFICULTIES.size())
				1: normal_mode = not normal_mode
				2: opponent2 = posmod(opponent2 + 1 + direction, catalog.suits.size() + 1) - 1
				3: count2 = clampi(count2 + direction, 1, int(catalog.max_enemies))
				4: record = not record
		4:
			match cursor:
				0: Settings.set_quality_preset(posmod(Settings.quality_preset + direction, 3))
				1: Settings.set_cel_shading(not Settings.cel_shading)
				2: Settings.effect_lighting = posmod(Settings.effect_lighting + direction, 3)
				3: Settings.contact_closeups = not Settings.contact_closeups
				_:
					var bus: String = BUSES[cursor - 4]
					Settings.set_volume(bus, Settings.volume(bus) + direction * 0.05)
	queue_redraw()

func _launch() -> void:
	if starting: return
	var args := PackedStringArray(["--simulation", "--map", "PACIFIC" if immersive_city else catalog.maps[environment].code,
		"--enemy-type", "GUSTAV00" if immersive_city else catalog.suits[opponent].code, "--enemy-count", "1" if immersive_city else str(count)])
	args.append_array(["--difficulty", DIFFICULTIES[difficulty], "--test-mode", "NORMAL" if normal_mode else "INVINCIBLE"])
	var second := mini(count2, int(catalog.max_enemies) - count) if opponent2 >= 0 and not immersive_city else 0
	if second > 0: args.append_array(["--enemy-type2", catalog.suits[opponent2].code, "--enemy-count2", str(second)])
	if immersive_city or count + second > 0: args.append("--enemies")
	if record: args.append("--record")
	if PLAYERS[pilot] == "PENELOPE": args.append("--penelope")
	if PLAYERS[pilot] == "ARIZEUS": args.append("--player-arizeus")
	if PLAYERS[pilot] == "GUSTAV00": args.append("--player-gustav")
	if PLAYERS[pilot].begins_with("MESSER_"): args.append_array(["--player-messer", PLAYERS[pilot].trim_prefix("MESSER_")])
	starting = true
	Audio.play_ui("ui_confirm")
	queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	depart.emit(args)

func _input(event: InputEvent) -> void:
	if starting: return
	if event is InputEventMouse:
		var p: Vector2 = event.position - _origin()
		var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
		hover = -1
		if START.has_point(p):
			hover = 104
			if click: _launch()
		elif EXIT.has_point(p):
			hover = 105
			if click: get_tree().quit()
		else:
			for i in pages.size():
				if _nav(i).has_point(p):
					hover = i
					if click:
						_select_page(pages[i])
						Audio.play_ui("ui_select")
					break
			for i in _rows():
				var r := _row(i)
				if not r.has_point(p): continue
				cursor = i
				inside = true
				if click: _choose(-1 if p.x > r.end.x - 270 and p.x < r.end.x - 130 else 1)
				break
		queue_redraw()
	elif event is InputEventKey and event.pressed and not event.echo:
		hover = -1
		match event.keycode:
			KEY_UP, KEY_DOWN:
				var d := 1 if event.keycode == KEY_DOWN else -1
				if inside: cursor = posmod(cursor + d, _rows())
				else: _step_page(d)
			KEY_TAB: _step_page(-1 if event.shift_pressed else 1)
			KEY_ESCAPE: inside = false
			KEY_LEFT, KEY_RIGHT:
				if not inside: inside = true
				elif page >= 3 or (page == 1 and cursor == 0): _choose(1 if event.keycode == KEY_RIGHT else -1)
				else: inside = false
			KEY_ENTER, KEY_KP_ENTER:
				if inside: _choose(1)
				else: inside = true
			KEY_SPACE: _launch()
			KEY_F10: get_tree().quit()
			_: return
		get_viewport().set_input_as_handled()
		queue_redraw()

func _origin() -> Vector2:
	return ((size - Vector2(1600, 900)) * 0.5).floor()

func _text(x: float, y: float, value: String, points := 20, color := V.TEXT, right := false) -> void:
	if right: x -= font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	draw_set_transform(_origin())
	var m: MapDef = MapDef.by_id(MapDef.Id.PACIFIC) if immersive_city else maps[environment]
	var unit: SuitProfile = profiles[PLAYERS[pilot]]
	var enemy: SuitProfile = profiles[catalog.suits[opponent].code]
	# A muted orbital grid takes its colour from the selected map.
	var center := Vector2(1360, 860)
	for i in range(1, 13):
		draw_arc(center, 116 * i, PI, TAU, 128, Color(m.accent, 0.07), 1, true)
	for i in range(18):
		draw_line(center, center + Vector2.LEFT.rotated(i * PI / 18) * 1700, Color(m.accent, 0.045))
	if logo: draw_texture_rect(logo, Rect2(80, 48, 344, 102), false)
	else: _text(80, 112, "闪光的哈萨维", 38)
	_text(80, 210, "沉浸战场 · 海滨城市" if immersive_city else ("沉浸战场" if immersive else "模拟试飞"), 34)
	_text(82, 240, "S I M U L A T I O N     /     0 1", 14, GOLD)
	for i in pages.size():
		var r := _nav(i)
		var here: bool = page == pages[i]
		V.row(self, r, GOLD, here or hover == i)
		_text(105, r.position.y + 39, "0%d" % (i + 1), 16, GOLD if here else DIM)
		_text(158, r.position.y + 41, PAGES[pages[i]], 24, GOLD if here else V.TEXT)
		_text(493, r.position.y + 39, "›", 25, DIM, true)
	V.row(self, START, GOLD, true, true)
	_text(107, 699, "准备中…" if starting else ("开始出击" if immersive_city or count or opponent2 >= 0 else "自由飞行"), 27, GOLD)
	_text(446, 697, "SPACE", 16, V.TEXT if hover == 104 else DIM, true)
	V.row(self, EXIT, DIM, hover == 105)
	_text(107, 781, "退出游戏", 19, DIM)
	_text(488, 781, "F10", 15, DIM, true)
	var hostiles := "%s  × %d" % [enemy.display_name, count] if count else "无敌机"
	if opponent2 >= 0: hostiles = ("%s + " % hostiles if count else "") + "%s × %d" % [profiles[catalog.suits[opponent2].code].display_name, count2]
	if immersive_city: hostiles = "由剧情决定"
	var summary := [unit.display_name, hostiles, m.name_cn]
	for i in 3:
		var x := 591 + i * 318
		_text(x, 75, ["自机", "敌机", "环境"][i], 16, DIM)
		_text(x, 116, summary[i], 23, [unit.accent, V.TEXT, m.accent][i])
	V.panel(self, PAGE)
	_text(620, 215, PAGES[page], 28)
	_text(1488, 211, ["PLAYER", "HOSTILES", m.code, "RULES", "OPTIONS"][page], 16, GOLD, true)
	var values := _values()
	for i in _rows():
		var r := _row(i)
		var y := r.get_center().y
		var active: bool = [i == pilot, i == opponent + 1 and count > 0, i == environment, false, false][page]
		var tint := GOLD
		var label := ""
		var detail := ""
		var left := r.position.x + 26
		var adjust := false
		if page == 1 and i == 0:
			label = "敌机数量"
			detail = "%d 台" % count if count else "自由飞行"
			adjust = true
		elif page <= 1:
			var profile: SuitProfile = profiles[PLAYERS[i] if page == 0 else catalog.suits[i - 1].code]
			label = profile.display_name
			detail = profile.model_name
			tint = profile.accent
		elif page == 2:
			label = maps[i].name_cn
			detail = maps[i].code
			tint = maps[i].accent
			left += 46
		elif page == 3:
			label = RULES[rules[i]]
			detail = _rule_values()[rules[i]]
			adjust = true
		else:
			label = SETTINGS[i]
			detail = values[i]
			adjust = true
		V.row(self, r, tint, active or (inside and cursor == i))
		if inside and cursor == i: V.selected_line(self, r)
		if page == 2:
			var swatch := Rect2(left - 46, y - 12, 26, 24)
			draw_rect(swatch, maps[i].ground_swatch)
			draw_rect(swatch, Color(tint, 0.7), false, 1)
		_text(left, y + 8, label, 21, tint if active else V.TEXT)
		if adjust:
			_text(r.end.x - 234, y + 8, "‹", 26, GOLD)
			_text(r.end.x - 36, y + 8, "›", 26, GOLD)
			_text(r.end.x - 130 - font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x / 2, y + 7, detail, 20)
		else:
			_text(r.end.x - 112, y + 6, detail, 16, DIM, true)
			if active: _text(r.end.x - 22, y + 6, "已选", 16, GOLD, true)
	if page == 0:
		draw_line(Vector2(646, 576), Vector2(1454, 576), V.EDGE)
		_text(646, 634, unit.model_name, 24, unit.accent)
		_text(646, 687, "机体高度    %.1f m" % unit.target_height, 20, DIM)
		_text(646, 737, "F1  切换视角       K  AI 接管       O  录制", 18, DIM)
	draw_line(Vector2(80, 830), Vector2(1520, 830), V.EDGE)
	_text(80, 867, "Tab  切换栏目      ↑ ↓  移动      ← →  调整      Enter  选择      Esc  返回栏目", 17, DIM)
	_text(1520, 867, "空格  出击", 18, GOLD, true)
