extends SceneTree
## 爆炸 v2 实战截图：testbed 带敌机，用真实的 destroy() 流程击毁一架敌机（A / B 随机，或 --blast 走导弹内圈），
## --outcome a|b 用随机种子强制结局（CRASH_FALL_CHANCE 0.4）。相机放在玩家位置看向敌机（真实距离、真实夜景光照），截到 work/art/explosion_v2/explosion_v2_game_<tag>_<t>.png。
##   godot --path . --script res://tests/test_ui_explosion_v2_game_sim.gd -- --simulation --enemies --no-capture [--tag x] [--blast]
func _frames(n: int) -> void:
	for i in n: await process_frame

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var tag := args[args.find("--tag") + 1] if args.has("--tag") else "kill"
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(120)
	var player = current_scene.hud.player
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
	var d: float = player.global_position.distance_to(enemy.global_position)
	cam.global_position = player.global_position
	cam.look_at(enemy.global_position, Vector3.UP)
	cam.fov = clampf(2.0 * rad_to_deg(atan(260.0 / maxf(d, 1.0))), 8.0, 70.0) # frame ~500 m around the kill
	cam.current = true
	current_scene.hud.visible = false
	print("UI_EXPL2G enemy=%s dist=%.0f m fov=%.1f" % [enemy.name, d, cam.fov])
	if args.has("--blast"): enemy.set_meta("kill_style", "blast")
	var want := args[args.find("--outcome") + 1] if args.has("--outcome") else ""
	if want != "":
		for i in 1000: # seed so destroy()'s randf() picks the wanted outcome
			seed(i)
			if (randf() < 0.4) == (want == "b"):
				seed(i)
				break
	enemy.destroy(player, "explosion v2 capture")
	var prev := 0.0
	for t: float in [0.1, 0.5, 1.0, 2.0, 4.0, 8.0, 11.0]:
		await create_timer(t - prev).timeout
		prev = t
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/art/explosion_v2/explosion_v2_game_%s_%03d.png" % [tag, int(t * 10)]))
	print("UI_EXPL2G RESULT passed=1 failed=0")
	quit(0)
