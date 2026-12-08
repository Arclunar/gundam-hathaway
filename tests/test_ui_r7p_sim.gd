extends SceneTree
## R7-P: Xi cruise form shape. Forces cruise (cruise_override = 1), hovers in place, captures front / back / side / top
## orthographic views of the player to work/art/r7p_game_<tag>_<view>.png. Windowed. Run:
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
	player.cruise_override = 1.0
	await create_timer(1.5).timeout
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
	var f := FileAccess.open("res://work/art/r7p_game_%s_pose.json" % tag, FileAccess.WRITE)
	f.store_string(JSON.stringify(dump))
	f.close()
	var anim: AnimationPlayer = player.find_children("*", "AnimationPlayer", true, false)[0] if not player.find_children("*", "AnimationPlayer", true, false).is_empty() else null
	if anim: print("UI_R7P anim current=", anim.current_animation, " list=", anim.get_animation_list())
	for v in [["front", -b.z, b.y], ["back", b.z, b.y], ["side", b.x, b.y], ["top", b.y, -b.z]]:
		cam.global_position = c + v[1] * 60.0
		cam.look_at(c, v[2])
		await _frames(3)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/art/r7p_game_%s_%s.png" % [tag, v[0]]))
	print("UI_R7P RESULT passed=1 failed=0")
	quit(0)
