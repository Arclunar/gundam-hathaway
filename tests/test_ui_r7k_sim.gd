extends SceneTree
## R7-K: missile hit explosion (FX.missile_explosion). Layers, no ring/debris, particle bounds for 12 hits, far LOD,
## cleanup; captures work/art/r7k_game_<t>.png at the phases compared with the film. Windowed. Run:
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
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/art/r7k_game_%s.png" % tag))

func _initialize() -> void:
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
	var fire := e.find_children("*", "GPUParticles3D", true, false)
	check(fire.size() == 1 and fire[0].draw_passes == 2 and fire[0].amount <= 8, "fireball: 1 emitter, puff+veins, %d puffs" % fire[0].amount)
	var prev := 0.0
	for ph in [0.07, 0.3, 0.8, 1.6]: # game time (timers follow Engine.time_scale like the tweens)
		await create_timer(ph - prev).timeout
		prev = ph
		await _shot("%03d" % int(ph * 100))
	await create_timer(2.4).timeout # root lives fire_life (3.2 s std) + 0.5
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

	# far (> max(150 m, 50 R); R = 60 for funnel): fewer puffs, no veins; the light stays
	var f: Node3D = fx.missile_explosion(world, cam.global_position + fwd * 3500.0, "funnel")
	var fp := f.find_children("*", "GPUParticles3D", true, false)
	check(fp.size() == 1 and fp[0].amount == 3 and fp[0].draw_passes == 1, "far: 3 puffs, no veins")
	check(f.find_children("*", "OmniLight3D", true, false).size() == 1, "far: still one light (12-09: explosions light nearby units)")
	print("UI_R7K RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
