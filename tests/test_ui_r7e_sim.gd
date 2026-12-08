extends SceneTree
## R7-E3: hidden knee missile ports (no visible decal; user 2026-12-08). KneePort_L/R stay covered (weight 0) in the
## idle pose, open fully in the salvo fold and face the knee tip. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r7e_sim.gd -- --simulation --enemies
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R7E ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _initialize() -> void:
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var player = current_scene.hud.player
	player.input_adapter.automatic_fire_control = false
	var skel: Skeleton3D = player._model_skel
	for side in ["L", "R"]:
		var kp = skel.get_node_or_null("KneePort_" + side)
		check(kp != null and kp.find_children("*", "Decal", true, false).is_empty(), "knee port %s exists, no decal" % side)
		if kp != null: check(kp.weight < 0.05, "idle: knee port %s covered (open %.2f)" % [side, kp.weight])
	player._start_salvo()
	await create_timer(0.62).timeout # full leg weight (0.22 - 0.90 s)
	var gb: Basis = player.global_basis
	for side in ["L", "R"]:
		var kp = skel.get_node_or_null("KneePort_" + side)
		if kp == null: continue
		var y: Vector3 = kp.global_basis.y.normalized()
		check(kp.weight > 0.9, "salvo: knee port %s open (%.2f)" % [side, kp.weight])
		check(y.dot(-gb.z) > 0.3, "salvo: knee port %s faces the knee tip (fwd %.2f, up %.2f)" % [side, y.dot(-gb.z), y.dot(gb.y)])
	print("UI_R7E RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
