extends SceneTree
## R4: third-person target markers (normal / selected / locked / incoming missile) and missile body look
## (own 4-missile salvo, enemy incoming). Windowed. Run:
##   godot --path . --script res://tests/test_ui_r4_sim.gd -- --simulation --enemies [--tag before]
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0
var tag := ""

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R4_SIM ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + tag + name))

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--tag" in args: tag = args[args.find("--tag") + 1] + "_"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var hud = current_scene.hud
	var player = hud.player
	var settings = root.get_node("Settings")
	settings.first_person = false
	player.input_adapter.automatic_fire_control = false
	await _frames(40)
	var hostiles: Array = root.get_node("Game").live_hostiles_of(player)
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var stage := func():
		var f: Vector3 = -cam.global_basis.z
		var r: Vector3 = cam.global_basis.x
		for i in hostiles.size():
			hostiles[i].global_position = cam.global_position + f * (1200.0 + 600.0 * i) + r * (520.0 if i == 0 else -700.0) + Vector3.UP * 120.0
	stage.call()
	await _frames(2)
	print("UI_R4_SIM normal shot: locked=%s" % hud.lock.is_locked())
	await _shot("r4_3p_normal.png")
	for i in 200:
		if hud.lock.target != null: break
		await _frames(1)
	stage.call()
	await _frames(1)
	if not hud.lock.is_locked(): await _shot("r4_3p_selected.png")
	for i in 300:
		if hud.lock.is_locked(): break
		await _frames(2)
	stage.call()
	await _frames(3)
	check(hud.lock.is_locked(), "3P lock achieved")
	await _shot("r4_3p_locked.png")
	# Own salvo: 4 missiles at the lock target, third person.
	if player.has_method("_start_salvo"): player._start_salvo()  # R6: F = 12-round salvo at the lock
	else: player._launch_missiles(4, hud.lock.target)
	await _frames(25)
	check(player.missiles_launched >= 1, "own missiles launched (%d)" % player.missiles_launched)
	await _shot("r4_3p_own_salvo.png")
	await _frames(40)
	await _shot("r4_3p_own_salvo_late.png")
	# Enemy missile at the Xi, seen from third person.
	var from: Vector3 = cam.global_position - cam.global_basis.z * 700.0 + cam.global_basis.x * 140.0 + Vector3.UP * 50.0
	load("res://scripts/combat/missile.gd").spawn(player.projectile_container, from, (player.global_position - from).normalized(), player, hostiles[0])
	await _frames(8)
	check(get_nodes_in_group("missiles").any(func(m): return m.get("target") == player), "enemy missile in flight")
	await _shot("r4_3p_incoming.png")
	await _frames(6)
	await _shot("r4_3p_incoming_close.png")
	settings.first_person = true
	from = player.global_position - player.global_basis.z * 600.0 + player.global_basis.x * 90.0 + Vector3.UP * 30.0
	load("res://scripts/combat/missile.gd").spawn(player.projectile_container, from, (player.global_position - from).normalized(), player, hostiles[0])
	await _frames(10)
	await _shot("r4_1p_incoming.png")
	print("UI_R4_SIM RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
