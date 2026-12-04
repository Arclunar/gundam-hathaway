extends Node
## Actual Main + PlayerController + world. No replacement flight or damage model.
## Run: Godot --path . res://tools/cockpit_lab.tscn
## Automated render/input checks: ... -- --capture <absolute output directory>
## Geometry is provisional; capture poses are explicit fixtures, not film evidence.
var main: Node
var banner: Label
var out_dir := "res://work/ckp001/captures"
var capturing := false
var checks := 0
var failed := 0
var records: Array = []
var _isolated := false
var _resetting := false
var _loaded_footer: Image
var _page_images: Array[Image] = []
var _composed_pages: Array[Image] = []

func _ready() -> void:
	Settings.begin_isolated()
	_isolated = true
	Settings.first_person = true
	var args := OS.get_cmdline_user_args()
	capturing = "--capture" in args
	var index := args.find("--capture")
	if index >= 0 and args.size() > index+1: out_dir = args[index+1]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	banner = Label.new()
	banner.position = Vector2(16, 8)
	banner.add_theme_font_size_override("font_size", 15)
	banner.add_theme_color_override("font_color", Color(0.76, 0.81, 0.94))
	banner.add_theme_color_override("font_shadow_color", Color.BLACK)
	banner.add_theme_constant_override("shadow_offset_x", 1)
	banner.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(banner)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(10)
	await _launch(SuitProfile.Id.XI)
	if "--dual-test" in args:
		await _dual_capture()
		print("DUAL_TEST_DONE ", checks," PASS / ", failed," FAIL")
		get_tree().quit(0 if failed == 0 else 1)
		return
	if "--dual-probe" in args:
		main.hud._cockpit_3d.xi_cinema.touch_console.set_enabled(true)
		await get_tree().create_timer(120).timeout
		get_tree().quit()
		return
	if capturing:
		await _capture_run()
	else:
		banner.text = "COCKPIT LAB / provisional cabin geometry | F1 view | hold MMB look, release center | M screen\nF6 XI / XI_FINAL | F7 restart | F8 screenshot | standard flight / weapons / Esc pause"
		print("COCKPIT_LAB_PLAYABLE: actual game, no fake damage or power states")

func _launch(id: int) -> void:
	if is_instance_valid(main.player):
		main._show_menu()
		await get_tree().process_frame
	main.menu.close_menu()
	main._on_start_match(id, Difficulty.Level.EASY, MapDef.Id.PACIFIC, Game.MatchMode.VERSUS, SuitProfile.Id.PENELOPE)
	main.chase.set_physics_process(true)
	await _frames(20)
	main._start_fight()
	var p = main.player
	# Explicit safe spawn fixture. Subsequent readings come from real simulation.
	p.global_position = Vector3(3000, 1800, 1500)
	p.assist_on = false
	Settings.first_person = true
	await _frames(45)
	_check(is_instance_valid(p) and p.controls_enabled and Game.phase == Game.Phase.FIGHT, "real match is playable")
	_check(main.hud._cockpit_3d.xi_cinema.visible, "new cabin dispatched from real Main")

func _unhandled_key_input(event: InputEvent) -> void:
	if capturing or _resetting or not event is InputEventKey or not event.pressed or event.echo: return
	match event.physical_keycode:
		KEY_F6:
			_resetting = true
			var next_id: int = SuitProfile.Id.XI_FINAL if main.player.profile.id == SuitProfile.Id.XI else SuitProfile.Id.XI
			await _launch(next_id)
			_resetting = false
		KEY_F7:
			_resetting = true
			await _launch(main.player.profile.id)
			_resetting = false
		KEY_F8:
			await _shot("manual_%d" % Time.get_ticks_msec())

func _frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _render_frames(n: int) -> void:
	# Physics ticks can run several times per rendered frame during catch-up.
	# Allow atlas -> 3D material -> root composite to complete before readback.
	for i in n:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

func _check(ok: bool, message: String) -> void:
	if ok:
		checks += 1
		print("LAB PASS: ", message)
	else:
		failed += 1
		push_error("LAB FAIL: "+message)

func _snapshot(tag: String) -> Dictionary:
	var p = main.player
	var cabin = main.hud._cockpit_3d.xi_cinema
	return {"tag": tag, "suit": p.profile.id, "phase": Game.phase,
		"speed_kmh": p.airspeed_kmh(), "altitude_m": p.global_position.y,
		"display_speed": main.hud.display_speed(p.airspeed_kmh()),
		"display_altitude": p.global_position.y*main.hud.ALT_DISPLAY_SCALE,
		"display_units": "existing game scales; raw speed/altitude retained separately",
		"applied_control": str(p.control_input),
		"throttle": p.fm.throttle, "boosting": p.fm.boosting,
		"hp": p.hp, "max_hp": p.max_hp, "ifield": p.ifield_hp,
		"rifle_mag": p.rifle_mag, "missiles": p.funnel_count,
		"form": p.profile.form, "local_damage": "unavailable: no local damage simulation",
		"eye_basis": str(cabin.eye.basis), "body_basis": str(p.global_basis),
		"viewport": str(cabin.view.size), "fov": cabin.eye.fov,
		"screen_mode": Settings.effective_dash_screen(), "screen_updates": cabin.screen_updates,
		"canvas_draws": cabin.surface.draw_count, "last_canvas_state": cabin.surface.last_drawn_state}

func _shot(tag: String) -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "screenshots require a real renderer")
		return
	await _frames(5)
	await _render_frames(3)
	var path := out_dir.path_join(tag+".png")
	var composed: Image = get_viewport().get_texture().get_image()
	_check(composed.save_png(path) == OK, "rendered "+path)
	var display = main.hud._cockpit_3d.xi_cinema
	var atlas: Image = display.surface_view.get_texture().get_image()
	_check(atlas.save_png(out_dir.path_join(tag+"_atlas.png")) == OK, "saved actual screen atlas "+tag)
	atlas.resize(display.ATLAS_SIZE.x, display.ATLAS_SIZE.y, Image.INTERPOLATE_LANCZOS)
	var drawn: Dictionary = display.surface.last_drawn_state
	if display.visible:
		_check(drawn.get("mode", -1) == Settings.effective_dash_screen(), "Canvas drew requested page "+tag)
		_check(drawn.get("rifle_mag", -1) == main.player.rifle_mag, "Canvas drew current magazine "+tag)
	print("LAB_DRAW ",tag," count=",display.surface.draw_count," state=",JSON.stringify(drawn))
	var footer := atlas.get_region(Rect2i(442, 210, 396, 18))
	if tag == "02_live_boost": _loaded_footer = footer
	if tag == "03_live_weapon" and _loaded_footer != null:
		_check(footer.get_data() != _loaded_footer.get_data(), "magazine change reaches atlas footer pixels")
	if tag.begins_with("11_screen_"):
		var page := atlas.get_region(Rect2i(430, 210, 420, 305))
		for previous: Image in _page_images:
			_check(page.get_data() != previous.get_data(), "page content changes actual atlas pixels "+tag)
		_page_images.append(page)
		var center_display := composed.get_region(Rect2i(645, 586, 310, 196))
		for previous: Image in _composed_pages:
			_check(_different_pixels(center_display, previous) > 1000, "page content reaches final 3D shader/composite "+tag)
		_composed_pages.append(center_display)
	records.append(_snapshot(tag))

func _different_pixels(a: Image, b: Image) -> int:
	var count := 0
	for y in a.get_height():
		for x in a.get_width():
			var delta := a.get_pixel(x,y)-b.get_pixel(x,y)
			if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) > 0.03: count += 1
	return count

func _input_action(action: String, frames: int) -> void:
	await get_tree().process_frame
	Input.action_press(action)
	# Main consumes edge-triggered actions in _process, whereas flight controls
	# run in physics. Keep the press across both phases, including catch-up ticks.
	await _render_frames(1)
	await _frames(frames)
	await _render_frames(1)
	Input.action_release(action)
	await _frames(2)
	await _render_frames(1)

func _capture_run() -> void:
	var p = main.player
	var camera = main.chase
	# Only the opponent is frozen for repeatable input checks. Player sim stays live.
	if is_instance_valid(main.enemy): main.enemy.set_physics_process(false)
	banner.text = "COCKPIT LAB / live player simulation, opponent frozen | provisional geometry"
	var initial_position: Vector3 = p.global_position
	var throttle_before: float = p.fm.throttle
	await _input_action("throttle_up", 45)
	_check(p.fm.throttle > throttle_before, "normal throttle input changes authoritative state")
	await _shot("01_live_flight")
	Input.action_press("boost")
	await _frames(60)
	_check(p.fm.boosting, "normal boost input reaches flight model")
	await _shot("02_live_boost")
	Input.action_release("boost")
	var mag_before: int = p.rifle_mag
	await _input_action("fire_primary", 10)
	_check(p.rifle_mag < mag_before, "normal rifle input consumes real magazine")
	await _shot("03_live_weapon")
	await _input_action("reload", 2)
	await _frames(180)
	_check(p.rifle_mag == p.profile.rifle_magazine, "normal reload completes")
	_check(p.global_position.distance_to(initial_position)>50, "real player simulation moved through world")
	var page_before := Settings.effective_dash_screen()
	await _input_action("cycle_dash_screen", 2)
	_check(Settings.effective_dash_screen() == (page_before+1)%Settings.DASH_SCREEN_COUNT, "normal M action changes the active instrument page")
	Settings.dash_screen_mode = Settings.DASH_SCREEN_RADAR
	var cursor_before: Vector2 = p.aim_cursor
	var aim_before: Vector3 = p.aim_dir
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_MIDDLE
	button.pressed = true
	Input.parse_input_event(button)
	await _frames(2)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(420, 150)
	Input.parse_input_event(motion)
	await _frames(10)
	_check(camera.head_look_active and camera.head_look.length()>0.5, "actual middle-mouse event independently turns head")
	_check(p.aim_cursor == cursor_before and p.aim_dir.is_equal_approx(aim_before), "full input dispatch preserves aim command while looking")
	await _shot("03b_live_headlook")
	button.pressed = false
	Input.parse_input_event(button)
	await _frames(75)
	_check(not camera.head_look_active and camera.head_look.is_zero_approx(), "actual middle-mouse release returns head")
	button.pressed = true
	Input.parse_input_event(button)
	await _frames(2)
	main._set_paused(true)
	await get_tree().process_frame
	_check(not camera.head_look_active, "pausing actual match releases head mouse capture")
	main._set_paused(false)
	button.pressed = false
	Input.parse_input_event(button)
	await _frames(5)
	var bank_before: Basis = p.global_basis
	Input.action_press("roll_left")
	await _frames(15)
	_check(p.control_input.z > 0 and not p.global_basis.is_equal_approx(bank_before), "normal roll input moves aircraft and physical stick")
	await _shot("03c_live_roll")
	Input.action_release("roll_left")
	await _frames(5)
	# Freeze only for multi-angle geometry comparisons; do not label these live flight.
	p.set_physics_process(false)
	camera.set_physics_process(false)
	banner.text = "COCKPIT LAB / fixed diagnostic pose, live state textures | provisional geometry"
	p.basis = Basis.IDENTITY
	camera.basis = p.basis
	camera.fov = 70
	for pose in [["04_front",0,0], ["05_left90",90,0], ["06_right90",-90,0], ["07_rear",180,0], ["08_down",0,-48], ["09_up",0,55], ["10_left_console",58,-35]]:
		camera.basis = p.basis * Basis(Vector3.UP, deg_to_rad(pose[1])) * Basis(Vector3.RIGHT, deg_to_rad(pose[2]))
		await _shot(pose[0])
	camera.basis = p.basis
	for mode in [Settings.DASH_SCREEN_RADAR, Settings.DASH_SCREEN_SILHOUETTE, Settings.DASH_SCREEN_CONTOUR]:
		Settings.dash_screen_mode = mode
		await _shot("11_screen_%d" % mode)
	p.basis = Basis(Vector3.BACK, deg_to_rad(45))
	camera.basis = p.basis
	await _shot("12_roll45")
	p.basis = Basis.IDENTITY
	camera.basis = p.basis
	camera.fov = 95
	await _shot("13_fov95")
	camera.fov = 70
	DisplayServer.window_set_size(Vector2i(1440,900))
	await _frames(10)
	await _shot("14_aspect_16_10")
	DisplayServer.window_set_size(Vector2i(1600,900))
	await _frames(10)
	await _benchmark()
	await _render_frames(3)
	print("LAB_F1_BEFORE ",JSON.stringify({"processing":main.is_processing(), "paused":get_tree().paused, "main_paused":main._paused, "phase":main.phase, "transition":main._transition_busy, "fpv":Settings.first_person}))
	await _input_action("toggle_fpv", 2)
	print("LAB_F1_AFTER ",JSON.stringify({"processing":main.is_processing(), "paused":get_tree().paused, "main_paused":main._paused, "phase":main.phase, "transition":main._transition_busy, "fpv":Settings.first_person}))
	await _frames(10)
	_check(not Settings.first_person and not main.hud._cockpit_3d.xi_cinema.visible, "normal F1 action switches to third person and disables cabin")
	await _shot("15_third_person")
	await _input_action("toggle_fpv", 2)
	await _frames(20)
	_check(Settings.first_person and main.hud._cockpit_3d.xi_cinema.visible, "normal F1 action returns to the same cabin")
	await _launch(SuitProfile.Id.XI_FINAL)
	if is_instance_valid(main.enemy): main.enemy.set_physics_process(false)
	await _shot("16_xi_final_live")
	_check(main.player.profile.id == SuitProfile.Id.XI_FINAL, "actual XI_FINAL match restart")
	await _launch(SuitProfile.Id.XI)
	_check(main.hud._cockpit_3d.xi_cinema.visible, "reset returns to functioning XI cabin")
	await _dual_capture()
	var file := FileAccess.open(out_dir.path_join("evidence.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks_passed":checks,"checks_failed":failed,"records":records}, "\t"))
	file.close()
	print("COCKPIT_LAB_DONE ",checks," PASS / ",failed," FAIL; evidence: ",out_dir)
	Settings.end_isolated()
	_isolated = false
	get_tree().quit(0 if failed == 0 else 1)

func _dual_capture() -> void:
	var p = main.player
	p.set_physics_process(false)
	main.chase.set_physics_process(false)
	var cabin = main.hud._cockpit_3d.xi_cinema
	var console = cabin.touch_console
	console.set_enabled(true)
	await _render_frames(8)
	_check(console.window.get_window_id() != get_window().get_window_id(), "auxiliary is a distinct native Window")
	_check(not cabin.composite.visible and cabin.view.render_target_update_mode == SubViewport.UPDATE_DISABLED, "dual mode hides and suspends main cabin solids")
	var console_id: int = console.window.get_instance_id()
	for mode in 3:
		console.page_buttons[mode].pressed.emit()
		await _frames(8)
		await _render_frames(4)
		_check(Settings.effective_dash_screen() == mode, "auxiliary page command uses shared state")
		_check(console.window.get_texture().get_image().save_png(out_dir.path_join("20_touch_page_%d.png"%mode)) == OK, "saved native auxiliary page")
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("21_dual_main.png"))
	# Native Window GUI routing: pointer events, not direct callback invocation.
	await get_tree().create_timer(0.25).timeout
	var hit: Vector2 = console.page_buttons[0].get_global_rect().get_center()
	console.window.notify_mouse_entered()
	var motion := InputEventMouseMotion.new()
	motion.window_id = console.window.get_window_id()
	motion.position = hit
	motion.global_position = hit
	console.window.push_input(motion, true)
	print("GUI_PROBE hit=",hit," hovered=",console.window.gui_get_hovered_control()," button=",console.page_buttons[0].get_global_rect()," visible=",console.page_buttons[0].is_visible_in_tree()," disabled=",console.window.gui_disable_input," rect=",console.window.get_visible_rect()," transform=",console.window.get_final_transform()," target=",console.page_buttons[0].get_viewport())
	var click := InputEventMouseButton.new()
	click.window_id = console.window.get_window_id()
	click.position = hit
	click.global_position = hit
	click.button_index = MOUSE_BUTTON_LEFT
	click.button_mask = MOUSE_BUTTON_MASK_LEFT
	click.pressed = true
	console.window.push_input(click, true)
	click = click.duplicate()
	click.pressed = false
	click.button_mask = 0
	console.window.push_input(click, true)
	await _render_frames(2)
	_check(Settings.effective_dash_screen() == Settings.DASH_SCREEN_RADAR, "auxiliary GUI routes local pointer clicks to page buttons")
	var weapon: Button = console._actions[1]
	var slot_before: int = p.weapon_index
	weapon.pressed.emit()
	var slot_after: int = p.weapon_index
	weapon.pressed.emit()
	_check(slot_after != slot_before and p.weapon_index == slot_after, "duplicate mouse/touch activation dispatches weapon command once")
	console._take_focus()
	var mag: int = p.rifle_mag
	var aim: Vector2 = p.aim_cursor
	Input.action_press("fire_primary")
	p.set_physics_process(true)
	await _frames(10)
	Input.action_release("fire_primary")
	_check(p.rifle_mag == mag and p.aim_cursor == aim, "auxiliary focus blocks global mouse fire and aim")
	console.window.close_requested.emit()
	await _render_frames(4)
	_check(not console.active and cabin.composite.visible and p.controls_enabled, "closing touch console restores single cabin and controls")
	console.set_enabled(true)
	await _render_frames(4)
	_check(console.window.get_instance_id() == console_id, "reopening reuses one native window")
	console.set_enabled(false)
	records.append({"tag":"dual_windows","touch_hardware":"not physically tested; commands and focus simulated", "screen_count":DisplayServer.get_screen_count(),"main_size":str(DisplayServer.screen_get_size(DisplayServer.get_primary_screen())),"aux_position":str(console.window.position),"aux_size":str(console.window.size)})

func _benchmark() -> void:
	# Paused simulation and fixed camera; shader TIME may still animate the ocean.
	# Compare ABBA passes to expose warm-up/order effects. Count rendered frames,
	# not process_frame signals or physics ticks, and keep the HUD path constant.
	var old_limit := Engine.max_fps
	var old_vsync := DisplayServer.window_get_vsync_mode()
	var old_paused := get_tree().paused
	var main_processing: bool = main.is_processing()
	main.set_process(false)
	get_tree().paused = true
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var cockpit = main.hud._cockpit_3d
	for pass_index in 4:
		var enabled: bool = [false, true, true, false][pass_index]
		cockpit.set_process(false)
		if enabled:
			cockpit.set_process(true)
		else:
			cockpit.xi_cinema.sync(main.hud, false, 0.0)
			cockpit.panorama.sync(main.hud, false)
			# Keep the HUD dispatcher active so it does not draw its old 2D fallback.
			cockpit.show()
		await _render_frames(120)
		var start := Time.get_ticks_usec()
		var draw_calls := 0.0
		var timings: Array[float] = []
		var previous := Time.get_ticks_usec()
		for i in 240:
			await _render_frames(1)
			var now := Time.get_ticks_usec()
			timings.append((now-previous)/1000.0)
			previous = now
			draw_calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		timings.sort()
		var row := {"tag":"benchmark", "pass":pass_index,"cabin_enabled":enabled,"frames":240,
			"wall_ms_per_frame": (Time.get_ticks_usec()-start)/240000.0,
			"median_frame_ms":timings[120],"p95_frame_ms":timings[228],
			"draw_calls_monitor":draw_calls/240,
			"video_memory_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
			"gpu_frame_ms":"not available from Performance API; not measured",
			"conditions":"1600x900 fixed night Pacific camera, paused simulation, shader time live, same HUD path, uncapped, vsync off; ABBA, 120 render-frame warmup + 240 render-frame sample"}
		records.append(row)
		print("LAB_BENCH ",JSON.stringify(row))
	Engine.max_fps = old_limit
	DisplayServer.window_set_vsync_mode(old_vsync)
	get_tree().paused = old_paused
	main.set_process(main_processing)
	cockpit.set_process(true)

func _exit_tree() -> void:
	if _isolated: Settings.end_isolated()
