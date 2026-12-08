extends SceneTree
## R7-F: Xi beams are green (rifle / charge / muzzle / impact / ring) and the Xi saber keeps a green core.
## Windowed. Run:  godot --path . --script res://tests/test_ui_r7f_sim.gd -- --simulation --enemies
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R7F ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(OUT + name))
	return img

## Bright, green-dominant pixels (the beam's colour band); sky/HUD/pink effects don't count.
func _green_px(img: Image) -> int:
	var n := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c := img.get_pixel(x, y)
			if c.v > 0.6 and c.g > c.r * 1.25 and c.g > c.b * 1.25: n += 1
	return n

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var FX = load("res://scripts/world/fx.gd")
	var Beam = load("res://scripts/simulation/xi_beam.gd")
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var player = current_scene.hud.player
	var settings = root.get_node("Settings")
	player.input_adapter.automatic_fire_control = false
	var xi_green: Color = player.profile.saber_beam_color
	for h in root.get_node("Game").live_hostiles_of(player): h.global_position += Vector3(0, 3000, 8000)  # clear the line of fire
	settings.first_person = true
	await _frames(40)
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var shots := {"1p_beam": 1.0, "1p_beam_charged": 2.5}
	for tag in shots:
		var from: Vector3 = cam.global_position - cam.global_basis.z * 30.0 + cam.global_basis.x * 6.0 - cam.global_basis.y * 4.0
		var end: Vector3 = cam.global_position - cam.global_basis.z * 700.0 + cam.global_basis.x * 120.0 + cam.global_basis.y * 60.0
		var fx = Beam.spawn(player.projectile_container, player, from, (end - from).normalized(), end, true, shots[tag])
		await _frames(2)
		paused = true
		var img := await _shot("r7f_%s.png" % tag)
		paused = false
		var g := _green_px(img)
		check(g > 300, "%s: green beam pixels %d" % [tag, g])
		await _frames(40)
	# Saber: old recipe vs Xi recipe side by side in front of the cockpit camera.
	var holder := Node3D.new(); current_scene.add_child(holder)
	var old_b: Node3D = FX.beam_blade_pair(15.0, 9.0, xi_green)
	var new_b: Node3D = FX.beam_blade_pair(15.0, 9.0, xi_green, FX.SABER_XI_CORE_WHITE, FX.SABER_XI_ENERGY)
	for pair in [[old_b, -7.0], [new_b, 7.0]]:
		holder.add_child(pair[0])
		pair[0].global_transform = Transform3D(Basis(cam.global_basis.y, deg_to_rad(90)) * cam.global_basis, cam.global_position - cam.global_basis.z * 45.0 + cam.global_basis.y * pair[1])
	await _frames(3)
	var simg := await _shot("r7f_1p_saber_old_vs_xi.png")
	holder.queue_free()
	# Third person: a beam fired past the camera.
	settings.first_person = false
	await _frames(40)
	cam = root.get_viewport().get_camera_3d()
	var f3: Vector3 = player.global_position + player.global_basis.x * 6.0
	var e3: Vector3 = f3 - player.global_basis.z * 350.0 + player.global_basis.x * 500.0 + Vector3.UP * 40.0  # across the view
	Beam.spawn(player.projectile_container, player, f3, (e3 - f3).normalized(), e3, true, 1.0)
	await _frames(2)
	paused = true
	var img3 := await _shot("r7f_3p_beam.png")
	paused = false
	var g3 := _green_px(img3)
	check(g3 > 150, "3P: green beam pixels %d" % g3)
	check(FX.SABER_XI_CORE_WHITE < 0.72 and FX.SABER_XI_ENERGY < 1.0, "Xi saber recipe is less washed out than the shared default")
	print("UI_R7F RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
