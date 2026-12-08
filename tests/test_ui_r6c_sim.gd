extends SceneTree
## R6-C: micro-missile salvo trails (thin, nothing dense in the first ~15 m) front/side at 0.5 s, and the
## MISSILE REFUSED card owned by the HUD. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r6c_sim.gd -- --simulation --enemies [--tag before]
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0
var tag := ""

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R6C ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _view(name: String, center: Vector3, side: Vector3, up: Vector3, dist: float) -> void:
	paused = true
	var layers := current_scene.find_children("*", "CanvasLayer", true, false)
	for l in layers: l.visible = false
	var prev := root.get_viewport().get_camera_3d()
	var cam := Camera3D.new()
	cam.fov = 50.0
	current_scene.add_child(cam)
	cam.global_position = center + side.normalized() * dist
	cam.look_at(center, up)
	cam.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + tag + name))
	if prev: prev.make_current()
	cam.queue_free()
	for l in layers: l.visible = true
	paused = false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--tag" in args: tag = args[args.find("--tag") + 1] + "_"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var hud = current_scene.hud
	var player = hud.player
	root.get_node("Settings").first_person = false
	player.input_adapter.automatic_fire_control = false
	await _frames(30)
	player._start_salvo()
	await create_timer(0.5).timeout
	var mine: Array = get_nodes_in_group("missiles").filter(func(m): return m.shooter == player)
	check(not mine.is_empty() and mine.all(func(m): return m.kind == "micro"), "salvo missiles are micro (%d)" % mine.size())
	var dense := 0
	for m in mine:
		var t: GPUParticles3D = m.get_node_or_null("MissileTrail")
		if t != null and t.process_material.scale_max > 2.0: dense += 1
	check(dense == 0, "no dense trail balls on micro missiles (%d dense)" % dense)
	var h: float = player.profile.target_height
	await _view("r6c_salvo_front.png", player.global_position, -player.global_basis.z, player.global_basis.y, h * 1.8)
	await _view("r6c_salvo_side.png", player.global_position, player.global_basis.x, player.global_basis.y, h * 1.8)
	await create_timer(0.6).timeout
	await _view("r6c_salvo_late_side.png", player.global_position, player.global_basis.x, player.global_basis.y, h * 2.5)
	check(player.missile_refused.is_connected(hud._on_missile_refused), "HUD owns the missile_refused hook")
	player.missile_refused.emit(1.1)
	await _frames(20)
	check(hud.notify.cards.any(func(c): return c.key == "msl_cd" and c.title == "MISSILE: REFUSED — SALVO COOLDOWN"), "MISSILE REFUSED card shown")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + tag + "r6c_missile_refused.png"))
	print("UI_R6C RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
