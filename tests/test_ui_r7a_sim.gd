extends SceneTree
## R7-A: missile exhaust plumes (micro / funnel / std): plume exists, trails behind the body, phase lengths,
## 150 m LOD; close side shots and first-person incoming shots. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r7a_sim.gd -- --simulation --enemies
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R7A ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var EX = load("res://assets/vfx/missile/missile_exhaust.gd")
	check(EX.phase(0.05, 0.08, 1.7, 1.4, 0.9) == Vector2.ZERO, "unlit while ejecting")
	check(EX.phase(0.08 + 0.06, 0.08, 1.7, 1.4, 0.9).x > 1.4 * 1.5, "ignition pop ~1.6x")
	check(is_equal_approx(EX.phase(1.0, 0.08, 1.7, 1.4, 0.9).x, 1.4), "boost length")
	check(is_equal_approx(EX.phase(5.0, 0.08, 1.7, 1.4, 0.9).x, 0.9), "cruise length")
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var hud = current_scene.hud
	var player = hud.player
	var settings = root.get_node("Settings")
	settings.first_person = false
	player.input_adapter.automatic_fire_control = false
	var hostile = root.get_node("Game").live_hostiles_of(player)[0]
	var Missile = load("res://scripts/combat/missile.gd")
	var base: Vector3 = player.global_position + Vector3.UP * 300.0
	for kind in ["micro", "funnel", "std"]:
		# Side close-up: missile flying +X, camera beside it.
		var m = Missile.funnel(player.projectile_container, base, Vector3.RIGHT, null, hostile, 1.0, Missile.Trail.HIGH, 0.08, 60.0, kind)
		await create_timer(0.6).timeout
		var ex: Node3D = m.find_child("Exhaust", true, false)
		var outer: MeshInstance3D = ex.get_child(0) if ex != null else null  # the plume quad
		check(ex != null and outer.visible, "%s: plume lit" % kind)
		if ex != null:
			var tail_dir: Vector3 = (outer.global_position - m.global_position).normalized()
			check(tail_dir.dot(m.global_basis.z) > 0.9, "%s: plume trails behind the body (dot %.2f)" % [kind, tail_dir.dot(m.global_basis.z)])
			check(outer.visibility_range_end == 150.0, "%s: 150 m LOD" % kind)
			if kind == "funnel":
				var near: Sprite3D = m.find_child("FunnelGlowNear", true, false)
				check(near != null and near.visibility_range_end == 150.0 and near.pixel_size * 256.0 > 2.0, "funnel: world-size head-on glow (~1.4 m blob) inside 150 m")
		paused = true
		var cam := Camera3D.new(); cam.fov = 40.0
		current_scene.add_child(cam)
		var len: float = {"micro": 1.0, "funnel": 2.0, "std": 1.6}[kind]
		cam.global_position = m.global_position + m.global_basis.z * len + Vector3(0, 0.6, 0) + m.global_basis.x * len * 2.6
		cam.look_at(m.global_position + m.global_basis.z * len, Vector3.UP)
		cam.make_current()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "r7a_3p_%s.png" % kind))
		cam.queue_free()
		paused = false
		m.queue_free()
		await _frames(2)
	# First person: each kind lit, frozen, then placed head-on 45 m ahead of the cockpit camera.
	settings.first_person = true
	await _frames(40)
	for kind in ["micro", "funnel", "std"]:
		var m = Missile.funnel(player.projectile_container, base, Vector3.RIGHT, null, hostile, 1.0, Missile.Trail.LOW, 0.08, 60.0, kind)
		await create_timer(0.5).timeout
		m.process_mode = Node.PROCESS_MODE_DISABLED
		for n in m.find_children("MissileTrail", "", true, false): n.visible = false  # smoke left behind by the teleport
		for r in get_nodes_in_group("budget_missile_ribbons"): r.visible = false
		for n in get_nodes_in_group("missiles"):
			if n != m: n.visible = false
		var cam3: Camera3D = root.get_viewport().get_camera_3d()
		var at: Vector3 = cam3.global_position - cam3.global_basis.z * 45.0 + cam3.global_basis.x * 6.0
		m.look_at_from_position(at, cam3.global_position + cam3.global_basis.x * 14.0, Vector3.UP)  # nose (-Z) at the camera, ~10 deg off axis
		await _frames(2)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "r7a_1p_%s.png" % kind))
		m.queue_free()
		await _frames(3)
	print("UI_R7A RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
