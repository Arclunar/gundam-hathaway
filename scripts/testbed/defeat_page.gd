extends ColorRect
## 12-19 user: shown after the player is shot down - retry the same fight, or go back and pick other enemies.
signal retry_requested
signal reselect_requested

var _retry: Button

func _ready() -> void:
	name = "DefeatPage"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color("1a0508a8")
	hide()
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var items := VBoxContainer.new()
	items.custom_minimum_size.x = 420
	items.add_theme_constant_override("separation", 14)
	center.add_child(items)
	var title := Label.new()
	title.text = "机体被击毁"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color("ff8a7a"))
	items.add_child(title)
	_retry = _button(items, "重来（同样的敌人）     F7")
	_retry.pressed.connect(func(): retry_requested.emit(), CONNECT_DEFERRED)
	_button(items, "重选敌人").pressed.connect(func(): reselect_requested.emit(), CONNECT_DEFERRED)

func _button(items: VBoxContainer, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 50
	b.add_theme_font_size_override("font_size", 20)
	items.add_child(b)
	return b

func open() -> void:
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_retry.grab_focus()
