extends SceneTree
## R7-K: missile hit explosion (FX.missile_explosion). EXP01 atlas, shock refraction and debris, particle bounds for 12 hits, far LOD,
## cleanup; captures work/vfx/EXP01/EXP01_r7k_game_<t>.png at the phases compared with the film. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r7k_sim.gd -- --simulation --enemies
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R7K ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _particles(n: Node) -> int:
	var s := 0
	for p in n.find_children("*", "GPUParticles3D", true, false): s += (p as GPUParticles3D).amount
	return s

func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/vfx/EXP01/EXP01_r7k_game_%s.png" % tag))

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("res://work/vfx/EXP01")
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var fx = load("res://scripts/world/fx.gd") # runtime load: FX uses autoloads, which a --script main cannot see at compile time
	var world: Node3D = current_scene
	var cam := root.get_viewport().get_camera_3d()
	print("UI_R7K time_scale=%.2f fps=%d" % [Engine.time_scale, Engine.get_frames_per_second()])
	var fwd := -cam.global_basis.z

	# phases (std, 70 m ahead)
	var at := cam.global_position + fwd * 70.0
	var e: Node3D = fx.missile_explosion(world, at, "std")
	check(e.name == "MissileExplosion" and is_instance_valid(e), "explosion node created")
	check(e.find_children("*", "MeshInstance3D", true, false).all(func(m): return not (m.mesh is TorusMesh)), "no shock ring")
	check(e.find_children("*", "OmniLight3D", true, false).size() == 1, "near: one flash light")
	check(e.get("lobes").size() == 2 and e.get("wave") != null, "near: thermal atlas, secondary lobe and refraction")
	check(_particles(e) == 8, "near: bounded GPU debris")
	var prev := 0.0
	for ph in [0.07, 0.3, 0.8, 1.6]: # game time (timers follow Engine.time_scale like the tweens)
		await create_timer(ph - prev).timeout
		prev = ph
		await _shot("%03d" % int(ph * 100))
	check(e.get("light") == null and e.get("wave") == null, "smoke phase releases light and wave")
	await create_timer(10.4).timeout
	check(is_instance_valid(e) and e.get("smoke_only") and _particles(e)==0, "12 s: smoke only, debris released")
	await create_timer(12.5).timeout
	check(not is_instance_valid(e), "explosion freed after its lifetime")

	# 12 near-simultaneous hits
	var roots := []
	for i in 12:
		roots.append(fx.missile_explosion(world, at + Vector3(i * 6.0 - 33.0, 0, 0), ["micro", "std", "funnel"][i % 3]))
	await process_frame
	var live := roots.filter(func(n): return is_instance_valid(n) and not n.is_queued_for_deletion())
	var total := 0
	for n in live: total += _particles(n)
	check(live.size() >= 6, "12 hits: %d admitted by the per-frame budget" % live.size())
	check(total <= 12 * 8, "12 hits: fireball particles %d (<= 96)" % total)
	await _shot("x12")
	await create_timer(3.5).timeout

	# far (> 50 R; R = 60 for funnel): single card with local light
	var f: Node3D = fx.missile_explosion(world, cam.global_position + fwd * 3500.0, "funnel")
	check(f.get("lobes").size() == 1 and _particles(f) == 0 and f.get("wave") == null, "far: one card, no debris or refraction")
	check(f.find_children("*", "OmniLight3D", true, false).size() == 1, "far: still one light (12-09: explosions light nearby units)")
	print("UI_R7K RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
