extends SceneTree
## V2-12: Simulation target markers / lock frame / Y + muzzle reticle / missile triangle.
## Windowed (needs a renderer). Run:
##   godot --path . --script res://tests/test_ui_aim_sim.gd -- --simulation --enemies
var aim: GDScript
const OUT := "res://work/xi_testbed/"
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_AIM_SIM ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + name))

## Offscreen sheet: every marker state at 4K scale on a dark sky tone, for film review.
func _sheet() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var bg := ColorRect.new()
	bg.color = Color("#1B2238")
	bg.size = Vector2(1920, 1080)
	vp.add_child(bg)
	var c := Control.new()
	c.size = Vector2(1920, 1080)
	vp.add_child(c)
	c.draw.connect(func():
		var f := 1080.0 / 2160.0
		var i := 0
		for n in ["far", "hover", "selected", "locked", "msl", "msl_tracked", "muzzle", "muzzle_limit"]:
			aim.put(c, n, Vector2(160 + (i % 4) * 300, 160 + (i / 4) * 260), f, 2.0)
			i += 1
		aim.put(c, "y", Vector2(400, 820), f, aim.Y_SCALE)
		aim.put(c, "y_on", Vector2(800, 820), f, aim.Y_SCALE)
		aim.put(c, "frame_search", Vector2(1300, 600), f, 400.0 / 920.0)
		aim.put(c, "frame_locked", Vector2(1650, 600), f, 400.0 / 920.0)
		aim.put(c, "tag", Vector2(1450, 900), f, 0.6)
		aim.put(c, "spread", Vector2(1450, 250), f, 1.0))
	c.queue_redraw()
	await _frames(4)
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT + "v212_sheet.png"))
	vp.queue_free()

func _check_label_layout() -> void:
	var layout = aim.LabelLayout.new()
	var screen := Vector2(1280,720)
	var inside := Rect2(Vector2.ZERO,screen)
	var extent := Vector2(174,22)
	for anchor: Vector2 in [screen*0.5,Vector2(8,8),screen-Vector2(8,8)]:
		var previous := []
		for frame in 2:
			layout.begin()
			var blocked := Rect2(anchor-Vector2(20,20),Vector2(40,40))
			layout.avoid.append(blocked)
			var valid := true
			for i in 12:
				var label: Rect2 = layout.reserve(i,anchor,anchor+Vector2(30,16),extent,screen)
				valid = valid and label.has_area() and inside.encloses(label) and not blocked.intersects(label)
				for j in i:
					valid = valid and not label.intersects(layout.boxes[j])
			check(valid, "cluster labels clear each other and the marker at %s" % anchor)
			if frame == 1: check(previous == layout.boxes, "stationary labels keep slots at %s" % anchor)
			previous = layout.boxes.duplicate()
	layout.begin()
	var preferred := Vector2(550,310)
	var restored: Rect2 = layout.reserve(11,Vector2(520,294),preferred,extent,screen)
	check(restored.has_point(preferred) and restored.end.x >= preferred.x+extent.x, "dispersed contact returns to its preferred position")

func _initialize() -> void:
	# Interceptor depends on the Game autoload.
	await process_frame
	aim = load("res://scripts/ui/xi_aim_markers.gd")
	_check_label_layout()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var missing := []
	for n in aim.ART:
		if aim.tex(n) == null: missing.append(n)
	check(missing.is_empty(), "all V2-12 textures load %s" % str(missing))
	check(aim.dist_text(48.4) == "48 m" and aim.dist_text(1665.0) == "1.7 km", "distance < 1 km in metres")
	await _sheet()
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var hud = current_scene.hud
	var player = hud.player
	root.get_node("Settings").first_person = true
	await _frames(30)
	# Put both Gustav ahead of the nose so markers are on screen (test-only staging).
	var hostiles: Array = root.get_node("Game").live_hostiles_of(player)
	check(hostiles.size() >= 2, "two hostiles (%d)" % hostiles.size())
	var fwd: Vector3 = -player.global_basis.z
	var right: Vector3 = player.global_basis.x
	for i in hostiles.size():
		hostiles[i].global_position = player.global_position + fwd * (700.0 + 500.0 * i) + right * (90.0 if i == 0 else -160.0)
	for i in 300:
		if player.targeting.tracks.size() >= 2 and hud.lock.target != null: break
		await _frames(2)
	check(player.targeting.tracks.size() >= 2, "both tracked (%d)" % player.targeting.tracks.size())
	check(hud.lock.target != null, "a target is selected")
	await _frames(2)
	await _shot("v212_selected.png")
	for i in 300:
		if hud.lock.is_locked(): break
		await _frames(2)
	check(hud.lock.is_locked(), "lock achieved")
	await _frames(20)
	await _shot("v212_locked.png")
	# Hover: aim the desired point straight at the non-target contact.
	var other = null
	for u in hostiles:
		if u != hud.lock.target: other = u
	if other != null:
		var cam: Camera3D = hud.camera
		var f: float = hud.size.y / 2160.0
		check(aim.hovered(cam, player, cam.unproject_position(other.global_position), f) == other, "reticle over a marker -> hover")
		check(aim.hovered(cam, player, cam.unproject_position(other.global_position) + Vector2(400, 0) * f, f) == null, "reticle off the marker -> no hover")
	print("UI_AIM_SIM RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
