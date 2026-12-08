extends SceneTree
## make_xi_better (12-07) visual items: E12 Y visibility, E5 guard card, F5 world-fixed bus, F9 velocity marker,
## E6 3D Y in third person, F4 console ENG VOL key, F6 real incoming missile marker. Windowed. Run:
##   godot --path . --script res://tests/test_ui_e_sim.gd -- --simulation --enemies
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0
var hud
var player

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_E_SIM ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name))

func _attitude(b: Basis) -> void:
	player.dynamics.attitude = b
	player.dynamics.target_attitude = b
	player.dynamics.cruise_heading = b

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	hud = current_scene.hud
	player = hud.player
	var settings = root.get_node("Settings")
	settings.first_person = true
	player.input_adapter.automatic_fire_control = false  # semi-auto is on by default
	await _frames(30)
	var hostiles: Array = root.get_node("Game").live_hostiles_of(player)
	var fwd: Vector3 = -player.global_basis.z
	for i in hostiles.size():
		hostiles[i].global_position = player.global_position + fwd * (700.0 + 500.0 * i) + player.global_basis.x * (90.0 if i == 0 else -160.0)
	for i in 300:
		if hud.lock.is_locked(): break
		await _frames(2)
	# E12: manual (semi-auto off) + locked -> Y still shown; semi-auto + assist_locked -> hidden.
	check(hud.lock.is_locked() and not player.semi_auto(), "locked with semi-auto off")
	await _shot("e12_manual_locked_y_shown.png")
	player.input_adapter.automatic_fire_control = true
	for i in 300:
		if player.assist_locked: break
		await _frames(2)
	check(player.assist_locked, "semi-auto lock complete")
	await _frames(5)
	await _shot("e12_semi_locked_y_hidden.png")
	var wo = current_scene.weapon_overlay
	check(wo.y_hidden, "semi-auto + assist_locked -> Y hidden")
	# 12-08: holding RMB (fps_aim, manual aim) after the semi-auto lock shows the Y again.
	var focus_req = player.require_window_focus
	player.require_window_focus = false  # unfocused test window would clear the held RMB every physics frame
	player.input_adapter.fps_aim = true
	await _frames(3)
	check(player.command.fps_aim and not wo.y_hidden, "semi-auto + lock + fps_aim -> Y visible (semi %s, locked %s, fps_aim %s, hidden %s)" % [player.semi_auto(), player.assist_locked, player.command.fps_aim, wo.y_hidden])
	await _shot("e12_semi_locked_rmb_y_shown.png")
	player.input_adapter.fps_aim = false
	player.require_window_focus = focus_req
	await _frames(3)
	player.input_adapter.automatic_fire_control = false
	# E5: guard prompt is a top-right card, nothing drawn mid-screen.
	player.melee_guard.elapsed = 0.3
	player.melee_guard.result = ""
	await _frames(2)
	check(hud.notify.cards.any(func(c): return c.key == "guard" and c.duration > 0.0), "guard prompt pushed as a countdown card")
	await _shot("e5_guard_card.png")
	await _frames(150)
	# F5: long bus is world-fixed: pitch 15, roll 30, heading 40.
	_attitude(Basis(Vector3.UP, deg_to_rad(-40.0)) * Basis(Vector3.RIGHT, deg_to_rad(15.0)) * Basis(Vector3.FORWARD, deg_to_rad(30.0)))
	await _frames(30)
	await _shot("f5_bus_pitch15_roll30_hdg40.png")
	_attitude(Basis.IDENTITY)
	await _frames(30)
	await _shot("f5_bus_level.png")
	# F9: velocity marker hidden at 50 m/s, shown at 120 m/s (forced for the frame being drawn).
	var dir: Vector3 = (-player.global_basis.z + player.global_basis.x * 0.15).normalized()
	for v in [50.0, 90.0, 120.0]:
		await _frames(1)
		player.fm.velocity = dir * v
		await _shot("f9_fpm_%d.png" % int(v))
	# F4: console ENG VOL key steps the setting (restored afterwards; it is saved to disk).
	var before: float = settings.ext_engine_volume
	var cabin = hud._cockpit_3d.xi_cinema
	var console = cabin.touch_console
	console.set_enabled(true)
	await _frames(20)
	console.k_engvol.b.pressed.emit()
	await _frames(10)
	check(not is_equal_approx(settings.ext_engine_volume, before), "ENG VOL key changes ext_engine_volume (%.2f -> %.2f)" % [before, settings.ext_engine_volume])
	await RenderingServer.frame_post_draw
	console.window.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "f4_console_engvol.png"))
	settings.set_ext_engine_volume(before)
	console.set_enabled(false)
	await _frames(10)
	# F6: a real missile fired from a Gustav at the Xi.
	var shooter = hostiles[0]
	var from: Vector3 = player.global_position - player.global_basis.z * 900.0 + player.global_basis.x * 150.0 + Vector3.UP * 60.0
	var Missile = load("res://scripts/combat/missile.gd")
	Missile.spawn(player.projectile_container, from, (player.global_position - from).normalized(), player, shooter)
	var seen := false
	for i in 40:
		await _frames(1)
		if get_nodes_in_group("missiles").any(func(m): return m.get("target") == player):
			seen = true
			break
	check(seen, "real missile aimed at the Xi is in flight")
	await _frames(4)
	await _shot("f6_missile_marker_1p.png")
	# E6: third person -> 3D Y only (2D Y suppressed), final texture.
	settings.first_person = false
	await _frames(40)
	check(player.y_reticle_3d != null and player.y_reticle_3d.visible and player.y_reticle_3d.texture.resource_path.contains("reticle_y_3d"), "3P: 3D Y visible with the final texture")
	await _shot("e6_3p_y3d.png")
	# Aim staged beside the hull (set after physics, before the sprite update) to show partial occlusion.
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	for k in [0.2, 0.4]:
		for i in 3:
			await process_frame
			player.desired_aim_point = cam.global_position + (-cam.global_basis.z + cam.global_basis.x * k).normalized() * 900.0
		await _shot("e6_3p_y3d_offset_%02d.png" % int(k * 100))
		var yr: Sprite3D = player.y_reticle_3d
		print("E6 sprite visible=%s px=%s size_px=%.0f" % [yr.visible, cam.unproject_position(yr.global_position), yr.pixel_size * yr.texture.get_height() / (2.0 * cam.global_position.distance_to(yr.global_position) * tan(deg_to_rad(cam.fov) * 0.5)) * root.size.y])
	print("UI_E_SIM RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
