extends SceneTree
## 爆炸 v2（用户 2026-12-09，参考 assets/arts/visual/爆炸/）：导弹爆炸、机体空中炸毁（小爆 → 大爆）、起火坠落的小火。
## 检查节点创建/释放，按时间点截图到 work/vfx/EXP01/EXP01_ingame_<case>_<t>.png。Windowed. Run:
##   godot --path . --script res://tests/test_ui_explosion_v2_sim.gd -- --simulation --no-capture
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_EXPL2 ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/vfx/EXP01/EXP01_ingame_%s.png" % tag))

func _phases(case: String, times: Array) -> void:
	var prev := 0.0
	for t: float in times:
		await create_timer(t - prev).timeout
		prev = t
		await _shot("%s_%03d" % [case, int(t * 10)])

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("res://work/vfx/EXP01")
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var fx = load("res://scripts/world/fx.gd") # runtime load: FX uses autoloads
	var world: Node3D = current_scene
	if current_scene.get("hud") != null: current_scene.hud.visible = false
	var cam := root.get_viewport().get_camera_3d()
	var fwd := -cam.global_basis.z
	var T := [0.1, 0.4, 0.8, 1.5, 3.0, 6.0, 12.0, 20.0]

	# 1 导弹爆炸（std，250 m）
	var e: Node3D = fx.missile_explosion(world, cam.global_position + fwd * 250.0, "std")
	check(is_instance_valid(e), "missile explosion created")
	await _phases("missile", T)
	check(is_instance_valid(e) and e.get("light") == null, "smoke remains without flash light")
	await create_timer(4.5).timeout
	check(not is_instance_valid(e), "missile explosion and smoke freed")

	# 2 空中炸毁：假机体（Node3D）在 450 m，小爆 ×3 → 0.75 s 大爆
	var unit := Node3D.new()
	world.add_child(unit)
	unit.global_position = cam.global_position + fwd * 450.0
	var delay: float = fx.wreck_airburst(world, unit, 14.0)
	check(is_equal_approx(delay, fx.WRECK_BIG_DELAY), "airburst returns big-blast delay %.2f" % delay)
	await create_timer(0.05).timeout
	check(world.find_children("HitBurst*", "", true, false).size() >= 1, "first small burst fires at once")
	await _phases("airburst", [0.2, 0.5, 0.9, 1.5, 3.0, 6.0, 9.0, 18.0, 26.0])
	unit.queue_free()
	await create_timer(7.5).timeout

	# 3 起火坠落：小火挂在下落的假机体上，2.5 s 后停
	var faller := Node3D.new()
	world.add_child(faller)
	faller.global_position = cam.global_position + fwd * 260.0 + Vector3.UP * 40.0
	fx.hit_burst(world, faller.global_position, 1.0)
	var fire: Node3D = fx.wreck_fire(faller, 14.0)
	check(fire.find_children("*", "GPUParticles3D", true, false).size() >= 2, "wreck fire: smoke + flames")
	var tw := faller.create_tween()
	tw.tween_property(faller, "global_position", faller.global_position + Vector3(30, -120, 0), 2.5)
	await _phases("fall", [0.3, 1.0, 2.0])
	fx.stop_emitting(fire)
	check(fire.find_children("*", "GPUParticles3D", true, false).all(func(p): return not p.emitting), "stop_emitting stops all")
	faller.queue_free()
	print("UI_EXPL2 RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
