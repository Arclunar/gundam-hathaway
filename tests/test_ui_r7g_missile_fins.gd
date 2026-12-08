extends SceneTree
## R7-G: big cross tail fins on xi_micro_missile / std_missile (+ LOD1). Checks length, fin span, exhaust_anchor,
## then captures head-on and side close-ups. Windowed. Run:
##   godot --path . --script res://tests/test_ui_r7g_missile_fins.gd
const DIR := "res://assets/models/missiles/"
# name: [length m, anchor z, min tip-to-tip span as a fraction of length]
const SPEC := {"xi_micro_missile": [1.0, 0.5, 0.45], "std_missile": [1.6, 0.8, 0.45]}
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_R7G ", "PASS " if ok else "FAIL ", message)

func _aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for m in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (m as MeshInstance3D).global_transform * (m as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box

func _initialize() -> void:
	await process_frame  # nodes are not in the tree during _initialize
	var stage := Node3D.new(); root.add_child(stage)
	var sun := DirectionalLight3D.new(); stage.add_child(sun); sun.rotation_degrees = Vector3(-40, 30, 0)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.55, 0.42, 0.36)
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	stage.add_child(env)
	var cam := Camera3D.new(); stage.add_child(cam); cam.current = true; cam.fov = 30
	for name in SPEC:
		var s: Array = SPEC[name]
		for lod in ["", "_lod1"]:
			var m: Node3D = (load(DIR + name + lod + ".glb") as PackedScene).instantiate()
			stage.add_child(m)
			var box := _aabb(m)
			var an := m.find_child("exhaust_anchor", true, false) as Node3D
			check(absf(box.size.z - s[0]) < 0.02, "%s%s length %.3f m (want %.2f)" % [name, lod, box.size.z, s[0]])
			check(minf(box.size.x, box.size.y) >= s[0] * s[2], "%s%s fin span %.3f x %.3f m (>= %.2f)" % [name, lod, box.size.x, box.size.y, s[0] * s[2]])
			check(an != null and an.global_position.distance_to(Vector3(0, 0, s[1])) < 0.01, "%s%s exhaust_anchor at z=%.2f" % [name, lod, s[1]])
			if lod == "":
				for v in [["rear", Vector3(0, 0, s[0] * 2.2)], ["side", Vector3(s[0] * 2.2, 0, 0)]]:
					cam.position = v[1]; cam.look_at(Vector3.ZERO)
					for i in 3: await process_frame
					await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/art/r7g_%s_%s.png" % [name, v[0]]))
			m.queue_free()
			await process_frame
	print("UI_R7G RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
