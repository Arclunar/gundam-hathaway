extends SceneTree
## Missile glow routing by `kind` and FX.launch_flash. Windowed. Run:
##   godot --path . --script res://tests/test_ui_missile_fx.gd
var FX
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_MSL_FX ", "PASS " if ok else "FAIL ", message)

func _carrier(kind_src: String) -> Node3D:
	var gd := GDScript.new()
	gd.source_code = "extends Node3D\nvar shooter = null\n" + kind_src
	gd.reload()
	var n := Node3D.new()
	n.set_script(gd)
	root.add_child(n)
	return n

func _initialize() -> void:
	FX = load("res://scripts/world/fx.gd")
	for c in [["var kind := \"micro\"\n", "xi_star"], ["var kind := \"funnel\"\n", "funnel_glow"], ["", "std_flame"]]:
		var g: Sprite3D = FX.missile_glow(_carrier(c[0]))
		check(g != null and g.texture.resource_path.contains(c[1]), "kind '%s' -> %s" % [c[0].strip_edges(), c[1]])
	# Flash on a dark stage, captured at its peak, then freed after 60 ms.
	await process_frame
	var stage := Node3D.new(); root.add_child(stage)
	var cam := Camera3D.new(); stage.add_child(cam); cam.position = Vector3(0, 0, 8); cam.current = true
	var f: Node3D = FX.launch_flash(stage, Vector3.ZERO)
	check(f != null and f.get_child_count() == 2, "flash has glint + light")
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://work/art/r42_port_flash.png"))
	for i in 20: await process_frame
	await create_timer(0.15).timeout
	check(not is_instance_valid(f), "flash freed after fade")
	print("UI_MSL_FX RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
