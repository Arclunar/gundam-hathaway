extends SceneTree
## R6-A: Xi weapon bar ("导弹 84" on F + "浮游导弹 10" on H, test data via meta until the logic fields exist),
## saber REFUSED card owned by the HUD, and the smaller launch flash/puff. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r6a_sim.gd -- --simulation --enemies
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R6A ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name))

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var hud = current_scene.hud
	var player = hud.player
	var settings = root.get_node("Settings")
	var FX = load("res://scripts/world/fx.gd")
	if not "missiles_left" in player: player.set_meta("missiles_left", 84)
	if not "skirt_funnels_left" in player: player.set_meta("skirt_funnels_left", 10)
	settings.first_person = false
	await _frames(40)
	await _shot("r6a_3p_weapons.png")
	var skirt_was = player.get("skirt_funnels_left") if "skirt_funnels_left" in player else 10
	if "skirt_funnels_left" in player: player.skirt_funnels_left = 0
	else: player.set_meta("skirt_funnels_left", 0)
	await _frames(3)
	await _shot("r6a_3p_weapons_skirt_empty.png")
	if "skirt_funnels_left" in player: player.skirt_funnels_left = skirt_was
	else: player.set_meta("skirt_funnels_left", 10)
	check(player.saber_refused.is_connected(hud._on_saber_refused), "HUD owns the saber_refused hook")
	player.saber_refused.emit(0.6)
	await _frames(20)
	check(hud.notify.cards.any(func(c): return c.key == "saber_cd" and c.title == "SABER: REFUSED — COOLDOWN"), "REFUSED card shown")
	await _shot("r6a_saber_refused.png")
	# Launch flash at the left knee, close third person.
	var knee: Vector3 = player.global_position + player.global_basis * Vector3(-1.5, -4.0, -2.0)
	FX.launch_flash(player.projectile_container, knee)
	await _frames(2)
	await _shot("r6a_knee_flash.png")
	await _frames(20)
	await _shot("r6a_knee_flash_late.png")
	settings.first_person = true
	await _frames(40)
	await _shot("r6a_1p_weapons.png")
	print("UI_R6A RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
