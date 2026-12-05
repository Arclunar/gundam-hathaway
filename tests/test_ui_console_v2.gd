extends SceneTree
## V2-15 console v2 view: layout, hit sizes, state machine, assets present, offscreen render.
const View = preload("res://scripts/ui/xi_console_v2.gd")
var passed := 0
var failed := 0
func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_CONSOLE ","PASS " if ok else "FAIL ",message)

func _initialize() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var v = View.new()
	vp.add_child(v)
	var hits := []
	for i in 12: hits.append(v.add_key(i, "K%d" % i, "SUB", func(): hits.append(i)))
	v.alarm = v.add_side_key(3, "ALARM", func(): pass)
	v.exit_key = v.add_side_key(5, "EXIT", func(): pass)
	v.add_rows(func(_r): pass)
	# layout matches the generator (art003_gen.py BOTTOM_X / SIDE_Y)
	check(is_equal_approx(View.bottom_x(0), 148.0) and is_equal_approx(View.bottom_x(5), 883.0), "left key block x")
	check(is_equal_approx(View.bottom_x(6), 1037.0) and is_equal_approx(View.bottom_x(11), 1772.0), "right key block x")
	check(is_equal_approx(View.side_y(3), 566.0), "side slot 4 y = 566 (spec R4)")
	# every touch target >= 64 px (architect rule) and keys do not overlap
	var min_side := INF
	var rects := []
	for k in v.keys + [v.alarm, v.exit_key]:
		min_side = minf(min_side, minf(k.b.size.x, k.b.size.y))
		rects.append(Rect2(k.b.position, k.b.size))
	for r in v.rows: min_side = minf(min_side, minf(r.b.size.x, r.b.size.y))
	check(min_side >= 64.0, "all hit areas >= 64 px (min %.0f)" % min_side)
	var overlap := false
	for a in v.keys.size():
		for b in range(a + 1, v.keys.size()):
			if rects[a].intersects(rects[b]): overlap = true
	check(not overlap, "bottom-row hit areas do not overlap")
	# state machine (spec §3)
	var k: Dictionary = v.keys[6]
	check(v.key_state(k) == "normal", "default normal")
	k.active = true
	check(v.key_state(k) == "active", "active")
	v.reject(k, "full")
	check(v.key_state(k) == "rejected", "rejected right after refusal")
	check(v.notice.begins_with("K6: REFUSED"), "refusal notice text")
	k.rejected_ms = -100000
	k.armed_ms = Time.get_ticks_msec()
	check(v.key_state(k) == "armed", "armed within 3 s")
	k.disabled = true
	check(v.key_state(k) == "disabled", "disabled wins over other states")
	# every texture the view draws exists
	var missing := []
	for st in ["normal", "pressed", "active", "disabled", "rejected", "armed"]:
		if not ResourceLoader.exists(View.DIR + "keys/hex_key_%s_blank@2x.png" % st): missing.append(st)
	for st in ["normal", "active", "disabled"]:
		if not ResourceLoader.exists(View.DIR + "keys/lamp_%s_blank@2x.png" % st): missing.append("lamp_" + st)
	for st in ["normal", "pressed", "selected", "locked", "lost", "rejected"]:
		if not ResourceLoader.exists(View.DIR + "list/contact_row_%s_blank@2x.png" % st): missing.append("row_" + st)
	for st in ["sound", "muted", "pressed"]:
		if not ResourceLoader.exists(View.DIR + "keys/mute_key_%s@2x.png" % st): missing.append("mute_" + st)
	check(ResourceLoader.exists(View.DIR + "console_static@2x.png"), "static plate exists")
	check(missing.is_empty(), "all state textures exist %s" % str(missing))
	if DisplayServer.get_name() == "headless":
		print("UI_CONSOLE RESULT passed=%d failed=%d (render skipped: headless)" % [passed, failed])
		quit(0 if failed == 0 else 1)
		return
	# offscreen render with live-looking data, saved for review
	k.disabled = false
	k.active = false
	v.keys[0].active = true
	v.lamps_left = [["AP", "347", "normal"], ["I-F", "564", "normal"], ["RFL", "6/6", "normal"], ["MSL", "150", "normal"], ["LOCK", "ON", "active"], ["LIVE", "", "normal"]]
	v.lamps_right = [["PWR", "N/A", "disabled"], ["SNS", "N/A", "disabled"], ["DMG", "N/A", "disabled"], [], ["", "", "disabled"]]
	v.rows[0].track = {"id": 1, "type": "MS", "name": "GUSTAV", "dist": "2.0", "state": "locked"}
	v.rows[1].track = {"id": 2, "type": "UNKNOWN", "name": "T02", "dist": "6.4", "state": "normal"}
	v.rows[0].track["bearing"] = -35.0
	v.rows[1].track["bearing"] = 70.0
	v.blips = [{"bearing": -35.0, "dist": 2000.0, "state": "locked"}, {"bearing": 70.0, "dist": 6400.0, "state": "normal"}]
	v.thrust01 = 0.78
	v.roll_deg = 3.5
	v.spd_alt = "SPD 0000   ALT 00270"
	v.queue_redraw()
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var out := "res://work/xi_testbed/v215_console_view.png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://work/xi_testbed"))
	check(img != null and img.get_width() == 1920, "rendered 1920x1080")
	if img != null: img.save_png(ProjectSettings.globalize_path(out))
	print("UI_CONSOLE RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
