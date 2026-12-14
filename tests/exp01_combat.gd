extends SceneTree
## Run with --simulation --enemies --no-capture. Independent side camera avoids player exhaust.
func _frames(n: int) -> void:
	for i in n: await process_frame

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute("res://work/vfx/EXP01")
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(120)
	var player = current_scene.hud.player
	for layer in current_scene.find_children("*","CanvasLayer",true,false): layer.hide()
	var game = root.get_node("Game")
	var enemy = null
	for u in game.units:
		if is_instance_valid(u) and u != player and u.alive: enemy = u; break
	if enemy == null:
		print("UI_EXPL2G RESULT passed=0 failed=1 (no enemy)")
		quit(1)
		return
	var cam := Camera3D.new()
	cam.far = 20000.0
	current_scene.add_child(cam)
	var d := 520.0
	cam.global_position = enemy.global_position + Vector3.RIGHT*d
	cam.look_at(enemy.global_position, Vector3.UP)
	cam.fov = clampf(2.0 * rad_to_deg(atan(260.0 / maxf(d, 1.0))), 8.0, 70.0) # frame ~500 m around the kill
	cam.current = true
	current_scene.hud.visible = false
	print("UI_EXPL2G enemy=%s dist=%.0f m fov=%.1f" % [enemy.name, d, cam.fov])
	if args.has("--blast"): enemy.set_meta("kill_style", "blast")
	var want := "a"
	if want != "":
		for i in 1000: # seed so destroy()'s randf() picks the wanted outcome
			seed(i)
			if (randf() < 0.4) == (want == "b"):
				seed(i)
				break
	enemy.destroy(player, "explosion v2 capture")
	var seen := false
	var start := Time.get_ticks_msec()
	for i in 240:
		await process_frame
		var holder := current_scene.find_child("WreckFx",true,false)
		if not holder: continue
		var burst := holder.get_node_or_null("MissileExplosion")
		if not burst: continue
		if not seen:
			cam.look_at(burst.global_position,Vector3.UP)
			print("EXP01 main detailed=",burst.detailed," lobes=",burst.lobes.size()," distance=",cam.global_position.distance_to(burst.global_position))
			seen = true
		if seen and burst.age > 0.22:
			for tag in ["peak","roll","smoke"]:
				await RenderingServer.frame_post_draw
				var error := root.get_texture().get_image().save_png("res://work/vfx/EXP01/EXP01_side_"+tag+".png")
				if error != OK:
					quit(1)
					return
				await create_timer(0.26 if tag == "peak" else 0.55).timeout
			print("EXP01 verified wreck in ",Time.get_ticks_msec()-start," ms")
			quit(0)
			return
	print("EXP01 no wreck burst")
	quit(1)
