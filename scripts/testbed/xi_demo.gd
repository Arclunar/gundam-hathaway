extends Node
## F12 scripted combat demo (`xi_testbed.tscn -- --simulation --enemies --demo`), recorded with Movie Maker by
## xi_demo_record.cmd. Inputs are injected inside Godot (Input.parse_input_event), never OS-level.
## Scripted parts (stated in the caption too): enemy placement, one forced incoming missile, and the final
## Gustav's HP is lowered before the finishing salvo so the kill lands inside the time budget.

var tb # xi_testbed.gd
var caption: Label
var marks: Array = [] # [time_s, label] for the delivery note
var t0 := 0

func run(testbed) -> void:
	tb = testbed
	var layer := CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	caption = Label.new()
	caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	caption.offset_top = -215.0
	caption.offset_bottom = -175.0
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_constant_override("outline_size", 6)
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_font_size_override("font_size", 30)
	caption.add_theme_color_override("font_shadow_color", Color.BLACK)
	layer.add_child(caption)
	tb.banner.visible = false
	t0 = Engine.get_physics_frames()
	var p = tb.player
	var a: Node3D = tb.enemy_nodes[0]
	var b: Node3D = tb.enemy_nodes[1]
	for e in tb.enemy_nodes: e.set_physics_process(false) # parked until their segment

	# R7: mostly the single-screen cockpit with the console screens hidden (F11 off); short third-person bits.
	p.input_adapter.cockpit_console_visible = false
	# ---- Third person intro ----
	Settings.first_person = false
	tb.chase.first_person = false
	await _seg("第三人称 · 飞行", 0.3)
	await _hold([KEY_W], 2.0)
	await _hold([KEY_SPACE, KEY_A], 1.0)

	# ---- Cockpit (main) ----
	_cockpit(true)
	await _seg("驾驶舱视角（中控屏隐藏）· 飞行与滚转", 0.3)
	await _hold([KEY_W], 2.0)
	await _mouse(Vector2(140, -30), 1.2)
	await _hold([KEY_SPACE, KEY_D], 1.0)
	await _mouse(Vector2(-140, 30), 1.0)

	_place(a, p, 900.0, 0.0)
	await _seg("驾驶舱 · 光束步枪 AUTO", 0.4)
	await _click(MOUSE_BUTTON_LEFT, 0.12, 5, 0.3)
	await _wheel(1) # AUTO -> CHARGE
	await _seg("驾驶舱 · 光束步枪 CHARGE（按住蓄力）", 0.3)
	await _click(MOUSE_BUTTON_LEFT, 1.7, 1, 0.6)
	await _wheel(1) # CHARGE -> BURST
	await _seg("驾驶舱 · 光束步枪 BURST", 0.3)
	await _click(MOUSE_BUTTON_LEFT, 0.12, 2, 0.6)
	await _wheel(1) # back to AUTO
	await _seg("驾驶舱 · 火神炮（按住鼠标前侧键）", 0.2)
	tb.player.input_adapter.side_held = true # 12-18: key 2 = flak
	await _wait(2.0)
	tb.player.input_adapter.side_held = false

	await _seg("驾驶舱 · 导弹全弹（F）· 膝甲+肘端 12 发", 0.3)
	await _tap(KEY_F)
	await _wait(2.0)
	await _seg("驾驶舱 · 导弹单发 / 连发（Space+F）", 0.2)
	await _hold([KEY_SPACE], 0.05)
	await _hold([KEY_SPACE, KEY_F], 0.1)
	await _wait(0.5)
	await _hold([KEY_SPACE, KEY_F], 1.4)
	await _wait(0.8)
	await _seg("驾驶舱 · 后裙甲浮游导弹（G）", 0.2)
	await _tap(KEY_G)
	await _wait(0.6)
	await _hold([KEY_G], 0.5)
	await _wait(1.2)

	await _seg("驾驶舱 · 举盾（后侧键）· 盾上沿在画面下缘", 0.2)
	await _hold_mouse(MOUSE_BUTTON_XBUTTON1, 1.8)
	await _wait(0.5)

	await _seg("驾驶舱 · 敌方来袭导弹 · 告警", 0.2)
	b.set_physics_process(true)
	_place(b, p, 1500.0, 25.0)
	var from: Vector3 = p.global_position + (-p.global_basis.z) * 1400.0 + p.global_basis.x * 300.0
	Missile.spawn(tb.projectiles, from, (p.global_position - from).normalized(), p, b)
	await _wait(3.0)

	await _seg("驾驶舱 · 光束军刀 三连击（3）· 第 2/3 段突进", 0.2)
	_place(a, p, 300.0, 0.0)
	await _wait(0.3)
	await _combo()
	await _wait(1.2)

	# ---- Short third-person look at the blade ----
	_cockpit(false)
	await _seg("第三人称正面 · 举盾", 0.2)
	_front(p, 1.2, 2.4) # not awaited
	await tb._mouse_button(MOUSE_BUTTON_XBUTTON1, true)
	await _wait(1.25)
	await _seg("第三人称近景 · 举盾时的左肩 / 颈部", 0.0)
	_shoulder(p, 1.6)
	await _wait(1.6)
	await tb._mouse_button(MOUSE_BUTTON_XBUTTON1, false)
	await _wait(0.5)
	await _seg("第三人称正面近景 · 导弹全弹（屈膝 · 肘端朝前）", 0.0)
	_front(p, 1.8, 1.3)
	await _tap(KEY_F)
	await _wait(1.8)
	await _seg("第三人称 · 光束军刀刀身", 0.2)
	_place(a, p, 2000.0, 0.0)
	await _wait(0.4)
	_orbit(p, 3.4) # side camera runs during the combo (not awaited) so the blade reads clear of the body
	await _combo()
	await _wait(0.6)

	_cockpit(true)
	_place(a, p, 800.0, 0.0)
	await _seg("驾驶舱 · 击破古斯塔夫（演示中残血）", 0.4)
	a.hp = minf(a.hp, a.max_hp * 0.05)
	await _click(MOUSE_BUTTON_LEFT, 0.12, 4, 0.3)
	await _tap(KEY_F)
	for i in 300:
		if not a.alive: break
		await tb._frames(1)
	await _seg("击破" if not a.alive else "（目标未击破）", 2.5)
	print("DEMO_MARKS ", JSON.stringify(marks))
	print("DEMO_DONE frames=", Engine.get_physics_frames() - t0, " killed=", not a.alive)

func _cockpit(on: bool) -> void:
	Settings.first_person = on
	tb.chase.first_person = on

## Three presses inside each chain window; marks the blade state for the delivery note.
func _combo() -> void:
	var p = tb.player
	for press in 3:
		await _tap(KEY_3)
		for i in 90: # wait for this stage to start, then for its chain window to open
			if p.slash_stage == press + 1:
				var w: Array = p.SLASH_STAGES[press + 1]["window"]
				if w.is_empty() or p.slash_time >= w[0] + 0.03: break
			await tb._frames(1)
		marks.append([snappedf(_now(), 0.1), "saber stage %d blade=%s" % [tb.player.slash_stage, tb.player._blade != null and tb.player._blade.is_visible_in_tree()]])
	await _wait(1.0)

func _now() -> float:
	return float(Engine.get_physics_frames() - t0) / Engine.physics_ticks_per_second

func _seg(text: String, pause: float) -> void:
	caption.text = text
	marks.append([snappedf(_now(), 0.1), text])
	await _wait(pause)

func _wait(s: float) -> void:
	await tb._frames(int(s * Engine.physics_ticks_per_second))

func _tap(code: int) -> void:
	await tb._key(code, true)
	await tb._frames(2)
	await tb._key(code, false)

func _hold(codes: Array, s: float) -> void:
	for c in codes: await tb._key(c, true)
	await _wait(s)
	for c in codes: await tb._key(c, false)

func _click(button: MouseButton, hold: float, count: int, gap: float) -> void:
	for i in count:
		await tb._mouse_button(button, true)
		await _wait(hold)
		await tb._mouse_button(button, false)
		await _wait(gap)

func _wheel(steps: int) -> void:
	for i in steps:
		await tb._mouse_button(MOUSE_BUTTON_WHEEL_DOWN, true)
		await tb._mouse_button(MOUSE_BUTTON_WHEEL_DOWN, false)
	await tb._frames(2)

## Spread a mouse turn over `s` seconds (in-engine events only).
func _mouse(total: Vector2, s: float) -> void:
	var n := maxi(int(s * Engine.physics_ticks_per_second / 2), 1)
	for i in n:
		var m := InputEventMouseMotion.new()
		m.relative = total / n
		m.screen_relative = m.relative
		Input.parse_input_event(m)
		await tb._frames(2)

## Demo camera: half orbit from the side so the pointed feet read in cruise.
func _orbit(p: Node3D, s: float) -> void:
	var cam := Camera3D.new()
	cam.fov = 45.0
	add_child(cam)
	cam.make_current()
	var n := int(s * Engine.physics_ticks_per_second)
	var d: float = p.profile.target_height * 2.2
	for i in n:
		var k := float(i) / n
		var dir: Vector3 = (-p.global_basis.x).rotated(p.global_basis.y, lerpf(-0.6, 0.6, k))
		cam.global_position = p.global_position + dir * d + p.global_basis.y * d * 0.15
		cam.look_at(p.global_position, p.global_basis.y)
		await tb._frames(1)
	tb.chase.make_current()
	cam.queue_free()

func _hold_mouse(button: MouseButton, s: float) -> void:
	await tb._mouse_button(button, true)
	await _wait(s)
	await tb._mouse_button(button, false)

## Front three-quarter camera (slightly above), for shield / salvo pose and shoulder clipping checks.
func _front(p: Node3D, s: float, dist_h: float) -> void:
	var cam := Camera3D.new()
	cam.fov = 45.0
	add_child(cam)
	cam.make_current()
	var d: float = p.profile.target_height * dist_h
	for i in int(s * Engine.physics_ticks_per_second):
		var dir: Vector3 = (-p.global_basis.z).rotated(p.global_basis.y, 0.35)
		cam.global_position = p.global_position + dir * d + p.global_basis.y * d * 0.25
		cam.look_at(p.global_position, p.global_basis.y)
		await tb._frames(1)
	tb.chase.make_current()
	cam.queue_free()

## Close-up on the left shoulder / neck from the front-left (shield clipping check).
func _shoulder(p: Node3D, s: float) -> void:
	var cam := Camera3D.new()
	cam.fov = 40.0
	add_child(cam)
	cam.make_current()
	var d: float = p.profile.target_height * 0.75
	for i in int(s * Engine.physics_ticks_per_second):
		var at: Vector3 = p.global_transform * p.rig_anchor("UpperArm.L")
		var dir: Vector3 = (-p.global_basis.z).rotated(p.global_basis.y, 0.6 * signf(p.rig_anchor("UpperArm.L").x))
		cam.global_position = at + dir * d + p.global_basis.y * d * 0.3
		cam.look_at(at, p.global_basis.y)
		await tb._frames(1)
	tb.chase.make_current()
	cam.queue_free()

func _place(e: Node3D, p: Node3D, dist: float, side: float) -> void:
	e.global_position = p.global_position + (-p.global_basis.z) * dist + p.global_basis.x * side
	if e.get("fm") != null: e.fm.align_velocity(-p.global_basis.z)
