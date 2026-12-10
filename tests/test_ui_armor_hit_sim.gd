extends SceneTree
## 装甲命中（用户 12-09：古斯塔夫打中柯西的粉红多边形 → 表面小爆炸，不穿模、烟朝外、亮光照亮机体）。
## 在一架古斯塔夫的装甲表面放 FX.armor_hit，相机 60 m 外，截到 work/art/explosion_v2/armor_hit/armor_hit_ingame_<t>.png，
## 并比较命中前后机体所在区域的亮度。Windowed. Run:
##   godot --path . --script res://tests/test_ui_armor_hit_sim.gd -- --simulation --enemies --no-capture
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_ARMOR ", "PASS " if ok else "FAIL ", message)

func _grab(tag: String) -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://work/art/explosion_v2/armor_hit/armor_hit_ingame_%s.png" % tag))
	return img

func _luma(img: Image) -> float: # mean brightness of the centre (the hull)
	var s := 0.0
	var w := img.get_width()
	var h := img.get_height()
	for y in range(h * 2 / 5, h * 3 / 5, 4):
		for x in range(w * 2 / 5, w * 3 / 5, 4):
			s += img.get_pixel(x, y).get_luminance()
	return s

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://work/art/explosion_v2/armor_hit"))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	for i in 120: await process_frame
	var fx = load("res://scripts/world/fx.gd")
	var enemy = null
	for u in root.get_node("Game").units:
		if is_instance_valid(u) and u.name.begins_with("Gustav"): enemy = u; break
	check(enemy != null, "found a Gustav")
	if enemy == null:
		quit(1)
		return
	enemy.set_physics_process(false) # hold still for the shots
	if enemy.has_method("set_process"): enemy.set_process(false)
	var cam := Camera3D.new()
	current_scene.add_child(cam)
	var c: Vector3 = enemy.global_position
	var to_cam: Vector3 = (Vector3(1, 0.35, 0.6)).normalized()
	cam.global_position = c + to_cam * 60.0
	cam.look_at(c, Vector3.UP)
	cam.fov = 35.0
	cam.current = true
	current_scene.hud.visible = false
	var before := _luma(await _grab("before"))
	var n: Vector3 = (to_cam + Vector3(0.3, 0.2, -0.2)).normalized() # glancing, still facing out
	var hit: Node3D = fx.armor_hit(current_scene.get_node("Projectiles") if current_scene.has_node("Projectiles") else current_scene, c + n * enemy.hull_radius(), n)
	check(hit.find_children("*", "GPUParticles3D", true, false).size() == 3, "fire + sparks + smoke emitters")
	check(hit.find_children("*", "OmniLight3D", true, false).size() == 1, "one flash light")
	await process_frame
	var lit := _luma(await _grab("005"))
	check(lit > before * 1.15, "flash lights the hull (centre brightness %.0f -> %.0f)" % [before, lit])
	var prev := 0.05
	for t: float in [0.15, 0.4, 1.0, 2.0]:
		await create_timer(t - prev).timeout
		prev = t
		await _grab("%03d" % int(t * 100))
	await create_timer(1.8).timeout
	check(not is_instance_valid(hit), "freed after its lifetime")
	print("UI_ARMOR RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
