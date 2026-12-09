extends SceneTree
## R7-P: Xi cruise form shape. Enters cruise (input_adapter.cruise, waits for cruise_morph), hovers in place, captures
## front / back / side / top orthographic views and a chase view to work/art/r7p/r7p_cruise_ingame_<view>_<tag>.png. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r7p_sim.gd -- --simulation --enemies [--tag before]
func _frames(n: int) -> void:
	for i in n: await process_frame

func _initialize() -> void:
	var tag := "now"
	var args := OS.get_cmdline_user_args()
	if args.has("--tag"): tag = args[args.find("--tag") + 1]
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var player = current_scene.hud.player
	player.input_adapter.automatic_fire_control = false
	player.input_adapter.cruise = true # cruise_override is overwritten from command.cruise every frame
	for i in 600:
		if player.cruise_morph >= 0.999: break
		await process_frame
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 34.0
	current_scene.add_child(cam)
	cam.current = true
	current_scene.hud.visible = false
	var b: Basis = player.global_basis
	var c: Vector3 = player.global_position + b.y * 1.0
	print("UI_R7P cruise_morph=%.2f" % player.cruise_morph)
	var skel: Skeleton3D = player._model_skel
	var dump := {}
	for i in skel.get_bone_count():
		var n := skel.get_bone_name(i)
		if n.begins_with("Movie_") or n.begins_with("Shoulder") or n.begins_with("Wing") or n.begins_with("Binder") or n.begins_with("RearHang"):
			var q := skel.get_bone_pose_rotation(i)
			var p := skel.get_bone_pose_position(i)
			dump[n] = [q.x, q.y, q.z, q.w, p.x, p.y, p.z]
	var f := FileAccess.open("res://work/art/r7p/r7p_cruise_ingame_pose_%s.json" % tag, FileAccess.WRITE)
	f.store_string(JSON.stringify(dump))
	f.close()
	var anim: AnimationPlayer = player.find_children("*", "AnimationPlayer", true, false)[0] if not player.find_children("*", "AnimationPlayer", true, false).is_empty() else null
	if anim: print("UI_R7P anim current=", anim.current_animation, " list=", anim.get_animation_list())
	for v in [["front", -b.z, b.y], ["back", b.z, b.y], ["side", b.x, b.y], ["top", b.y, -b.z], ["chase", (b.z * 0.8 + b.y * 0.6).normalized(), b.y]]:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE if v[0] == "chase" else Camera3D.PROJECTION_ORTHOGONAL
		cam.global_position = c + v[1] * (22.0 if v[0] == "chase" else 60.0)
		cam.look_at(c, v[2])
		await _frames(3)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/art/r7p/r7p_cruise_ingame_%s_%s.png" % [v[0], tag]))
	var ok: bool = player.cruise_morph >= 0.999
	print("UI_R7P RESULT passed=%d failed=%d" % [int(ok), int(not ok)])
	quit(0 if ok else 1)
