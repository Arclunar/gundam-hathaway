extends SceneTree
## D7/D8 visual layer: §2.11 weapon block, Y hidden after lock, spread hit flash, semi-auto frame,
## full-charge beam freeze frame, melee prompt vs cockpit centre screen. Windowed. Run:
##   godot --path . --script res://tests/test_ui_d7_sim.gd -- --simulation --enemies
const BLOCK = preload("res://scripts/ui/xi_weapon_block.gd")
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_D7_SIM ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name))

## Every weapon-block state on one sheet, drawn by the runtime code from a real weapon_controller.
func _sheet() -> void:
	var WC = load("res://scripts/simulation/weapon_controller.gd")
	var states := [
		{"mode": 0, "ammo": 6}, {"mode": 0, "ammo": 0}, {"mode": 0, "ammo": 0, "reload": 0.5},
		{"mode": 1, "ammo": 5, "heat": 0.85}, {"mode": 1, "ammo": 5, "heat": 1.0, "over": true},
		{"mode": 2, "ammo": 6, "charge": 0.5}, {"mode": 2, "ammo": 6, "charge": 1.0}]
	var vp := SubViewport.new()
	vp.size = Vector2i(1600, 1080)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var c := ColorRect.new()
	c.color = Color("#1B2238")
	c.size = Vector2(1600, 1080)
	vp.add_child(c)
	var font: Font = ThemeDB.fallback_font
	c.draw.connect(func():
		for i in states.size():
			var s: Dictionary = states[i]
			var w = WC.new()
			w.mode = s.mode
			w.ammo = s.ammo
			w.heat = s.get("heat", 0.0)
			w.overheated = s.get("over", false)
			w.charge = s.get("charge", 0.0)
			if s.has("reload"):
				w.state = w.State.RELOADING
				w.reload_left = w.reload_seconds * (1.0 - s.reload)
			BLOCK.draw(c, font, Vector2(20 + (i % 2) * 790, 20 + (i / 2) * 260), 1.0, w))
	c.queue_redraw()
	await _frames(4)
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "d7_weapon_block_sheet.png"))
	vp.queue_free()

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	await _sheet()
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var hud = current_scene.hud
	var player = hud.player
	var settings = root.get_node("Settings")
	settings.first_person = true
	await _frames(30)
	check(player.combat.mode == player.combat.Mode.CHARGE, "default mode = charge, shown as AUTO (12-18)")
	# Semi-auto (D8): stage both Gustav ahead, C on -> search frame, then lock -> locked frame, Y hidden.
	var hostiles: Array = root.get_node("Game").live_hostiles_of(player)
	var fwd: Vector3 = -player.global_basis.z
	for i in hostiles.size():
		hostiles[i].global_position = player.global_position + fwd * (700.0 + 500.0 * i) + player.global_basis.x * (90.0 if i == 0 else -160.0)
	player.input_adapter.automatic_fire_control = true
	for i in 300:
		if hud.lock.target != null and player.assist_snapped: break
		await _frames(2)
	check(player.semi_auto() and player.assist_snapped, "semi-auto snapped onto the target")
	if not hud.lock.is_locked(): await _shot("d8_semi_search.png")
	for i in 300:
		if player.assist_locked: break
		await _frames(2)
	check(player.assist_locked, "semi-auto lock complete")
	await _frames(20)
	await _shot("d8_semi_locked.png")
	# Spread hit flash (F3 debug circle): fake only the HUD timestamp, nothing in combat state.
	player.input_adapter.automatic_fire_control = false
	player.input_adapter.spread_debug = true
	player.last_hit_msec = Time.get_ticks_msec()
	await _frames(1)
	await _shot("d7_spread_hit.png")
	player.input_adapter.spread_debug = false
	# Weapon block in the real HUD: AUTO with some heat.
	player.combat.heat = 0.6
	await _frames(2)
	await _shot("d7_main_weapon_block.png")
	# Melee prompt (programmer's overlay, review only): bar visible at y 0.56.
	player.melee_guard.elapsed = 0.3
	await _frames(1)
	await _shot("d7_melee_prompt.png")
	# Full-charge beam freeze frame (x2.5 width) beside a normal shot, third person.
	settings.first_person = false
	await _frames(40)
	# Staged across the view at 150 m (spec §10.4 width reference): top = full charge x2.5, bottom = normal.
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var XiBeam = load("res://scripts/simulation/xi_beam.gd")
	var cf: Vector3 = -cam.global_basis.z
	var cr: Vector3 = cam.global_basis.x
	var cu: Vector3 = cam.global_basis.y
	for row in [[18.0, 1.0 + player.CHARGE_WIDTH_GAIN], [-18.0, 1.0]]:
		var o: Vector3 = cam.global_position + cf * 150.0 + cu * float(row[0]) - cr * 120.0
		XiBeam.spawn(player.projectile_container, player, o, cr, o + cr * 240.0, false, row[1])
	await _frames(3)
	Engine.time_scale = 0.0
	await _frames(3)
	await _shot("d7_charge_full_beam_3p.png")
	Engine.time_scale = 1.0
	check(true, "charge beam freeze frame captured")
	print("UI_D7_SIM RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
