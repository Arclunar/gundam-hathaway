extends SceneTree
## V2-15-r1: real Simulation capture of the touch console with 2 Gustav on the list/radar and one locked.
## Windowed only (needs a real renderer). Run:
##   godot --path . --script res://tests/test_ui_console_sim.gd -- --simulation --enemies
var passed := 0
var failed := 0
const OUT := "res://work/xi_testbed/"

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("UI_CONSOLE_SIM ", "PASS " if ok else "FAIL ", message)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _save(img: Image, name: String) -> void:
	if img != null: img.save_png(ProjectSettings.globalize_path(OUT + name))

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	change_scene_to_file("res://scenes/xi_testbed.tscn")
	await _frames(90)
	var tb = current_scene
	var settings = root.get_node("Settings")
	var hud = tb.hud
	var player = hud.player
	check(player.has_method("initialize_simulation"), "Simulation player")
	settings.first_person = true
	await _frames(60)
	# wait for both Gustav to be tracked and identified
	var rows: Array = []
	for i in 600:
		rows = player.targeting.list()
		if rows.size() >= 2 and rows.all(func(r): return r.identified): break
		await _frames(2)
	check(rows.size() >= 2, "two contacts tracked (%d)" % rows.size())
	var cmd = load("res://scripts/simulation/console_command.gd")
	var result: Dictionary = cmd.execute(hud, "select_track", rows[0].id) if rows.size() > 0 else {"ok": false}
	check(result.get("ok", false), "select_track on nearest contact")
	for i in 300:
		if hud.lock.is_locked(): break
		await _frames(2)
	check(hud.lock.is_locked(), "lock achieved")
	var cabin = hud._cockpit_3d.xi_cinema
	await _frames(10)
	var console = cabin.touch_console
	check(console != null, "touch console exists in cockpit view")
	console.set_enabled(true)
	settings.set_dash_screen_mode(0)
	await _frames(40)
	await RenderingServer.frame_post_draw
	check(not cabin.composite.visible, "dual mode hides in-cabin solids (user 2026-12-04)")
	var locked_rows: int = console.view.rows.filter(func(r): return not r.track.is_empty() and r.track.state == "locked").size()
	check(locked_rows == 1, "one list row locked")
	check(console.view.blips.size() >= 2, "radar shows >= 2 blips (%d)" % console.view.blips.size())
	check(not console.display.visible, "RADAR page: no picture-in-picture")
	var rfl: Array = console.view.lamps_left[2]
	check(rfl[1] == "%d/%d" % [player.combat.ammo, player.combat.capacity], "RFL lamp = combat magazine (%s)" % rfl[1])
	_save(console.window.get_texture().get_image(), "v215r1_console_radar.png")
	_save(root.get_texture().get_image(), "v215r1_main_dual.png")
	settings.set_dash_screen_mode(1)
	await _frames(20)
	await RenderingServer.frame_post_draw
	_save(console.window.get_texture().get_image(), "v215r1_console_suit.png")
	print("UI_CONSOLE_SIM RESULT passed=%d failed=%d" % [passed, failed])
	console.set_enabled(false)
	await _frames(5)
	quit(0 if failed == 0 else 1)
